"""End to end: fake headset -> relay -> two unmodified XrSession robot programs.

Everything here is real except the headset: the robots and the relay's
upstream side are native ``XrSession`` bridges on loopback ports.
"""

from __future__ import annotations

import json
import socket
import sys
import textwrap
import threading
import time
import unittest
import uuid

import pytest

from operator_xr.blueprint import Blueprint, BlueprintComponent
from operator_xr.relay import Relay, RelayConfig, RobotEndpoint
from operator_xr.relay.policy import FOCUS_LABEL_ID
from operator_xr.relay.wire import (
    BASELINE_CAPABILITIES,
    encode_command,
    read_command,
    read_timed_nal,
    robot_hello_capabilities,
)
from operator_xr.session import BridgeConfig, VideoFeedConfig, XrSession

try:
    from operator_xr import _native  # noqa: F401
except ImportError:
    HAS_NATIVE = False
else:
    HAS_NATIVE = True

pytestmark = [pytest.mark.loopback, pytest.mark.fake_headset]


class _Ports:
    """Hands out distinct free ports, holding each until the batch is released.

    Picking ports one at a time and closing them immediately lets two picks
    (or an outgoing client socket) collide under a loaded test run.
    """

    def __init__(self) -> None:
        self._held: list[socket.socket] = []

    def _take(self, kind: int) -> int:
        sock = socket.socket(type=kind)
        sock.bind(("0.0.0.0", 0))
        self._held.append(sock)
        return int(sock.getsockname()[1])

    def tcp(self) -> int:
        return self._take(socket.SOCK_STREAM)

    def udp(self) -> int:
        return self._take(socket.SOCK_DGRAM)

    def release(self) -> None:
        for sock in self._held:
            sock.close()
        self._held.clear()


# Writes an endless H.264-shaped Annex-B stream whose NAL payloads carry the
# robot's tag, so the test can tell which robot's picture reaches the headset.
VIDEO_SOURCE = textwrap.dedent(
    """
    import sys, time
    tag = sys.argv[1].encode()
    out = sys.stdout.buffer
    start = b"\\x00\\x00\\x00\\x01"
    index = 0
    while True:
        if index % 5 == 0:
            out.write(start + b"\\x67" + tag + b"-sps" + start + b"\\x68" + tag + b"-pps")
            out.write(start + b"\\x65" + tag + b"-idr%d" % index)
        else:
            out.write(start + b"\\x41" + tag + b"-pframe%d" % index)
        out.flush()
        index += 1
        time.sleep(0.02)
    """
)


def _robot_config(name: str, streams: tuple[str, ...], ports: _Ports) -> BridgeConfig:
    feed = VideoFeedConfig(
        name="head",
        command=(sys.executable, "-c", VIDEO_SOURCE, name),
        tcp_port=ports.tcp(),
        width=640,
        height=480,
    )
    return BridgeConfig(
        name=f"relay-test-{name}-{uuid.uuid4().hex[:8]}",
        pose_port=ports.tcp(),
        discovery_port=ports.udp(),
        pose_udp_port=ports.udp(),
        telemetry_port=ports.tcp(),
        streams=streams,
        video_feeds=(feed,),
    )


def _robot(config: BridgeConfig) -> XrSession:
    name = config.name.split("-")[2]
    session = XrSession(config).start()
    session.blueprint.set_blueprint(
        Blueprint(
            blueprint_id=f"{name}-ui",
            revision=1,
            components=(
                BlueprintComponent.label(f"{name}-status", text=f"{name} ready"),
                BlueprintComponent.menu_item(
                    f"{name}-home", title="Home", action="home", value_binding=f"{name}_home"
                ),
            ),
        )
    )
    return session


def _controller(**values) -> dict:
    return {
        "pose": {"valid": True, "sample_timestamp_ns": 1, "position": [0.1, 1.0, -0.2], "rotation": [0, 0, 0, 1]},
        "input": {"sample_timestamp_ns": 1, "values": dict(values)},
        "interaction_profile": "controller",
    }


HEADSET_CAPABILITIES = ("xr_state_v1", "blueprint_v1", "dedicated_telemetry_v1")


class FakeHeadset:
    def __init__(self, port: int, capabilities: tuple[str, ...] = HEADSET_CAPABILITIES) -> None:
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=5.0)
        hello = {"version": "2.0", "capabilities": list(capabilities)}
        self.sock.sendall(encode_command("Hello", json.dumps(hello).encode()))
        command, payload = read_command(self.sock)
        assert command == "DeviceDescriptor", command
        self.descriptor = json.loads(payload)
        self.frame_id = 0
        self.blueprints: list[dict] = []
        self.states: list[dict] = []
        self._lock = threading.Lock()
        self._reader = threading.Thread(target=self._read, daemon=True)
        self._reader.start()

    def _read(self) -> None:
        try:
            while True:
                command, payload = read_command(self.sock)
                if command == "Blueprint" and payload and payload != b"null":
                    with self._lock:
                        self.blueprints.append(json.loads(payload))
                elif command == "BlueprintState":
                    with self._lock:
                        self.states.append(json.loads(payload))
        except (OSError, ConnectionError, ValueError):
            return

    def latest_state(self) -> dict | None:
        with self._lock:
            return self.states[-1] if self.states else None

    def latest_blueprint(self) -> dict | None:
        with self._lock:
            return self.blueprints[-1] if self.blueprints else None

    def send(self, left: dict | None = None, right: dict | None = None, *, body: bool = False) -> None:
        self.frame_id += 1
        frame = {
            "schema_version": 1,
            "frame_id": self.frame_id,
            "timestamp_ns": 1_000_000 + self.frame_id,
            "coordinate_space": "godot_world",
            "head": {"valid": True, "sample_timestamp_ns": 1, "position": [0, 1.6, 0], "rotation": [0, 0, 0, 1]},
            "controllers": {"left": left, "right": right},
            "hands": {"left": None, "right": None},
            "body": {"active": True, "sample_timestamp_ns": 1, "joint_set": "pico_bd_24", "joints": []} if body else None,
            "motion_trackers": [],
        }
        self.sock.sendall(encode_command("XrStateFrame", json.dumps(frame).encode()))

    def hold(self, left: dict | None = None, right: dict | None = None, *, body: bool = False,
             frames: int = 4) -> None:
        """Keep one input state for a few frames, like a real 72 Hz headset.

        The bridge is latest-wins, so a single-frame release could be
        coalesced away by the next frame; people hold states far longer.
        """
        for _ in range(frames):
            self.send(left, right, body=body)
            time.sleep(0.03)

    def send_event(self, blueprint: dict, component_id: str, sequence: int) -> None:
        event = {
            "schema": "operator.blueprint_event.v1",
            "blueprint_id": blueprint["blueprint_id"],
            "blueprint_revision": blueprint["revision"],
            "sequence": sequence,
            "timestamp_ns": 5,
            "component_id": component_id,
            "action": "home",
            "value": True,
        }
        self.sock.sendall(encode_command("BlueprintEvent", json.dumps(event).encode()))

    def close(self) -> None:
        # shutdown first: close() alone does not wake the reader thread, and
        # the peer would not see the disconnect until it does.
        try:
            self.sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        self.sock.close()


def _wait(predicate, timeout: float = 5.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = predicate()
        if value:
            return value
        time.sleep(0.02)
    return predicate()


class FrameLog:
    """Collects the frames one robot program actually receives."""

    def __init__(self, session: XrSession) -> None:
        self.session = session
        self.frames = []
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)
        self._thread.start()

    def _run(self) -> None:
        frame_id = 0
        while not self._stop.is_set():
            frame = self.session.wait_next(frame_id, 0.05)
            if frame is not None:
                frame_id = frame.frame_id
                self.frames.append(frame)

    def grips(self) -> list[float]:
        return [
            frame.controllers.right.input.value("grip") if frame.controllers.right else 0.0
            for frame in self.frames
        ]

    def close(self) -> None:
        self._stop.set()
        self._thread.join(timeout=2.0)


@unittest.skipUnless(HAS_NATIVE, "requires the built operator_xr native extension")
class RelayLoopbackTests(unittest.TestCase):
    RELAY_OPTIONS: dict = {}

    def setUp(self) -> None:
        for attempt in range(3):
            try:
                self._start_stack()
                return
            except RuntimeError as error:
                self.doCleanups()
                if "Address already in use" not in str(error) or attempt == 2:
                    raise

    def _start_stack(self) -> None:
        ports = _Ports()
        config_a = _robot_config("alpha", ("head", "controllers", "body"), ports)
        config_b = _robot_config("beta", ("head", "controllers"), ports)
        self.config = RelayConfig(
            robots=(
                RobotEndpoint("alpha", "127.0.0.1", config_a.pose_port),
                RobotEndpoint("beta", "127.0.0.1", config_b.pose_port),
            ),
            name=f"relay-test-{uuid.uuid4().hex[:8]}",
            pose_port=ports.tcp(),
            discovery_port=ports.udp(),
            pose_udp_port=ports.udp(),
            telemetry_port=ports.tcp(),
            video_port=ports.tcp(),
            **self.RELAY_OPTIONS,
        )
        ports.release()
        self.robot_a = _robot(config_a)
        self.addCleanup(self.robot_a.close)
        self.robot_b = _robot(config_b)
        self.addCleanup(self.robot_b.close)
        self.relay = Relay(self.config).start()
        self.addCleanup(self.relay.close)
        self.stop = threading.Event()
        self.runner = threading.Thread(target=self.relay.run, args=(self.stop,), daemon=True)
        self.runner.start()
        self.addCleanup(self.runner.join, 2.0)
        self.addCleanup(self.stop.set)
        self.log_a = FrameLog(self.robot_a)
        self.log_b = FrameLog(self.robot_b)
        self.addCleanup(self.log_a.close)
        self.addCleanup(self.log_b.close)
        self.headset = self._connect_headset()

    def _connect_headset(self, capabilities: tuple[str, ...] = HEADSET_CAPABILITIES) -> "FakeHeadset":
        """Connect a headset and wait until every robot was re-dialled with its Hello."""
        headset = FakeHeadset(self.config.pose_port, capabilities)
        self.addCleanup(headset.close)
        wanted = list(robot_hello_capabilities(capabilities))

        def settled() -> bool:
            status = self.relay.status()
            return status["robot_capabilities"] == wanted and all(
                robot["connected"] and robot["hello_capabilities"] == wanted
                for robot in status["robots"].values()
            )

        assert _wait(settled), self.relay.status()
        return headset

    def test_relay_descriptor_requests_union_of_robot_streams_and_one_video_feed(self):
        descriptor = self.headset.descriptor
        self.assertEqual(descriptor["xr_stream"]["streams"], ["head", "controllers", "body"])
        self.assertEqual([feed["port"] for feed in descriptor["video_feeds"]], [self.config.video_port])
        self.assertTrue(descriptor["capabilities"].get("blueprint_v1"))
        self.assertEqual(self.relay.status()["robots"]["alpha"]["video"], True)

    def test_focus_latch_switch_and_blueprint_routing(self):
        headset = self.headset
        blueprint = _wait(lambda: (b := headset.latest_blueprint()) and b["blueprint_id"] == "alpha-ui" and b)
        self.assertTrue(blueprint, "alpha's Blueprint never reached the headset")
        ids = [component["id"] for component in blueprint["components"]]
        self.assertIn("alpha-status", ids)
        label = next(c for c in blueprint["components"] if c["id"] == FOCUS_LABEL_ID)
        self.assertIn("alpha (1/2)", label["properties"]["text"])

        # Grip held from the first frame: alpha is latched and sees only neutral input.
        headset.hold(right=_controller(grip=1.0), body=True)
        self.assertTrue(_wait(lambda: len(self.log_a.frames) >= 1))
        self.assertEqual(set(self.log_a.grips()), {0.0})
        self.assertTrue(all(frame.body is None for frame in self.log_a.frames))

        # Release, then engage: alpha moves and receives the body it requested.
        headset.hold(right=_controller(grip=0.0), body=True)
        headset.hold(right=_controller(grip=1.0), body=True)
        self.assertTrue(_wait(lambda: 1.0 in self.log_a.grips()))
        self.assertIsNotNone(self.log_a.frames[-1].body)
        self.assertEqual(self.log_b.frames, [])

        # Press Y with the grip still held: focus moves to beta, latched.
        before_switch = len(self.log_a.frames)
        headset.hold(left=_controller(by_button=1.0), right=_controller(grip=1.0), body=True)
        self.assertTrue(_wait(lambda: len(self.log_b.frames) >= 1))
        # The release burst reaches alpha (its bridge is latest-wins, so the
        # identical neutral frames may coalesce into one).
        self.assertTrue(_wait(lambda: len(self.log_a.frames) > before_switch))
        time.sleep(0.1)
        self.assertEqual(set(self.log_a.grips()[before_switch:]), {0.0})
        self.assertEqual(set(self.log_b.grips()), {0.0})
        for frame in self.log_b.frames:
            self.assertEqual(frame.controllers.left.input.value("by_button"), 0.0)
            self.assertIsNone(frame.body)  # beta never asked for body tracking

        beta_blueprint = _wait(lambda: (b := headset.latest_blueprint()) and b["blueprint_id"] == "beta-ui" and b)
        self.assertTrue(beta_blueprint, "beta's Blueprint never replaced alpha's")
        label = next(c for c in beta_blueprint["components"] if c["id"] == FOCUS_LABEL_ID)
        self.assertIn("beta (2/2)", label["properties"]["text"])

        # Release and re-engage: beta moves; alpha receives nothing more.
        after_release = len(self.log_a.frames)
        headset.hold(left=_controller(by_button=0.0), right=_controller(grip=0.0), body=True)
        headset.hold(right=_controller(grip=1.0), body=True)
        self.assertTrue(_wait(lambda: 1.0 in self.log_b.grips()))
        time.sleep(0.1)
        self.assertEqual(len(self.log_a.frames), after_release)

        # A menu event on beta's UI reaches beta's program, not alpha's.
        headset.send_event(beta_blueprint, "beta-home", 1)
        event = self.robot_b.blueprint.poll_event(2.0)
        self.assertIsNotNone(event)
        self.assertEqual((event.component_id, event.action), ("beta-home", "home"))
        self.assertIsNone(self.robot_a.blueprint.poll_event(0.1))
        self.assertEqual(self.relay.status()["focused"], ["beta"])

    def test_upstream_gap_releases_focused_robot(self):
        headset = self.headset
        headset.hold()
        headset.hold(right=_controller(grip=1.0))
        self.assertTrue(_wait(lambda: 1.0 in self.log_a.grips()))
        count = len(self.log_a.frames)
        # Stop sending: after gap_timeout alpha gets neutral frames, then silence.
        self.assertTrue(_wait(lambda: len(self.log_a.frames) >= count + 1, timeout=2.0))
        self.assertEqual(self.log_a.grips()[-1], 0.0)
        self.assertTrue(self.relay.status()["latched"])

    def test_focused_robot_restart_relatches_and_reloads_its_blueprint(self):
        headset = self.headset
        headset.hold()
        headset.hold(right=_controller(grip=1.0))
        self.assertTrue(_wait(lambda: 1.0 in self.log_a.grips()))
        config_a = self.robot_a.config
        self.log_a.close()
        self.robot_a.close()
        gone = _wait(lambda: (b := headset.latest_blueprint()) and "disconnected" in json.dumps(b) and b)
        self.assertTrue(gone, "headset never learned that alpha disconnected")
        self.assertEqual(gone["blueprint_id"], "operator_relay")

        self.robot_a = _robot(config_a)
        self.addCleanup(self.robot_a.close)
        self.log_a = FrameLog(self.robot_a)
        self.addCleanup(self.log_a.close)
        self.assertTrue(_wait(lambda: self.relay.status()["robots"]["alpha"]["connected"], timeout=5.0))
        back = _wait(lambda: (b := headset.latest_blueprint()) and b["blueprint_id"] == "alpha-ui" and b)
        self.assertTrue(back, "alpha's Blueprint was not reloaded after it restarted")
        # Still squeezing across the restart: the new alpha stays neutral.
        headset.hold(right=_controller(grip=1.0))
        self.assertTrue(_wait(lambda: len(self.log_a.frames) >= 1))
        self.assertEqual(set(self.log_a.grips()), {0.0})
        headset.hold()
        headset.hold(right=_controller(grip=1.0))
        self.assertTrue(_wait(lambda: 1.0 in self.log_a.grips()))

    def test_robots_see_the_real_headset_capabilities_not_the_relays(self):
        # The default fake headset has no optional Blueprint features: neither
        # do the robots, although the relay itself understands them.
        caps = _wait(lambda: self.robot_a.stats().peer_capabilities)
        self.assertNotIn("blueprint_controller_haptic_v1", caps)
        self.assertNotIn("blueprint_pause_ghost_v1", caps)

        # A newer headset replaces it: robots are re-dialled with its features,
        # minus what the relay cannot carry (capture) or does not know.
        self.headset.close()
        newer = ("xr_state_v1", "dedicated_telemetry_v1", "blueprint_v1", "blueprint_v1@sha256:feed",
                 "blueprint_pause_ghost_v1", "blueprint_controller_haptic_v1", "capture_streams_v1",
                 "hand_tracking", "future_feature_v9")
        self.headset = self._connect_headset(newer)
        for robot in (self.robot_a, self.robot_b):
            caps = _wait(lambda: (c := robot.stats().peer_capabilities) and "blueprint_pause_ghost_v1" in c and c)
            self.assertTrue(caps, robot.stats())
            self.assertIn("blueprint_controller_haptic_v1", caps)
            self.assertIn("blueprint_v1@sha256:feed", caps)
            self.assertIn("hand_tracking", caps)
            self.assertNotIn("capture_streams_v1", caps)
            self.assertNotIn("future_feature_v9", caps)
        # The robot still sees "capture unsupported", as documented.
        self.assertFalse(self.robot_a.stats().capture_streams_supported)

        # Headset gone: robots fall back to the baseline, never keep the old peer's.
        self.headset.close()
        self.assertTrue(_wait(lambda: tuple(self.robot_a.stats().peer_capabilities) == BASELINE_CAPABILITIES),
                        (self.robot_a.stats(), self.relay.status()))

    def test_haptics_reach_only_a_headset_that_supports_them(self):
        haptic = Blueprint(
            blueprint_id="alpha-ui",
            revision=2,
            components=(
                BlueprintComponent.label("alpha-status", text="alpha ready", visible_binding="shared"),
                BlueprintComponent.controller_haptic("alpha-buzz", side="right", pulse_binding="buzz",
                                                     enabled_binding="shared"),
            ),
        )
        self.robot_a.blueprint.set_blueprint(haptic)

        def alpha_types():
            blueprint = self.headset.latest_blueprint()
            if not blueprint or blueprint["blueprint_id"] != "alpha-ui" or blueprint["revision"] != 2:
                return None
            return {c["type"] for c in blueprint["components"]}

        types = _wait(alpha_types)
        self.assertTrue(types, self.headset.latest_blueprint())
        self.assertNotIn("controller_haptic", types)
        self.assertIn("label", types)

        self.headset.close()
        self.headset = self._connect_headset(HEADSET_CAPABILITIES + ("blueprint_controller_haptic_v1",))
        types = _wait(lambda: (t := alpha_types()) and "controller_haptic" in t and t)
        self.assertTrue(types, self.headset.latest_blueprint())
        self.robot_a.blueprint.update({"buzz": 7, "shared": True})
        state = _wait(lambda: (st := self.headset.latest_state()) and st["values"].get("buzz") == 7 and st)
        self.assertTrue(state, self.headset.latest_state())

    def test_unknown_controller_input_stays_unknown_and_release_is_explicit(self):
        headset = self.headset
        headset.hold()
        headset.hold(right=_controller(grip=1.0, trigger=0.0))
        self.assertTrue(_wait(lambda: 1.0 in self.log_a.grips()))
        # The right controller stops sending its input object: the robot sees
        # "unknown", not a fabricated release.
        no_input = {k: v for k, v in _controller().items() if k != "input"}
        headset.hold(right=no_input)
        snapshot = _wait(lambda: (s := self.robot_a.latest_snapshot()) and s.input_present == (False, False) and s)
        self.assertTrue(snapshot, self.robot_a.latest_snapshot())
        # Focus moves away: alpha receives an explicit zero for every key it saw.
        count = len(self.log_a.frames)
        self.relay.set_focus("beta")
        self.assertTrue(_wait(lambda: len(self.log_a.frames) > count))
        last = self.log_a.frames[-1]
        self.assertEqual(last.controllers.right.input.values, {"grip": 0.0, "trigger": 0.0})
        snapshot = self.robot_a.latest_snapshot()
        self.assertEqual(snapshot.input_present[1], True)

    def test_video_follows_focus(self):
        video = socket.create_connection(("127.0.0.1", self.config.video_port), timeout=5.0)
        self.addCleanup(video.close)
        video.settimeout(5.0)

        def next_tag_containing(tag: bytes, limit: int = 400) -> bytes | None:
            for _ in range(limit):
                nal = read_timed_nal(video).nal
                if tag in nal:
                    return nal
            return None

        self.assertIsNotNone(next_tag_containing(b"alpha-idr"))
        self.relay.set_focus("beta")
        # The first beta picture is its parameter sets followed by a keyframe.
        seen = []
        for _ in range(400):
            nal = read_timed_nal(video).nal
            if b"beta" in nal:
                seen.append(nal)
                if b"beta-idr" in nal:
                    break
        self.assertTrue(seen and b"beta-idr" in seen[-1], seen[:5])
        self.assertFalse(any(b"beta-pframe" in nal for nal in seen), "P-frame before beta's keyframe")
        self.assertTrue(any(b"beta-sps" in nal for nal in seen))
        for _ in range(20):
            self.assertNotIn(b"alpha", read_timed_nal(video).nal)


@unittest.skipUnless(HAS_NATIVE, "requires the built operator_xr native extension")
class RelaySyncLoopbackTests(unittest.TestCase):
    """Sync mode + merged view: both robots follow the operator and are both shown."""

    RELAY_OPTIONS = {"sync": True, "initial_focus": "*", "view": "all", "spacing": 1.2}
    setUp = RelayLoopbackTests.setUp
    _start_stack = RelayLoopbackTests._start_stack
    _connect_headset = RelayLoopbackTests._connect_headset

    def test_both_robots_follow_and_both_are_shown(self):
        headset = self.headset
        merged = _wait(lambda: (b := headset.latest_blueprint())
                       and {"alpha:alpha-status", "beta:beta-status"} <= {c["id"] for c in b["components"]} and b)
        self.assertTrue(merged, f"no merged Blueprint; last={headset.latest_blueprint()}")
        self.assertEqual(merged["blueprint_id"], "operator_relay")
        by_id = {c["id"]: c for c in merged["components"]}
        self.assertEqual(by_id["alpha:alpha-status"]["transform"]["position"][0], -0.6)
        self.assertEqual(by_id["beta:beta-status"]["transform"]["position"][0], 0.6)
        self.assertEqual(by_id["beta:beta-home"]["properties"]["title"], "beta: Home")
        self.assertIn("all robots", by_id[FOCUS_LABEL_ID]["properties"]["text"])

        # One motion drives both robots, after both latches clear.
        headset.hold(right=_controller(grip=1.0))
        self.assertTrue(_wait(lambda: self.log_a.frames and self.log_b.frames))
        self.assertEqual(set(self.log_a.grips() + self.log_b.grips()), {0.0})
        headset.hold()
        headset.hold(right=_controller(grip=1.0))
        self.assertTrue(_wait(lambda: 1.0 in self.log_a.grips() and 1.0 in self.log_b.grips()))
        # Each still receives only its own requested streams.
        headset.hold(right=_controller(grip=1.0), body=True)
        self.assertTrue(_wait(lambda: any(f.body is not None for f in self.log_a.frames)))
        self.assertTrue(all(f.body is None for f in self.log_b.frames))

        # Robot state reaches the headset under the robot's namespace.
        self.robot_b.blueprint.update({"beta_home": True})
        state = _wait(lambda: (st := headset.latest_state()) and st["values"].get("beta:beta_home") is True and st)
        self.assertTrue(state, f"namespaced state never arrived; last={headset.latest_state()}")
        self.assertEqual(state["blueprint_id"], "operator_relay")

        # A menu event on beta's namespaced item reaches beta, in beta's own ids.
        headset.send_event(headset.latest_blueprint(), "beta:beta-home", 1)
        event = self.robot_b.blueprint.poll_event(2.0)
        self.assertIsNotNone(event)
        self.assertEqual((event.blueprint_id, event.component_id), ("beta-ui", "beta-home"))
        self.assertIsNone(self.robot_a.blueprint.poll_event(0.1))

        # Y cycles all -> alpha alone: beta is released and gets nothing more.
        headset.hold(left=_controller(by_button=1.0))
        self.assertTrue(_wait(lambda: self.relay.status()["focused"] == ["alpha"]))
        time.sleep(0.2)
        beta_count = len(self.log_b.frames)
        headset.hold(right=_controller(grip=1.0))
        time.sleep(0.2)
        self.assertEqual(len(self.log_b.frames), beta_count)
        self.assertEqual(self.log_b.grips()[-1], 0.0)


if __name__ == "__main__":
    unittest.main()
