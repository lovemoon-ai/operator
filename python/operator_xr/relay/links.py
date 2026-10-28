"""Downstream connections: the relay acting as a headset toward each robot."""

from __future__ import annotations

from dataclasses import dataclass
import json
import logging
import socket
import threading
from typing import Any, Callable

from .wire import (
    BASELINE_CAPABILITIES,
    annex_b,
    encode_command,
    is_keyframe,
    is_param_set,
    nal_type,
    read_command,
    read_timed_nal,
)

log = logging.getLogger("operator_xr.relay")


@dataclass(frozen=True)
class RobotEndpoint:
    """One robot program's ``XrSession`` bridge, as the headset would dial it."""

    name: str
    host: str
    port: int = 63901
    #: Which of the robot's ``video_feeds`` to relay; default: its first feed.
    video_feed: str | None = None

    def __post_init__(self) -> None:
        if not isinstance(self.name, str) or not self.name.strip():
            raise ValueError("robot name must not be empty")
        if not isinstance(self.host, str) or not self.host.strip():
            raise ValueError("robot host must not be empty")
        if not 1 <= int(self.port) <= 65535:
            raise ValueError("robot port must be in 1..65535")

    @classmethod
    def parse(cls, text: str) -> "RobotEndpoint":
        """``name=host[:port][#feed]``, e.g. ``arm_a=192.168.1.10:63901#wrist``."""
        name, sep, rest = text.partition("=")
        if not sep:
            raise ValueError(f"robot must be name=host[:port][#feed], got {text!r}")
        rest, _, feed = rest.partition("#")
        host, _, port = rest.rpartition(":") if ":" in rest else (rest, "", "")
        return cls(name.strip(), host.strip(), int(port) if port else 63901, feed.strip() or None)


class RobotLink:
    """Headset-shaped ctrl connection to one robot, reconnecting forever.

    Callbacks run on the link's reader thread:
    ``on_connected(link)``, ``on_disconnected(link)``,
    ``on_blueprint(link, payload_or_None)``, ``on_state(link, payload)``.
    """

    def __init__(
        self,
        endpoint: RobotEndpoint,
        *,
        on_connected: Callable[["RobotLink"], None] = lambda _link: None,
        on_disconnected: Callable[["RobotLink"], None] = lambda _link: None,
        on_blueprint: Callable[["RobotLink", "dict[str, Any] | None"], None] = lambda _l, _b: None,
        on_state: Callable[["RobotLink", "dict[str, Any]"], None] = lambda _l, _s: None,
        connect_timeout: float = 2.0,
        retry_interval: float = 1.0,
        capabilities: "tuple[str, ...]" = BASELINE_CAPABILITIES,
    ) -> None:
        self.endpoint = endpoint
        self.name = endpoint.name
        self._on_connected = on_connected
        self._on_disconnected = on_disconnected
        self._on_blueprint = on_blueprint
        self._on_state = on_state
        self._connect_timeout = connect_timeout
        self._retry_interval = retry_interval
        self._stop = threading.Event()
        self._redial = threading.Event()
        self._thread: threading.Thread | None = None
        #: ``Hello.capabilities`` for the next connection; see set_capabilities.
        self._capabilities = tuple(capabilities)
        #: What the current (or last) connection actually advertised.
        self.hello_capabilities: tuple[str, ...] = ()
        self._send_lock = threading.Lock()
        self._id_lock = threading.Lock()
        self._state_lock = threading.Lock()
        self._sock: socket.socket | None = None
        self._frame_id = 0
        self.descriptor: dict[str, Any] | None = None
        self.descriptor_ready = threading.Event()
        self.blueprint: dict[str, Any] | None = None
        self.state: dict[str, Any] | None = None
        self.connected = False
        self.frames_sent = 0
        self.last_error: str | None = None

    # -- lifecycle -----------------------------------------------------------
    def start(self) -> "RobotLink":
        self._thread = threading.Thread(target=self._run, name=f"relay-link-{self.name}", daemon=True)
        self._thread.start()
        return self

    def close(self) -> None:
        self._stop.set()
        sock = self._sock
        if sock is not None:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
        if self._thread is not None:
            self._thread.join(timeout=5.0)

    def _run(self) -> None:
        while not self._stop.is_set():
            try:
                self._session()
            except (OSError, ConnectionError, ValueError) as error:
                self.last_error = str(error)
                if not self._stop.is_set():
                    log.info("robot %s: %s", self.name, error)
            finally:
                self._teardown()
            if self._redial.is_set():
                # A Hello change, not a failure: dial again right away.
                self._redial.clear()
                continue
            self._stop.wait(self._retry_interval)

    @property
    def capabilities(self) -> tuple[str, ...]:
        return self._capabilities

    def set_capabilities(self, capabilities: "tuple[str, ...]") -> bool:
        """Advertise ``capabilities`` to the robot, reconnecting if they changed.

        ``Hello`` is exchanged once per connection, so a robot only learns a
        new headset's features through a fresh connection. The robot then
        sees an ordinary headset replacement: it republishes its Blueprint
        and the relay re-latches it. Returns True when a redial was started.
        """
        capabilities = tuple(capabilities)
        if capabilities == self._capabilities:
            return False
        self._capabilities = capabilities
        sock = self._sock
        if sock is None or tuple(self.hello_capabilities) == capabilities:
            return False
        self._redial.set()
        try:
            sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        return True

    def _teardown(self) -> None:
        sock, self._sock = self._sock, None
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass
        was_connected = self.connected
        self.connected = False
        with self._state_lock:
            self.blueprint = None
            self.state = None
        if was_connected:
            self._on_disconnected(self)

    def _session(self) -> None:
        sock = socket.create_connection(
            (self.endpoint.host, int(self.endpoint.port)), timeout=self._connect_timeout
        )
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self._sock = sock
        capabilities = self._capabilities
        hello = {"version": "2.0", "client": "operator-relay", "capabilities": list(capabilities)}
        self.hello_capabilities = capabilities
        sock.sendall(encode_command("Hello", json.dumps(hello).encode()))
        command, payload = read_command(sock)
        if command != "DeviceDescriptor":
            raise ValueError(f"expected DeviceDescriptor, got {command!r}")
        descriptor = json.loads(payload)
        if not isinstance(descriptor, dict) or not isinstance(descriptor.get("xr_stream"), dict):
            raise ValueError("robot is not an XrSession host (descriptor has no xr_stream)")
        self.descriptor = descriptor
        self.descriptor_ready.set()
        sock.settimeout(None)
        self.connected = True
        self.last_error = None
        log.info("robot %s connected at %s:%s", self.name, self.endpoint.host, self.endpoint.port)
        self._on_connected(self)
        while not self._stop.is_set():
            command, payload = read_command(sock)
            if command == "Blueprint":
                value = json.loads(payload) if payload else None
                blueprint = value if isinstance(value, dict) else None
                with self._state_lock:
                    self.blueprint = blueprint
                    self.state = None
                self._on_blueprint(self, blueprint)
            elif command == "BlueprintState":
                value = json.loads(payload)
                if isinstance(value, dict):
                    with self._state_lock:
                        self.state = value
                    self._on_state(self, value)
            # ClockPong, legacy telemetry and anything newer: not relayed.

    def snapshot(self) -> tuple["dict[str, Any] | None", "dict[str, Any] | None"]:
        with self._state_lock:
            return self.blueprint, self.state

    # -- outbound ------------------------------------------------------------
    def _send(self, command: str, payload: bytes) -> bool:
        sock = self._sock
        if sock is None or not self.connected:
            return False
        try:
            with self._send_lock:
                sock.sendall(encode_command(command, payload))
        except OSError as error:
            self.last_error = str(error)
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            return False
        return True

    def send_frame(self, frame: dict[str, Any]) -> bool:
        """Send one XrStateFrame with this link's own increasing ``frame_id``."""
        with self._id_lock:
            self._frame_id += 1
            frame_id = self._frame_id
        payload = json.dumps(dict(frame, frame_id=frame_id), separators=(",", ":")).encode()
        sent = self._send("XrStateFrame", payload)
        if sent:
            self.frames_sent += 1
        return sent

    def send_event(self, event: dict[str, Any]) -> bool:
        return self._send("BlueprintEvent", json.dumps(event, separators=(",", ":")).encode())

    # -- descriptor helpers ----------------------------------------------------
    def requested_streams(self) -> tuple[str, ...]:
        stream = (self.descriptor or {}).get("xr_stream") or {}
        return tuple(str(name) for name in stream.get("streams") or ())

    def video_feed(self) -> "dict[str, Any] | None":
        feeds = [feed for feed in (self.descriptor or {}).get("video_feeds") or [] if isinstance(feed, dict)]
        if self.endpoint.video_feed is not None:
            feeds = [feed for feed in feeds if feed.get("name") == self.endpoint.video_feed]
        return feeds[0] if feeds else None


class VideoTap:
    """Reads one robot's timed-video TCP feed and caches its parameter sets.

    ``sink(name, annex_b_nal)`` receives every NAL; :class:`FocusedVideo`
    decides whether it reaches the headset.
    """

    def __init__(self, name: str, host: str, port: int, codec: str, sink, *, retry_interval: float = 1.0) -> None:
        self.name = name
        self.host = host
        self.port = int(port)
        self.codec = codec
        self._sink = sink
        self._retry_interval = retry_interval
        self._stop = threading.Event()
        self._sock: socket.socket | None = None
        self._thread: threading.Thread | None = None
        self.nals = 0

    def start(self) -> "VideoTap":
        self._thread = threading.Thread(target=self._run, name=f"relay-video-{self.name}", daemon=True)
        self._thread.start()
        return self

    def close(self) -> None:
        self._stop.set()
        sock = self._sock
        if sock is not None:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
        if self._thread is not None:
            self._thread.join(timeout=5.0)

    def _run(self) -> None:
        while not self._stop.is_set():
            try:
                sock = socket.create_connection((self.host, self.port), timeout=2.0)
                sock.settimeout(None)
                self._sock = sock
                while not self._stop.is_set():
                    timed = read_timed_nal(sock)
                    self.nals += 1
                    self._sink(self.name, annex_b(timed.nal))
            except (OSError, ConnectionError, ValueError) as error:
                if not self._stop.is_set():
                    log.debug("video %s: %s", self.name, error)
            finally:
                sock, self._sock = self._sock, None
                if sock is not None:
                    sock.close()
            self._stop.wait(self._retry_interval)


class FocusedVideo:
    """Selects the focused robot's NALs and primes the upstream decoder.

    Every robot's latest parameter sets are cached. After a focus change the
    new robot's cached VPS/SPS/PPS are emitted immediately before its next
    keyframe, and everything before that keyframe is dropped, so the headset
    decoder never receives a P-frame referencing another robot's picture.
    """

    def __init__(self, codec: str, write: Callable[[bytes], None]) -> None:
        self.codec = codec
        self._write = write
        self._lock = threading.Lock()
        self._params: dict[str, dict[int, bytes]] = {}
        self._focused: str | None = None
        self._primed = False
        self.dropped = 0

    def set_focus(self, name: str | None) -> None:
        with self._lock:
            if name != self._focused:
                self._focused = name
                self._primed = False

    def push(self, name: str, nal: bytes) -> None:
        with self._lock:
            if is_param_set(nal, self.codec):
                kind = nal_type(nal, self.codec)
                self._params.setdefault(name, {})[int(kind or 0)] = nal
                if name == self._focused and self._primed:
                    self._write(nal)
                return
            if name != self._focused:
                return
            if not self._primed:
                if not is_keyframe(nal, self.codec):
                    self.dropped += 1
                    return
                params = self._params.get(name, {})
                for kind in sorted(params):
                    self._write(params[kind])
                self._primed = True
            self._write(nal)
