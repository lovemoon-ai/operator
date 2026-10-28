"""The 1:N relay: one headset session upstream, N robot sessions downstream."""

from __future__ import annotations

from dataclasses import dataclass
import json
import logging
import sys
import threading
import time
from typing import Any, Callable, Mapping, Sequence

from ..session import DEFAULT_XR_STREAMS, BridgeConfig, VideoFeedConfig, XrSession
from .links import FocusedVideo, RobotEndpoint, RobotLink, VideoTap
from .policy import (
    ALL,
    FOCUS_LABEL_ID,
    RELAY_BLUEPRINT_ID,
    FocusController,
    MergeEntry,
    Outgoing,
    focus_label,
    merge_blueprints,
    namespaced_values,
    restrict_streams,
    rewrite_blueprint,
    with_input_presence,
    split_namespace,
    union_streams,
)
from .servers import AnnexBPipe, AssetProxy
from .wire import BASELINE_CAPABILITIES, robot_hello_capabilities

log = logging.getLogger("operator_xr.relay")

VIDEO_MATCH_KEYS = ("codec", "width", "height", "stereo")
VIEWS = ("focused", "all")


@dataclass(frozen=True)
class RelayConfig:
    robots: tuple[RobotEndpoint, ...]
    #: Upstream (headset-facing) bridge; the headset discovers this name.
    name: str = "operator-relay"
    pose_port: int = 63901
    discovery_port: int = 63900
    pose_udp_port: int = 63902
    telemetry_port: int = 63903
    discovery_unicast_targets: tuple[str, ...] = ()
    video_port: int = 12345
    #: HTTP port for proxied robot_model assets; 0 picks a free port.
    asset_port: int = 0
    #: Controller input that cycles focus on a press edge; None disables it.
    focus_hand: str = "left"
    focus_input: str | None = "by_button"
    #: Upstream frame gap after which the focused robot is released.
    gap_timeout: float = 0.25
    #: How long start() waits for every robot's first descriptor.
    connect_timeout: float = 10.0
    #: Override the requested XR streams (default: union of the robots').
    streams: tuple[str, ...] | None = None
    #: Add "all robots" to the focus cycle: every robot follows the operator.
    sync: bool = False
    #: Starting focus: a robot name, or "*" (all robots, needs ``sync``).
    initial_focus: str | None = None
    #: "focused": the headset shows the primary focused robot's Blueprint.
    #: "all": one merged Blueprint shows every robot side by side.
    view: str = "focused"
    #: Distance between robot scenes in the "all" view, metres along X.
    spacing: float = 1.0
    #: How often the headset's Hello capabilities are checked, seconds.
    capability_poll_interval: float = 0.1

    def __post_init__(self) -> None:
        robots = tuple(self.robots)
        if not robots:
            raise ValueError("relay needs at least one robot")
        if any(not isinstance(robot, RobotEndpoint) for robot in robots):
            raise ValueError("robots must be RobotEndpoint values")
        if len({robot.name for robot in robots}) != len(robots):
            raise ValueError("robot names must be unique")
        object.__setattr__(self, "robots", robots)
        if self.gap_timeout <= 0:
            raise ValueError("gap_timeout must be positive")
        if self.view not in VIEWS:
            raise ValueError(f"view must be one of {VIEWS}")
        if self.initial_focus == ALL and not self.sync:
            raise ValueError("initial_focus='*' needs sync=True")


def _focus_hint(config: RelayConfig) -> str:
    if not config.focus_input:
        return ""
    button = {"by_button": "Y" if config.focus_hand == "left" else "B",
              "ax_button": "X" if config.focus_hand == "left" else "A"}.get(config.focus_input, config.focus_input)
    return f"{button}: next robot"


class Relay:
    """Operator XR 1:N relay.

    Toward the headset it is one ordinary ``XrSession`` host. Toward every
    robot it is one ordinary headset. Neither the APK nor any robot program
    changes. See ``claw/architecture/multi-robot.md`` for the contract.
    """

    def __init__(
        self,
        config: RelayConfig,
        *,
        _session_factory: Callable[[BridgeConfig], Any] = XrSession,
    ) -> None:
        self.config = config
        self._session_factory = _session_factory
        self._focus_lock = threading.Lock()
        self._blueprint_lock = threading.Lock()
        self._stop = threading.Event()
        self._links: dict[str, RobotLink] = {}
        self._taps: list[VideoTap] = []
        self._video: FocusedVideo | None = None
        self._pipe: AnnexBPipe | None = None
        self._assets: AssetProxy | None = None
        self._video_robots: frozenset[str] = frozenset()
        self._streams: dict[str, tuple[str, ...]] = {}
        self._relay_revision = 0
        # (blueprint_id, revision, robot name or None for the relay's own)
        self._active: tuple[str, int, str | None] | None = None
        self._events_thread: threading.Thread | None = None
        self._capabilities_thread: threading.Thread | None = None
        #: What every robot is told the headset supports (see wire.py).
        self.robot_capabilities: tuple[str, ...] = BASELINE_CAPABILITIES
        self.capability_changes = 0
        self.session: Any = None
        self.focus = FocusController(
            [robot.name for robot in config.robots],
            focus_hand=config.focus_hand,
            focus_input=config.focus_input,
            sync=config.sync,
            initial=config.initial_focus,
        )
        self._merged_keys: frozenset[str] = frozenset()

    # -- lifecycle -----------------------------------------------------------
    def start(self) -> "Relay":
        try:
            self._start()
        except BaseException:
            self.close()
            raise
        return self

    def _start(self) -> None:
        for endpoint in self.config.robots:
            self._links[endpoint.name] = RobotLink(
                endpoint,
                on_connected=self._on_link_connected,
                on_disconnected=self._on_link_disconnected,
                on_blueprint=self._on_link_blueprint,
                on_state=self._on_link_state,
            ).start()
        deadline = time.monotonic() + self.config.connect_timeout
        missing = []
        for name, link in self._links.items():
            if not link.descriptor_ready.wait(max(0.0, deadline - time.monotonic())):
                missing.append(f"{name} ({link.last_error or 'no answer'})")
        if missing:
            raise TimeoutError(f"robots did not answer the relay's Hello: {', '.join(missing)}")
        for name, link in self._links.items():
            self._streams[name] = link.requested_streams() or DEFAULT_XR_STREAMS
        streams = self.config.streams or union_streams(self._streams.values(), DEFAULT_XR_STREAMS)

        self._assets = AssetProxy(port=self.config.asset_port).start()
        feed_config = self._prepare_video()
        self.session = self._session_factory(
            BridgeConfig(
                name=self.config.name,
                pose_port=self.config.pose_port,
                discovery_port=self.config.discovery_port,
                pose_udp_port=self.config.pose_udp_port,
                telemetry_port=self.config.telemetry_port,
                discovery_unicast_targets=tuple(self.config.discovery_unicast_targets),
                streams=streams,
                video_feeds=(feed_config,) if feed_config is not None else (),
            )
        )
        self.session.start()
        if self._video is not None:
            self._video.set_focus(self.focus.primary)
        self._publish_focus_blueprint()
        self._events_thread = threading.Thread(target=self._pump_events, name="relay-events", daemon=True)
        self._events_thread.start()
        self._capabilities_thread = threading.Thread(
            target=self._follow_headset_capabilities, name="relay-capabilities", daemon=True
        )
        self._capabilities_thread.start()
        log.info("relay %s up: robots=%s focus=%s streams=%s video=%s", self.config.name,
                 list(self._links), self.focus.focused, list(streams), sorted(self._video_robots))

    def _prepare_video(self) -> VideoFeedConfig | None:
        reference: Mapping[str, Any] | None = None
        compatible: list[tuple[str, Mapping[str, Any]]] = []
        for name, link in self._links.items():
            feed = link.video_feed()
            if feed is None:
                continue
            if reference is None:
                reference = feed
            if all(feed.get(key) == reference.get(key) for key in VIDEO_MATCH_KEYS):
                compatible.append((name, feed))
            else:
                log.warning("robot %s video %s differs from the relay feed %s; its video is not relayed",
                            name, {k: feed.get(k) for k in VIDEO_MATCH_KEYS},
                            {k: reference.get(k) for k in VIDEO_MATCH_KEYS})
        if reference is None:
            return None
        codec = str(reference.get("codec") or "h264")
        self._pipe = AnnexBPipe().start()
        self._video = FocusedVideo(codec, self._pipe.write)
        for name, feed in compatible:
            link = self._links[name]
            self._taps.append(VideoTap(name, link.endpoint.host, int(feed["port"]), codec, self._video.push).start())
        self._video_robots = frozenset(name for name, _ in compatible)
        host, port = self._pipe.address
        return VideoFeedConfig(
            name="relay",
            tcp_port=self.config.video_port,
            command=(sys.executable, "-m", "operator_xr.relay.video_pipe", host, str(port)),
            width=int(reference.get("width") or 1280),
            height=int(reference.get("height") or 720),
            fps=int(reference.get("fps") or 30),
            codec=codec,
            stereo=bool(reference.get("stereo", False)),
        )

    def close(self) -> None:
        self._stop.set()
        # Release the focused robot explicitly before anything goes away.
        with self._focus_lock:
            out = self.focus.on_gap()
        self._dispatch(out)
        for tap in self._taps:
            tap.close()
        for link in self._links.values():
            link.close()
        if self.session is not None:
            try:
                self.session.close()
            except Exception as error:  # pragma: no cover - teardown best effort
                log.warning("closing upstream session: %s", error)
        if self._events_thread is not None:
            self._events_thread.join(timeout=2.0)
        if self._capabilities_thread is not None:
            self._capabilities_thread.join(timeout=2.0)
        if self._pipe is not None:
            self._pipe.close()
        if self._assets is not None:
            self._assets.close()

    def __enter__(self) -> "Relay":
        return self.start()

    def __exit__(self, *_: object) -> None:
        self.close()

    # -- forwarding ------------------------------------------------------------
    def run(self, stop_event: threading.Event | None = None, *, frame_timeout: float = 0.05) -> None:
        """Forward headset frames until ``stop_event`` or the session ends."""
        stop_event = stop_event or self._stop
        native = self.session._native
        # The SDK's receive cursor, not the headset's frame_id: it survives
        # headset reconnects and carries which controllers sent an input
        # object, so "input unknown" is forwarded as unknown, not as released.
        last_sequence = 0
        last_at = time.monotonic()
        gap_fired = False
        while not stop_event.is_set() and not self._stop.is_set():
            payload = native.wait_snapshot_json(last_sequence, frame_timeout)
            now = time.monotonic()
            if payload is None:
                if not bool(getattr(self.session, "is_running", True)):
                    break
                if not gap_fired and now - last_at >= self.config.gap_timeout:
                    with self._focus_lock:
                        out = self.focus.on_gap()
                    self._dispatch(out)
                    gap_fired = True
                continue
            snapshot = json.loads(payload)
            last_sequence = int(snapshot.get("receive_sequence", last_sequence))
            frame = with_input_presence(snapshot["frame"], snapshot.get("input_present"))
            last_at = now
            gap_fired = False
            with self._focus_lock:
                out = self.focus.on_frame(frame)
            self._dispatch(out)

    def set_focus(self, name: str) -> None:
        """Focus one robot by name, or every robot with ``"*"`` (sync mode)."""
        with self._focus_lock:
            out = self.focus.set_focus(name)
        self._dispatch(out)

    def _dispatch(self, out: Outgoing) -> None:
        for name, frame in out.sends:
            link = self._links.get(name)
            if link is not None:
                link.send_frame(restrict_streams(frame, self._streams.get(name, DEFAULT_XR_STREAMS)))
        if out.focus_changed:
            log.info("focus -> %s", ", ".join(self.focus.focused))
            if self._video is not None:
                self._video.set_focus(self.focus.primary)
            self._publish_focus_blueprint()

    # -- headset capabilities ----------------------------------------------------
    def _headset_capabilities(self) -> tuple[str, ...] | None:
        try:
            stats = self.session.stats()
        except Exception:  # session closed underneath us
            return None
        if not getattr(stats, "connected", False):
            return None
        return tuple(getattr(stats, "peer_capabilities", ()) or ())

    def refresh_capabilities(self) -> bool:
        """Re-advertise the connected headset's real capabilities to every robot.

        Robots see the headset's own ``Hello`` features (limited to what the
        relay carries), not the relay's spec support. While no headset is
        connected they see the baseline, so a robot never inherits an earlier
        headset's capabilities. A change reconnects each robot, which then
        republishes its Blueprint and is re-latched. Returns True on a change.
        """
        wanted = robot_hello_capabilities(self._headset_capabilities())
        if wanted == self.robot_capabilities:
            return False
        log.info("robot Hello capabilities -> %s", list(wanted))
        self.robot_capabilities = wanted
        self.capability_changes += 1
        for link in self._links.values():
            link.set_capabilities(wanted)
        return True

    def _follow_headset_capabilities(self) -> None:
        interval = max(0.01, float(self.config.capability_poll_interval))
        while not self._stop.wait(interval):
            self.refresh_capabilities()

    # -- Blueprint -------------------------------------------------------------
    def _label(self) -> dict[str, Any]:
        name = self.focus.focus_name
        if len(self.focus.focused) == 1 and not self._links[name].connected:
            name = f"{name} (disconnected)"
        index, count = self.focus.position
        return focus_label(name, index, count, _focus_hint(self.config))

    def _publish_focus_blueprint(self) -> None:
        if self.session is None or self._assets is None:
            return
        if self.config.view == "all":
            self._publish_merged_blueprint()
            return
        native = self.session._native
        with self._blueprint_lock:
            name = self.focus.primary
            link = self._links[name]
            blueprint, state = link.snapshot() if link.connected else (None, None)
            label = self._label()
            self._relay_revision += 1
            rewritten = rewrite_blueprint(
                blueprint,
                robot_host=link.endpoint.host,
                asset_port=self._assets.port,
                label=label,
                allow_video_panel=name in self._video_robots,
                relay_revision=self._relay_revision,
            )
            try:
                native.set_blueprint_json(json.dumps(rewritten.payload, separators=(",", ":")))
            except ValueError as error:
                log.warning("robot %s Blueprint rejected by the relay: %s", name, error)
                blueprint, state = None, None
                rewritten = rewrite_blueprint(
                    None, robot_host=link.endpoint.host, asset_port=self._assets.port,
                    label=label, allow_video_panel=False, relay_revision=self._relay_revision,
                )
                native.set_blueprint_json(json.dumps(rewritten.payload, separators=(",", ":")))
            for route in rewritten.assets:
                self._assets.register(route)
            owner = name if blueprint is not None else None
            self._active = (
                str(rewritten.payload["blueprint_id"]),
                int(rewritten.payload["revision"]),
                owner,
            )
            if owner is not None and state is not None:
                self._publish_state(native, state)

    def _publish_merged_blueprint(self) -> None:
        native = self.session._native
        with self._blueprint_lock:
            snapshots = {name: link.snapshot() if link.connected else (None, None)
                         for name, link in self._links.items()}
            entries = [MergeEntry(name, link.endpoint.host, snapshots[name][0])
                       for name, link in self._links.items()]
            primary = self.focus.primary
            self._relay_revision += 1
            merged = merge_blueprints(
                entries,
                primary=primary,
                asset_port=self._assets.port,
                label=self._label(),
                spacing=self.config.spacing,
                video_robot=primary if primary in self._video_robots else None,
                relay_revision=self._relay_revision,
            )
            try:
                native.set_blueprint_json(json.dumps(merged.payload, separators=(",", ":")))
            except ValueError as error:
                log.warning("merged Blueprint rejected: %s", error)
                merged = merge_blueprints(
                    [], primary=primary, asset_port=self._assets.port, label=self._label(),
                    spacing=self.config.spacing, video_robot=None, relay_revision=self._relay_revision,
                )
                native.set_blueprint_json(json.dumps(merged.payload, separators=(",", ":")))
            for route in merged.assets:
                self._assets.register(route)
            self._merged_keys = merged.bound_keys
            self._active = (RELAY_BLUEPRINT_ID, self._relay_revision, None)
            patch: dict[str, Any] = {}
            for name, (_blueprint, state) in snapshots.items():
                if state is not None:
                    patch.update(namespaced_values(name, state.get("values") or {}, self._merged_keys))
            self._update_merged(native, patch)

    def _update_merged(self, native: Any, patch: Mapping[str, Any], timestamp_ns: int | None = None) -> None:
        if not patch:
            return
        try:
            native.update_blueprint_values_json(
                json.dumps(patch, separators=(",", ":")),
                int(timestamp_ns if timestamp_ns is not None else time.time_ns()),
            )
        except ValueError as error:
            log.debug("merged BlueprintState not relayed: %s", error)

    def _publish_state(self, native: Any, state: Mapping[str, Any]) -> None:
        active = self._active
        if active is None or active[2] is None:
            return
        if state.get("blueprint_id") != active[0] or state.get("blueprint_revision") != active[1]:
            return
        try:
            native.publish_blueprint_state_json(json.dumps(state, separators=(",", ":")))
        except ValueError as error:
            log.debug("BlueprintState not relayed: %s", error)

    def _shows(self, name: str) -> bool:
        return self.config.view == "all" or name == self.focus.primary

    def _on_link_blueprint(self, link: RobotLink, _blueprint: Any) -> None:
        if self._shows(link.name):
            self._publish_focus_blueprint()

    def _on_link_state(self, link: RobotLink, state: Mapping[str, Any]) -> None:
        if self.session is None or not self._shows(link.name):
            return
        with self._blueprint_lock:
            if self.config.view == "all":
                blueprint, _ = link.snapshot()
                if blueprint is None or state.get("blueprint_id") != blueprint.get("blueprint_id"):
                    return
                patch = namespaced_values(link.name, state.get("values") or {}, self._merged_keys)
                self._update_merged(self.session._native, patch, state.get("timestamp_ns"))
            elif self._active is not None and self._active[2] == link.name:
                self._publish_state(self.session._native, state)

    def _on_link_connected(self, link: RobotLink) -> None:
        with self._focus_lock:
            self.focus.relatch(link.name)
        if self._shows(link.name):
            self._publish_focus_blueprint()

    def _on_link_disconnected(self, link: RobotLink) -> None:
        with self._focus_lock:
            self.focus.relatch(link.name)
        if self._shows(link.name) and not self._stop.is_set():
            self._publish_focus_blueprint()

    def _route_event(self, event: dict[str, Any]) -> tuple[RobotLink, dict[str, Any]] | None:
        """Which robot an event belongs to, rewritten into that robot's own ids."""
        with self._blueprint_lock:
            active = self._active
        if active is None:
            return None
        if event.get("blueprint_id") != active[0] or event.get("blueprint_revision") != active[1]:
            return None
        if self.config.view != "all":
            if active[2] is None:
                return None
            return self._links[active[2]], event
        parts = split_namespace(str(event.get("component_id", "")))
        if parts is None or parts[0] not in self._links:
            return None
        link = self._links[parts[0]]
        blueprint, _ = link.snapshot()
        if blueprint is None:
            return None
        return link, dict(
            event,
            component_id=parts[1],
            blueprint_id=blueprint.get("blueprint_id"),
            blueprint_revision=blueprint.get("revision"),
        )

    def _pump_events(self) -> None:
        native = self.session._native
        while not self._stop.is_set():
            try:
                payload = native.poll_blueprint_event_json(0.2)
            except Exception as error:  # session closed underneath us
                if not self._stop.is_set():
                    log.debug("event poll ended: %s", error)
                return
            if payload is None:
                continue
            try:
                event = json.loads(payload)
            except ValueError:
                continue
            if not isinstance(event, dict) or event.get("component_id") == FOCUS_LABEL_ID:
                continue
            routed = self._route_event(event)
            if routed is not None:
                routed[0].send_event(routed[1])

    # -- introspection -----------------------------------------------------------
    def status(self) -> dict[str, Any]:
        return {
            "focused": list(self.focus.focused),
            "latched": self.focus.latched,
            "focus_changes": self.focus.focus_changes,
            "robot_capabilities": list(self.robot_capabilities),
            "robots": {
                name: {
                    "connected": link.connected,
                    "latched": self.focus.is_latched(name),
                    "frames_sent": link.frames_sent,
                    "video": name in self._video_robots,
                    "last_error": link.last_error,
                    "hello_capabilities": list(link.hello_capabilities),
                }
                for name, link in self._links.items()
            },
        }


def serve(robots: Sequence[RobotEndpoint | str], **options: Any) -> None:
    """Run a relay in the foreground until Ctrl-C."""
    endpoints = tuple(r if isinstance(r, RobotEndpoint) else RobotEndpoint.parse(r) for r in robots)
    with Relay(RelayConfig(robots=endpoints, **options)) as relay:
        try:
            relay.run()
        except KeyboardInterrupt:
            pass
