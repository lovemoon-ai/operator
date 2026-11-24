from __future__ import annotations

from dataclasses import replace
import json
import socket
import struct
import sys
import threading
import time
import unittest
import uuid

import pytest

from operator_xr._blueprint_spec import SPEC_CAPABILITY
from operator_xr.blueprint import BlueprintComponent, Blueprint
from operator_xr.session import BridgeConfig, VideoFeedConfig, XrSession

try:
    from operator_xr import _native  # noqa: F401
except ImportError:
    HAS_NATIVE = False
else:
    HAS_NATIVE = True


pytestmark = pytest.mark.loopback


def _tcp_port() -> int:
    with socket.socket() as sock:
        sock.bind(("0.0.0.0", 0))
        return int(sock.getsockname()[1])


def _udp_port() -> int:
    with socket.socket(type=socket.SOCK_DGRAM) as sock:
        sock.bind(("0.0.0.0", 0))
        return int(sock.getsockname()[1])


def _send_frame(sock: socket.socket, command: str, payload: dict) -> None:
    _send_payload(sock, command, json.dumps(payload).encode())


def _send_payload(sock: socket.socket, command: str, data: bytes) -> None:
    command_bytes = command.encode()
    sock.sendall(
        struct.pack("<i", len(command_bytes))
        + command_bytes
        + struct.pack("<i", len(data))
        + data
    )


def _recv_exact(sock: socket.socket, size: int) -> bytes:
    chunks = []
    remaining = size
    while remaining:
        chunk = sock.recv(remaining)
        if not chunk:
            raise ConnectionError("socket closed before complete command frame")
        chunks.append(chunk)
        remaining -= len(chunk)
    return b"".join(chunks)


def _recv_command(sock: socket.socket) -> tuple[str, bytes]:
    command_size = struct.unpack("<i", _recv_exact(sock, 4))[0]
    command = _recv_exact(sock, command_size).decode()
    data_size = struct.unpack("<i", _recv_exact(sock, 4))[0]
    return command, _recv_exact(sock, data_size)


def _connect_fake_headset(
    port: int, capabilities: list[str] | None = None
) -> tuple[socket.socket, dict]:
    """Connect a host socket that imitates the headset wire protocol."""
    sock = socket.create_connection(("127.0.0.1", port), timeout=2.0)
    _send_frame(
        sock,
        "Hello",
        {
            "version": "2.0",
            "capabilities": ["xr_state_v1"] if capabilities is None else capabilities,
        },
    )
    command, payload = _recv_command(sock)
    if command != "DeviceDescriptor":
        raise AssertionError(f"unexpected handshake response: {command}")
    return sock, json.loads(payload)


def _recv_named(sock: socket.socket, expected: str) -> bytes:
    deadline = time.monotonic() + 2.0
    sock.settimeout(0.25)
    while time.monotonic() < deadline:
        try:
            command, payload = _recv_command(sock)
        except socket.timeout:
            continue
        if command == expected:
            return payload
    raise AssertionError(f"timed out waiting for {expected}")


def _wait_for_socket_close(sock: socket.socket, timeout: float = 2.0) -> bool:
    deadline = time.monotonic() + timeout
    sock.settimeout(0.1)
    while time.monotonic() < deadline:
        try:
            if not sock.recv(4096):
                return True
        except socket.timeout:
            continue
        except (ConnectionError, OSError):
            return True
    return False


def _frame(frame_id: int) -> dict:
    return {
        "schema_version": 1,
        "frame_id": frame_id,
        "timestamp_ns": frame_id * 1000,
        "coordinate_space": "godot_world",
        "controllers": {},
        "hands": {},
        "motion_trackers": [],
    }


def _config() -> BridgeConfig:
    return BridgeConfig(
        name=f"operator_xr-test-{uuid.uuid4().hex}",
        pose_port=_tcp_port(),
        discovery_port=_udp_port(),
        pose_udp_port=_udp_port(),
        telemetry_port=_tcp_port(),
    )


def _wait_until(predicate, timeout: float = 2.0) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(0.01)
    return bool(predicate())


@unittest.skipUnless(HAS_NATIVE, "requires the built operator_xr native extension")
class NativeLifecycleTests(unittest.TestCase):
    @pytest.mark.fake_headset
    def test_controller_haptic_real_hello_projection_preserves_shared_keys(self):
        # Host wire coverage only, never a replacement for physical acceptance.
        config = _config()
        with XrSession(config) as session:
            declaration = Blueprint("haptic.compat", (
                BlueprintComponent.controller_haptic("left", side="left", pulse_binding="p", enabled_binding="shared"),
                BlueprintComponent.label("label", visible_binding="shared", text_binding="message"),
            ))
            for capabilities in (["xr_state_v1", "blueprint_v1"],
                    ["xr_state_v1", "blueprint_v1", "blueprint_controller_haptic_v1"]):
                session.blueprint.set_blueprint(declaration)
                session.blueprint.update({"p": 0, "shared": True, "message": "ready"})
                peer, _ = _connect_fake_headset(config.pose_port, capabilities)
                try:
                    capable = "blueprint_controller_haptic_v1" in capabilities
                    wire = json.loads(_recv_named(peer, "Blueprint"))
                    self.assertEqual(len(wire["components"]), 2 if capable else 1)
                    state = json.loads(_recv_named(peer, "BlueprintState"))
                    self.assertEqual("p" in state["values"], capable)
                    self.assertTrue(state["values"]["shared"])
                    session.blueprint.update({"p": 9, "message": "changed"})
                    state = json.loads(_recv_named(peer, "BlueprintState"))
                    self.assertEqual("p" in state["values"], capable)
                    self.assertEqual(state["values"]["message"], "changed")
                    session.blueprint.set_blueprint(declaration)
                    session.blueprint.update({"p": 10, "shared": False, "message": "replacement"})
                    wire = json.loads(_recv_named(peer, "Blueprint"))
                    self.assertEqual(len(wire["components"]), 2 if capable else 1)
                    state = json.loads(_recv_named(peer, "BlueprintState"))
                    self.assertEqual("p" in state["values"], capable)
                    self.assertFalse(state["values"]["shared"])
                finally:
                    peer.close()
                self.assertTrue(_wait_until(lambda: not session.stats().connected))
            session.blueprint.clear()

    @pytest.mark.fake_headset
    def test_text_input_real_hello_projection_preserves_shared_keys(self):
        # Host wire coverage only, never a replacement for physical acceptance.
        config = _config()
        with XrSession(config) as session:
            declaration = Blueprint("text_input.compat", (
                BlueprintComponent.text_input("prompt", title="Prompt", action="prompt.submit",
                    value_binding="prompt.text", available_binding="shared"),
                BlueprintComponent.label("label", visible_binding="shared", text_binding="message"),
            ))
            for capabilities in (["xr_state_v1", "blueprint_v1", "blueprint_controller_haptic_v1"],
                    ["xr_state_v1", "blueprint_v1", "blueprint_text_input_v1"]):
                session.blueprint.set_blueprint(declaration)
                session.blueprint.update({"prompt.text": "", "shared": True, "message": "ready"})
                peer, _ = _connect_fake_headset(config.pose_port, capabilities)
                try:
                    capable = "blueprint_text_input_v1" in capabilities
                    wire = json.loads(_recv_named(peer, "Blueprint"))
                    self.assertEqual([c["type"] for c in wire["components"]],
                        ["text_input", "label"] if capable else ["label"])
                    state = json.loads(_recv_named(peer, "BlueprintState"))
                    self.assertEqual("prompt.text" in state["values"], capable)
                    self.assertTrue(state["values"]["shared"])
                    session.blueprint.update({"prompt.text": "wave", "message": "changed"})
                    state = json.loads(_recv_named(peer, "BlueprintState"))
                    self.assertEqual("prompt.text" in state["values"], capable)
                    self.assertEqual(state["values"]["message"], "changed")
                finally:
                    peer.close()
                self.assertTrue(_wait_until(lambda: not session.stats().connected))
            session.blueprint.clear()

    @pytest.mark.fake_headset
    def test_hand_ops_real_hello_projection_preserves_shared_keys(self):
        # Host wire coverage only, never a replacement for physical acceptance.
        config = _config()
        with XrSession(config) as session:
            ack = dict(ack_sequence_binding="ui.ack.sequence", ack_result_binding="ui.ack.result")
            declaration = Blueprint("hand_ops.compat", (
                BlueprintComponent.menu_action("stop", action="stop", style="danger",
                                               intent_binding="stop.intent", **ack),
                BlueprintComponent.countdown(active_binding="cd.active",
                                             remaining_ms_binding="cd.remaining_ms",
                                             sample_binding="cd.sample", text_binding="message"),
                BlueprintComponent.menu_item("rec", title="Record", action="rec",
                                             value_binding="rec.on", **ack),
                BlueprintComponent.label("label", text_binding="message"),
            ))
            values = {"stop.intent": "stop", "cd.active": True, "cd.remaining_ms": 900,
                      "cd.sample": 1, "message": "3", "rec.on": False,
                      "ui.ack.sequence": 0, "ui.ack.result": ""}
            for capabilities in (["xr_state_v1", "blueprint_v1"],
                    ["xr_state_v1", "blueprint_v1", "blueprint_hand_ops_v1"]):
                session.blueprint.set_blueprint(declaration)
                session.blueprint.update(values)
                peer, _ = _connect_fake_headset(config.pose_port, capabilities)
                try:
                    capable = "blueprint_hand_ops_v1" in capabilities
                    wire = json.loads(_recv_named(peer, "Blueprint"))
                    self.assertEqual([c["id"] for c in wire["components"]],
                                     ["stop", "countdown", "rec", "label"] if capable
                                     else ["rec", "label"])
                    state = json.loads(_recv_named(peer, "BlueprintState"))
                    for key in ("stop.intent", "cd.active", "cd.remaining_ms", "cd.sample"):
                        self.assertEqual(key in state["values"], capable, key)
                    for key in ("message", "ui.ack.sequence", "ui.ack.result", "rec.on"):
                        self.assertIn(key, state["values"])
                    session.blueprint.update({"cd.sample": 2, "ui.ack.sequence": 5})
                    state = json.loads(_recv_named(peer, "BlueprintState"))
                    self.assertEqual("cd.sample" in state["values"], capable)
                    self.assertEqual(state["values"]["ui.ack.sequence"], 5)
                finally:
                    peer.close()
                self.assertTrue(_wait_until(lambda: not session.stats().connected))
            session.blueprint.clear()

    @pytest.mark.fake_headset
    def test_real_hello_capabilities_clear_on_disconnect_replace_and_restart(self):
        # Host wire conformance only; this socket does not establish XR coverage.
        config = _config()
        with XrSession(config) as session:
            self.assertEqual(session.stats().peer_capabilities, ())
            caps = ["xr_state_v1", "blueprint_v1", "blueprint_controller_haptic_v1",
                    "blueprint_pause_ghost_v1", "blueprint_v1@sha256:another-minor"]
            headset, _ = _connect_fake_headset(config.pose_port, caps)
            try:
                self.assertTrue(_wait_until(lambda: session.stats().peer_capabilities == tuple(caps)))
                self.assertTrue(session.stats().blueprint_supported)  # hash mismatch is diagnostic
                generation = session.stats().connection_generation
                replacement, _ = _connect_fake_headset(config.pose_port, ["xr_state_v1", "blueprint_v1"])
                try:
                    self.assertTrue(_wait_until(lambda: session.stats().connection_generation > generation))
                    self.assertEqual(session.stats().peer_capabilities, ("xr_state_v1", "blueprint_v1"))
                    self.assertTrue(session.stats().blueprint_supported)
                finally:
                    replacement.close()
                self.assertTrue(_wait_until(lambda: not session.stats().connected))
                self.assertEqual(session.stats().peer_capabilities, ())
                self.assertFalse(session.stats().blueprint_supported)
            finally:
                headset.close()
            session.close()
            self.assertEqual(session.stats().peer_capabilities, ())
            session.start()
            self.assertEqual(session.stats().peer_capabilities, ())

    @pytest.mark.fake_headset
    def test_dedicated_telemetry_capability_disables_command_mirror(self):
        config = _config()
        with XrSession(config):
            command_peer, _descriptor = _connect_fake_headset(
                config.pose_port,
                ["xr_state_v1", "dedicated_telemetry_v1"],
            )
            telemetry_peer = socket.create_connection(
                ("127.0.0.1", config.telemetry_port), timeout=2.0
            )
            try:
                command_peer.settimeout(0.2)
                with self.assertRaises(socket.timeout):
                    _recv_command(command_peer)
                telemetry_peer.settimeout(1.0)
                command, _payload = _recv_command(telemetry_peer)
                self.assertEqual(command, "Telemetry")
            finally:
                command_peer.close()
                telemetry_peer.close()

    def test_start_rejects_occupied_video_port(self):
        with socket.socket() as occupied:
            occupied.bind(("0.0.0.0", 0))
            occupied.listen(1)
            video_port = occupied.getsockname()[1]
            feed = VideoFeedConfig(
                name="occupied",
                command=(sys.executable, "-c", "import time; time.sleep(30)"),
                tcp_port=video_port,
            )
            session = XrSession(replace(_config(), video_feeds=(feed,)))
            with self.assertRaisesRegex(RuntimeError, f"video TCP port {video_port}"):
                session.start()

    @pytest.mark.fake_headset
    def test_descriptor_carries_python_sdk_stereo_video_feed(self):
        video_port = _tcp_port()
        feed = VideoFeedConfig(
            name="simulation_head",
            command=(sys.executable, "-c", "import time; time.sleep(30)"),
            tcp_port=video_port,
            width=2560,
            height=720,
            fps=30,
            stereo=True,
        )
        config = replace(_config(), video_feeds=(feed,))
        with XrSession(config):
            peer, descriptor = _connect_fake_headset(config.pose_port)
            try:
                self.assertEqual(
                    descriptor["video_feeds"],
                    [
                        {
                            "name": "simulation_head",
                            "display": "simulation_head",
                            "port": video_port,
                            "width": 2560,
                            "height": 720,
                            "fps": 30,
                            "stereo": True,
                            "transport": "tcp",
                            "udp_port": 0,
                            "codec": "h264",
                        }
                    ],
                )
            finally:
                peer.close()

    @pytest.mark.fake_headset
    def test_descriptor_carries_exact_requested_tracking_streams(self):
        for streams in (("controllers",), ("head", "controllers", "body"), ("motion_trackers",)):
            with self.subTest(streams=streams):
                config = replace(_config(), streams=streams)
                with XrSession(config):
                    peer, descriptor = _connect_fake_headset(config.pose_port)
                    try:
                        self.assertEqual(descriptor["xr_stream"]["streams"], list(streams))
                        self.assertEqual(descriptor["xr_stream"]["schema_version"], 1)
                    finally:
                        peer.close()

    def test_native_rejects_empty_unknown_and_duplicate_streams(self):
        for streams in ([], ["all"], ["body", "body"]):
            with self.subTest(streams=streams), self.assertRaises(ValueError):
                _native.NativeSession(streams=streams)

    def test_standalone_blueprint_publisher_uses_rust_core(self) -> None:
        publisher = _native.NativeBlueprintPublisher()
        self.assertEqual(publisher.blueprint_spec_version(), 1)
        self.assertEqual(len(publisher.blueprint_spec_sha256()), 64)
        publisher.set_blueprint_json(
            json.dumps(
                {
                    "schema": "operator.blueprint.v1",
                    "blueprint_id": "native.publisher",
                    "revision": 1,
                    "components": [
                        {
                            "id": "status",
                            "type": "status_lamp",
                            "bindings": {"state": "status"},
                        }
                    ],
                }
            )
        )
        self.assertEqual(
            publisher.update_blueprint_values_json('{"status":"active"}', 10), 1
        )
        with self.assertRaisesRegex(ValueError, "not bound"):
            publisher.update_blueprint_values_json('{"unknown":true}', 11)
        self.assertEqual(
            publisher.update_blueprint_values_json('{"status":"idle"}', 12), 2
        )
        state = json.loads(publisher.state_message_json())
        self.assertEqual(state["state"]["values"], {"status": "idle"})
        publisher.clear_blueprint()
        with self.assertRaisesRegex(RuntimeError, "no active Blueprint"):
            publisher.definition_message_json()

    @pytest.mark.fake_headset
    def test_blueprint_round_trips_through_native_bridge(self) -> None:
        config = _config()
        session = XrSession(config)
        session.blueprint.set_blueprint(
            Blueprint(
                blueprint_id="native.blueprint",
                components=(
                    BlueprintComponent.palm_menu(
                        "hand_control",
                        title="Hand control",
                        action="toggle_unlock",
                        value_binding="hand.unlocked",
                        available_binding="hand.available",
                    ),
                ),
            )
        )
        session.blueprint.update(
            {"hand.unlocked": False, "hand.available": True}, timestamp_ns=10
        )
        session.start()
        headset = None
        try:
            headset, descriptor = _connect_fake_headset(
                config.pose_port,
                ["xr_state_v1", "blueprint_v1", SPEC_CAPABILITY],
            )
            self.assertTrue(descriptor["capabilities"]["blueprint_v1"])
            blueprint = json.loads(_recv_named(headset, "Blueprint"))
            state = json.loads(_recv_named(headset, "BlueprintState"))
            self.assertEqual(blueprint["blueprint_id"], "native.blueprint")
            self.assertEqual(state["values"]["hand.available"], True)

            _send_frame(
                headset,
                "BlueprintEvent",
                {
                    "schema": "operator.blueprint_event.v1",
                    "blueprint_id": "native.blueprint",
                    "blueprint_revision": 1,
                    "sequence": 1,
                    "timestamp_ns": 20,
                    "component_id": "hand_control",
                    "action": "toggle_unlock",
                    "value": True,
                },
            )
            event = session.blueprint.poll_event(timeout=1.0)
            self.assertIsNotNone(event)
            assert event is not None
            self.assertEqual(event.component_id, "hand_control")
            self.assertTrue(event.value)

            session.blueprint.clear()
            self.assertIsNone(json.loads(_recv_named(headset, "Blueprint")))
        finally:
            if headset is not None:
                headset.close()
            session.close()

    def test_start_raises_when_pose_port_is_in_use(self) -> None:
        with socket.socket() as occupied:
            occupied.bind(("0.0.0.0", 0))
            occupied.listen()
            config = BridgeConfig(
                name=f"operator_xr-test-{uuid.uuid4().hex}",
                pose_port=int(occupied.getsockname()[1]),
                discovery_port=_udp_port(),
                pose_udp_port=_udp_port(),
                telemetry_port=_tcp_port(),
            )
            session = XrSession(config)
            with self.assertRaisesRegex(RuntimeError, "binding XR pose TCP port"):
                session.start()
            self.assertFalse(session.is_running)

    def test_start_raises_when_udp_or_telemetry_port_is_in_use(self) -> None:
        with socket.socket(type=socket.SOCK_DGRAM) as occupied_udp:
            occupied_udp.bind(("0.0.0.0", 0))
            session = XrSession(
                replace(_config(), pose_udp_port=int(occupied_udp.getsockname()[1]))
            )
            with self.assertRaisesRegex(RuntimeError, "binding XR pose UDP port"):
                session.start()
            self.assertFalse(session.is_running)

        with socket.socket() as occupied_telemetry:
            occupied_telemetry.bind(("0.0.0.0", 0))
            occupied_telemetry.listen()
            session = XrSession(
                replace(
                    _config(), telemetry_port=int(occupied_telemetry.getsockname()[1])
                )
            )
            with self.assertRaisesRegex(RuntimeError, "binding XR telemetry TCP port"):
                session.start()
            self.assertFalse(session.is_running)

    @pytest.mark.fake_headset
    def test_restart_clears_stale_frame_and_accepts_reset_frame_id(self) -> None:
        config = _config()
        session = XrSession(config).start()
        first_headset, descriptor = _connect_fake_headset(config.pose_port)
        try:
            self.assertEqual(descriptor["xr_stream"]["schema_version"], 1)
            self.assertEqual(descriptor["xr_stream"]["rate_hz"], 72)
            self.assertEqual(descriptor["xr_stream"]["streams"], ["head", "controllers", "hands"])
            _send_frame(first_headset, "XrStateFrame", _frame(900))
            self.assertEqual(session.wait_next(timeout=1.0).frame_id, 900)
            self.assertEqual(session.latest().frame_id, 900)
            self.assertTrue(session.stats().connected)
        finally:
            first_headset.close()
            session.close()

        session.start()
        try:
            self.assertIsNone(session.latest())
            self.assertIsNone(session.wait_next(0, timeout=0.0))
            self.assertEqual(session.stats().frames_received, 0)

            second_headset, _descriptor = _connect_fake_headset(config.pose_port)
            try:
                _send_frame(second_headset, "XrStateFrame", _frame(1))
                self.assertEqual(session.wait_next(0, timeout=1.0).frame_id, 1)
            finally:
                second_headset.close()
        finally:
            session.close()

    @pytest.mark.fake_headset
    def test_headset_reconnect_accepts_reset_frame_id_without_session_restart(self) -> None:
        config = _config()
        session = XrSession(config).start()
        first_headset, _descriptor = _connect_fake_headset(config.pose_port)
        try:
            _send_frame(first_headset, "XrStateFrame", _frame(900))
            self.assertEqual(session.wait_next(0, timeout=1.0).frame_id, 900)
            first_headset.close()
            self.assertTrue(_wait_until(lambda: not session.stats().connected))

            second_headset, _descriptor = _connect_fake_headset(config.pose_port)
            try:
                _send_frame(second_headset, "XrStateFrame", _frame(1))
                reset = session.wait_next(900, timeout=1.0)
                self.assertIsNotNone(reset)
                self.assertEqual(reset.frame_id, 1)
                self.assertIsNone(session.wait_next(1, timeout=0.0))
            finally:
                second_headset.close()
        finally:
            first_headset.close()
            session.close()

    @pytest.mark.fake_headset
    def test_sdk_rejects_headset_without_xr_state_capability(self) -> None:
        config = _config()
        session = XrSession(config).start()
        headset = socket.create_connection(("127.0.0.1", config.pose_port), timeout=2.0)
        try:
            _send_frame(headset, "Hello", {"version": "2.0", "capabilities": []})
            self.assertTrue(_wait_for_socket_close(headset))
            self.assertTrue(
                _wait_until(
                    lambda: "xr_state_v1" in (session.stats().last_error or "")
                )
            )
            self.assertFalse(session.stats().connected)
            self.assertEqual(session.stats().frames_received, 0)
        finally:
            headset.close()
            session.close()

    @pytest.mark.fake_headset
    def test_new_sdk_headset_replaces_previous_connection(self) -> None:
        config = _config()
        session = XrSession(config).start()
        first_headset, _descriptor = _connect_fake_headset(config.pose_port)
        second_headset = None
        try:
            second_headset, _descriptor = _connect_fake_headset(config.pose_port)
            self.assertTrue(_wait_for_socket_close(first_headset))
            self.assertTrue(session.stats().connected)

            _send_frame(second_headset, "XrStateFrame", _frame(7))
            self.assertEqual(session.wait_next(0, timeout=1.0).frame_id, 7)
            self.assertTrue(session.stats().connected)
        finally:
            first_headset.close()
            if second_headset is not None:
                second_headset.close()
            session.close()

    def test_invalid_timeout_and_discovery_target_are_rejected(self) -> None:
        with self.assertRaisesRegex(ValueError, "invalid discovery target"):
            XrSession(BridgeConfig(discovery_unicast_targets=("not-an-ip",)))

        session = XrSession(_config()).start()
        try:
            with self.assertRaisesRegex(ValueError, "finite and non-negative"):
                session.wait_next(timeout=-0.1)
            with self.assertRaisesRegex(ValueError, "finite and non-negative"):
                session.wait_next(timeout=float("nan"))
        finally:
            session.close()

    @pytest.mark.fake_headset
    def test_parse_errors_are_observable_and_valid_stream_recovers(self) -> None:
        config = _config()
        session = XrSession(config).start()
        headset, _descriptor = _connect_fake_headset(config.pose_port)
        try:
            unsupported = _frame(1)
            unsupported["schema_version"] = 99
            _send_frame(headset, "XrStateFrame", unsupported)
            _send_payload(headset, "XrStateFrame", b"{")
            self.assertTrue(_wait_until(lambda: session.stats().parse_errors == 2))
            stats = session.stats()
            self.assertEqual(stats.frames_received, 0)
            self.assertIsNotNone(stats.last_error)

            _send_frame(headset, "XrStateFrame", _frame(2))
            self.assertEqual(session.wait_next(timeout=1.0).frame_id, 2)
            stats = session.stats()
            self.assertEqual(stats.frames_received, 1)
            self.assertEqual(stats.parse_errors, 2)
            self.assertEqual(stats.last_frame_id, 2)
            self.assertEqual(stats.last_timestamp_ns, 2000)
        finally:
            headset.close()
            session.close()

    @pytest.mark.fake_headset
    def test_disconnect_updates_stats_and_close_unblocks_waiter(self) -> None:
        config = _config()
        session = XrSession(config).start()
        headset, _descriptor = _connect_fake_headset(config.pose_port)
        self.assertTrue(session.stats().connected)
        headset.close()
        self.assertTrue(_wait_until(lambda: not session.stats().connected))

        result = []
        waiter = threading.Thread(target=lambda: result.append(session.wait_next(timeout=None)))
        waiter.start()
        self.assertTrue(waiter.is_alive())
        session.close()
        waiter.join(timeout=2.0)
        self.assertFalse(waiter.is_alive())
        self.assertEqual(result, [None])
        self.assertFalse(session.is_running)

    def test_start_and_close_are_idempotent(self) -> None:
        session = XrSession(_config())
        session.start()
        session.start()
        self.assertTrue(session.is_running)
        session.close()
        session.close()
        self.assertFalse(session.is_running)


if __name__ == "__main__":
    unittest.main()
