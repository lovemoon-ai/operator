"""Synchronous and asynchronous session APIs."""

from __future__ import annotations

import asyncio
from dataclasses import dataclass
import json
from typing import Any, Callable, Iterator, Mapping

from .models import BridgeStats, XrFrame, frame_from_json, frame_from_dict, InputEvent, FrameSnapshot, MediaFrame, ControllerPair, HostClock, _controller
from .blueprint import BlueprintClient
from .capture import CaptureStreamsConfig, StreamsControl, StreamsStatus, XrCapture

try:
    from ._native import NativeSession as _NativeSession
except ImportError as error:  # pure-Python tools still import cleanly
    _NativeSession = None
    _native_import_error = error
else:
    _native_import_error = None


DEFAULT_XR_STREAMS = ("head", "controllers", "hands")
XR_STREAMS = frozenset((*DEFAULT_XR_STREAMS, "body", "motion_trackers"))
VIDEO_TRANSPORTS = frozenset(("tcp", "udp", "auto"))
VIDEO_CODECS = frozenset(("h264", "hevc"))


@dataclass(frozen=True)
class VideoFeedConfig:
    """One host video source advertised and relayed to Operator XR.

    Exactly one of ``rtsp_url`` and ``command`` must be configured. Command
    sources write an Annex-B elementary stream to stdout.

    ``transport`` selects how the headset receives the feed: ``"tcp"``
    (default, works through ``adb reverse``), ``"udp"`` (requires
    ``udp_port``), or ``"auto"``, which uses UDP on Wi-Fi and falls back to
    TCP for loopback hosts or when UDP is unreachable. UDP avoids TCP
    head-of-line blocking and send-queue build-up on Wi-Fi; after a loss the
    picture holds until the next keyframe, so keep the GOP short (0.5-1 s).
    """

    name: str
    tcp_port: int
    rtsp_url: str | None = None
    command: tuple[str, ...] = ()
    udp_port: int | None = None
    width: int = 1280
    height: int = 720
    fps: int = 30
    transport: str = "tcp"
    codec: str = "h264"
    stereo: bool = False

    def __post_init__(self) -> None:
        if not isinstance(self.name, str) or not self.name.strip():
            raise ValueError("video feed name must not be empty")
        has_rtsp = isinstance(self.rtsp_url, str) and bool(self.rtsp_url.strip())
        if not isinstance(self.command, (tuple, list)):
            raise ValueError("video feed command must be a sequence")
        command = tuple(self.command)
        has_command = bool(command) and all(
            isinstance(part, str) and part for part in command
        )
        if has_rtsp == has_command:
            raise ValueError(
                "video feed must configure exactly one of rtsp_url or command"
            )
        if not 1 <= int(self.tcp_port) <= 65535:
            raise ValueError("video feed tcp_port must be in 1..65535")
        if self.udp_port is not None and not 1 <= int(self.udp_port) <= 65535:
            raise ValueError("video feed udp_port must be in 1..65535")
        if min(int(self.width), int(self.height), int(self.fps)) <= 0:
            raise ValueError("video feed width, height, and fps must be positive")
        if self.transport not in VIDEO_TRANSPORTS:
            raise ValueError(
                f"video feed transport must be one of {sorted(VIDEO_TRANSPORTS)}"
            )
        if self.codec not in VIDEO_CODECS:
            raise ValueError(
                f"video feed codec must be one of {sorted(VIDEO_CODECS)}"
            )
        object.__setattr__(self, "command", command)

    def to_dict(self) -> dict[str, Any]:
        return {
            "name": self.name,
            "rtsp_url": self.rtsp_url,
            "command": list(self.command),
            "tcp_port": int(self.tcp_port),
            "udp_port": self.udp_port,
            "width": int(self.width),
            "height": int(self.height),
            "fps": int(self.fps),
            "transport": self.transport,
            "codec": self.codec,
            "stereo": bool(self.stereo),
        }


@dataclass(frozen=True)
class BridgeConfig:
    """Requested XR data; body/motion tracking (and its calibration) is opt-in.

    Empty requests are rejected because legacy XR interprets them as all streams.
    """
    name: str = "pyoperator"
    pose_port: int = 63901
    discovery_port: int = 63900
    pose_udp_port: int = 63902
    telemetry_port: int = 63903
    discovery_unicast_targets: tuple[str, ...] = ()
    streams: tuple[str, ...] = DEFAULT_XR_STREAMS
    video_feeds: tuple[VideoFeedConfig, ...] = ()
    #: Headset capture streams to request (the permission envelope). ``None``
    #: leaves the descriptor and session behaviour unchanged.
    capture_streams: CaptureStreamsConfig | None = None
    #: Session media ports (OLCP push from / results to the headset), bound
    #: only when ``capture_streams`` is declared. ``0`` on either disables media.
    media_up_port: int = 63905
    media_down_port: int = 63906

    def __post_init__(self) -> None:
        if not isinstance(self.streams, (tuple, list)) or not self.streams:
            raise ValueError("streams must be a non-empty sequence of explicit XR stream names")
        if any(not isinstance(s, str) or s not in XR_STREAMS for s in self.streams):
            raise ValueError(f"streams must contain only {sorted(XR_STREAMS)}")
        if len(set(self.streams)) != len(self.streams):
            raise ValueError("streams must not contain duplicates")
        object.__setattr__(self, "streams", tuple(self.streams))
        if not isinstance(self.video_feeds, (tuple, list)):
            raise ValueError("video_feeds must be a sequence")
        feeds = tuple(self.video_feeds)
        if any(not isinstance(feed, VideoFeedConfig) for feed in feeds):
            raise ValueError("video_feeds must contain VideoFeedConfig values")
        if len({feed.name for feed in feeds}) != len(feeds):
            raise ValueError("video feed names must not contain duplicates")
        if len({feed.tcp_port for feed in feeds}) != len(feeds):
            raise ValueError("video feed tcp ports must not contain duplicates")
        object.__setattr__(self, "video_feeds", feeds)
        if self.capture_streams is not None and not isinstance(
            self.capture_streams, CaptureStreamsConfig
        ):
            raise ValueError("capture_streams must be a CaptureStreamsConfig or None")
        for name in ("media_up_port", "media_down_port"):
            port = getattr(self, name)
            if not isinstance(port, int) or isinstance(port, bool) or not 0 <= port <= 65535:
                raise ValueError(f"{name} must be in 0..65535 (0 disables media)")
        # Media is bound only for a declared capture envelope, so ports that
        # are never opened must not reject an otherwise valid configuration.
        media_ports = (
            [port for port in (self.media_up_port, self.media_down_port) if port]
            if self.capture_streams is not None
            else []
        )
        taken = {self.pose_port, self.telemetry_port, *(feed.tcp_port for feed in feeds)}
        if len(set(media_ports)) != len(media_ports) or taken.intersection(media_ports):
            raise ValueError(
                "media ports must differ from each other and from the pose, telemetry, "
                "and video TCP ports"
            )


class XrSession:
    def __init__(
        self,
        config: BridgeConfig | None = None,
        *,
        _native_factory: Callable[..., Any] | None = None,
    ) -> None:
        self.config = config or BridgeConfig()
        factory = _native_factory or _NativeSession
        if factory is None:
            raise RuntimeError(
                "operator_xr native extension is not installed; run "
                "`pip install -e ./python` from the Operator repository"
            ) from _native_import_error
        capture = self.config.capture_streams
        capture_kwargs = (
            {
                "capture_streams_json": json.dumps(
                    capture.to_descriptor_dict(), separators=(",", ":"), allow_nan=False
                )
            }
            if capture is not None
            else {}
        )
        self._native = factory(
            name=self.config.name,
            pose_port=self.config.pose_port,
            discovery_port=self.config.discovery_port,
            pose_udp_port=self.config.pose_udp_port,
            telemetry_port=self.config.telemetry_port,
            discovery_unicast_targets=list(self.config.discovery_unicast_targets),
            streams=list(self.config.streams),
            video_feeds_json=json.dumps(
                [feed.to_dict() for feed in self.config.video_feeds],
                separators=(",", ":"),
            ),
            media_up_port=self.config.media_up_port,
            media_down_port=self.config.media_down_port,
            **capture_kwargs,
        )
        self.blueprint = BlueprintClient(self._native, lambda: self.is_running)
        #: Granted media for ``config.capture_streams``; ``None`` when none are declared.
        self.capture: XrCapture | None = (
            XrCapture(capture, self._native, lambda: self.is_running)
            if capture is not None
            else None
        )

    def start(self) -> "XrSession":
        self._native.start()
        return self

    def close(self) -> None:
        self._native.close()

    def __enter__(self) -> "XrSession":
        return self.start()

    def __exit__(self, *_: object) -> None:
        self.close()

    @property
    def is_running(self) -> bool:
        return bool(self._native.is_running())

    def latest(self) -> XrFrame | None:
        payload = self._native.latest_json()
        return frame_from_json(payload) if payload is not None else None

    def wait_next(
        self, after_frame_id: int = 0, timeout: float | None = None
    ) -> XrFrame | None:
        payload = self._native.wait_next_json(after_frame_id, timeout)
        return frame_from_json(payload) if payload is not None else None

    async def wait_next_async(
        self, after_frame_id: int = 0, timeout: float | None = None
    ) -> XrFrame | None:
        return await asyncio.to_thread(self.wait_next, after_frame_id, timeout)

    def frames(self, timeout: float | None = None) -> Iterator[XrFrame]:
        frame_id = 0
        while self.is_running:
            frame = self.wait_next(frame_id, timeout)
            if frame is None:
                continue
            frame_id = frame.frame_id
            yield frame

    def stats(self) -> BridgeStats:
        data = json.loads(self._native.stats_json())
        return BridgeStats(
            running=bool(data.get("running", False)),
            connected=bool(data.get("connected", False)),
            frames_received=int(data.get("frames_received", 0)),
            parse_errors=int(data.get("parse_errors", 0)),
            last_frame_id=int(data.get("last_frame_id", 0)),
            last_timestamp_ns=int(data.get("last_timestamp_ns", 0)),
            last_error=data.get("last_error"),
            blueprint_supported=bool(data.get("blueprint_supported", False)),
            peer_capabilities=tuple(data.get("peer_capabilities", ())) if data.get("connected") else (),
            capture_streams_supported=bool(data.get("capture_streams_supported", False)),
            media_up_connected=bool(data.get("media_up_connected", False)),
            media_down_connected=bool(data.get("media_down_connected", False)),
            media_up_frames=int(data.get("media_up_frames", 0)),
            media_up_dropped=int(data.get("media_up_dropped", 0)),
            generation=int(data.get("generation", 0)),
            connection_generation=int(data.get("connection_generation", 0)),
            receive_sequence=int(data.get("receive_sequence", 0)),
            received_timestamp_ns=int(data.get("received_timestamp_ns", 0)),
            input_events_dropped=int(data.get("input_events_dropped", 0)),
            input_baseline_exhausted=bool(data.get("input_baseline_exhausted", False)),
            input_baseline_overflows=int(data.get("input_baseline_overflows", 0)),
            blueprint_events_dropped=int(data.get("blueprint_events_dropped", 0)),
            blueprint_events_duplicates=int(data.get("blueprint_events_duplicates", 0)),

        )

    def poll_media_frame(self, timeout: float | None = None) -> MediaFrame | None:
        """Read an owned raw media frame; capture.frames() provides parsed samples."""
        frame = self._native.poll_media_frame(timeout)
        return MediaFrame(*frame) if frame is not None else None

    def send_media_down_frame(self, frame: MediaFrame) -> None:
        """Send an owned raw result frame through the session media connection."""
        self._native.send_media_down_frame(frame.frame_type, frame.flags, frame.pts_ns, frame.duration_ns, frame.payload)

    def poll_blueprint_event_envelope(self, timeout: float | None = None) -> dict | None:
        """Poll Blueprint event plus its run/connection metadata (same queue as blueprint.poll_event)."""
        payload = self._native.poll_blueprint_event_envelope_json(timeout)
        return json.loads(payload) if payload is not None else None

    def poll_input_event(self, timeout: float | None = None) -> InputEvent | None:
        """Poll the independent bounded controller-edge queue; see stats for drops."""
        payload = self._native.poll_input_event_json(timeout)
        if payload is None:
            return None
        value = json.loads(payload)
        if value.get("context") is not None:
            context = value["context"]
            value["context"] = ControllerPair(_controller(context.get("left")), _controller(context.get("right")))
        if "context_input_present" in value:
            value["context_input_present"] = tuple(value["context_input_present"])
        return InputEvent(**value)

    def wait_snapshot(self, after_sequence: int = 0, timeout: float | None = None) -> FrameSnapshot | None:
        """Wait using the host cursor, including across headset frame-id resets."""
        payload = self._native.wait_snapshot_json(after_sequence, timeout)
        if payload is None:
            return None
        value = json.loads(payload)
        value["frame"] = frame_from_dict(value["frame"])
        if value.get("input_present") is not None:
            value["input_present"] = tuple(value["input_present"])
        return FrameSnapshot(**value)

    def latest_snapshot(self) -> FrameSnapshot | None:
        """Atomically read the latest frame with same-domain now and age (ns)."""
        payload = self._native.latest_snapshot_json()
        if payload is None:
            return None
        value = json.loads(payload)
        value["frame"] = frame_from_dict(value["frame"])
        if value.get("input_present") is not None:
            value["input_present"] = tuple(value["input_present"])
        return FrameSnapshot(**value)

    def host_clock(self) -> HostClock | None:
        """Current start's monotonic clock; retained after close until restart."""
        payload = self._native.host_clock_json()
        return HostClock(**json.loads(payload)) if payload is not None else None

    def snapshot_age_ns(self, snapshot: FrameSnapshot) -> int:
        """Age a cached receipt; foreign or restarted domains raise ValueError."""
        return self._native.frame_age_ns_json(json.dumps({
            "time_domain_id": snapshot.time_domain_id,
            "generation": snapshot.generation,
            "receive_sequence": snapshot.receive_sequence,
            "received_timestamp_ns": snapshot.received_timestamp_ns,
        }))

    async def wait_snapshot_async(self, after_sequence: int = 0, timeout: float | None = None) -> FrameSnapshot | None:
        return await asyncio.to_thread(self.wait_snapshot, after_sequence, timeout)

    def streams_status(self) -> StreamsStatus | None:
        """Latest headset answer to ``capture_streams``.

        ``None`` while no headset is connected or it has not reported yet. A
        connected headset without ``capture_streams_v1`` (older Operator XR)
        yields every declared stream and task as ``denied``/``unsupported``.
        """
        payload = self._native.streams_status_json()
        if payload is not None:
            return StreamsStatus.from_json(payload)
        capture = self.config.capture_streams
        if capture is None:
            return None
        stats = self.stats()
        if stats.connected and not stats.capture_streams_supported:
            return StreamsStatus.unsupported(capture)
        return None

    def streams_control(
        self,
        streams: StreamsControl | Mapping[str, Any] | None = None,
        *,
        local_tasks: Mapping[str, Any] | None = None,
    ) -> None:
        """Adjust declared streams/tasks inside the envelope, e.g.
        ``xr.streams_control({"rgb.hevc": {"hz": 2}})``.

        The headset clips out-of-envelope values and reports ``limit``.
        Raises ``ValueError`` for undeclared names or invalid values and
        ``RuntimeError`` when the session is not running, no headset is
        connected, or the headset lacks ``capture_streams_v1``.
        """
        capture = self.config.capture_streams
        if capture is None:
            raise RuntimeError("streams_control requires BridgeConfig.capture_streams")
        if isinstance(streams, StreamsControl):
            if local_tasks is not None:
                raise ValueError("pass local_tasks inside the StreamsControl")
            control = streams
        else:
            control = StreamsControl(streams=streams or {}, local_tasks=local_tasks or {})
        control.validate_for(capture)
        self._native.send_streams_control_json(control.to_json())
