import threading
import unittest
from types import MappingProxyType
from unittest.mock import patch

from operator_xr.fleet import CycleFocus, FleetMember, run_fleet
from operator_xr.models import Pose, frame_from_dict
from operator_xr.retargeting import PoseDeltaRetargeter
from operator_xr.robot import EndEffectorTarget, JointTarget, RobotState
from operator_xr.session import BridgeConfig

from test_models import sample_frame


class FakeRobot:
    def __init__(self, log=None, name="robot") -> None:
        self.name = name
        self.log = log if log is not None else []
        self.commands = []
        self.stops = []
        self.connected = False
        self.disconnects = 0

    def connect(self) -> None:
        self.connected = True
        self.log.append(("connect", self.name))

    def disconnect(self) -> None:
        self.connected = False
        self.disconnects += 1
        self.log.append(("disconnect", self.name))

    def read_state(self) -> RobotState:
        return RobotState(
            timestamp_ns=1,
            ee_poses=MappingProxyType(
                {"end_effector": Pose(valid=True, position=(0.3, 0.0, 0.2))}
            ),
        )

    def write(self, command) -> None:
        self.commands.append(command)

    def stop(self, reason="stop") -> None:
        self.stops.append(reason)


class SequenceSession:
    def __init__(self, frames) -> None:
        self._frames = list(frames)
        self.running = True
        self.closed = False

    @property
    def is_running(self) -> bool:
        return self.running

    def start(self):
        return self

    def close(self) -> None:
        self.closed = True
        self.running = False

    def wait_next(self, _frame_id, _timeout):
        if self._frames:
            value = self._frames.pop(0)
            if value is not None:
                return value
            return None
        self.running = False
        return None


def controller(position=(0.2, 1.1, -0.3), **values):
    return {
        "pose": {
            "valid": True,
            "sample_timestamp_ns": 1001,
            "position": list(position),
            "rotation": [0, 0, 0, 1],
        },
        "input": {"sample_timestamp_ns": 1001, "values": values},
        "interaction_profile": "controller",
    }


def frame(frame_id, left=None, right=None):
    data = sample_frame(frame_id)
    data["controllers"] = {"left": left, "right": right}
    return frame_from_dict(data)


class Deadman:
    """Returns a command while ``grip`` on ``hand`` is held, like the real retargeters."""

    def __init__(self, hand="right") -> None:
        self.hand = hand
        self.resets = 0

    def reset(self) -> None:
        self.resets += 1

    def retarget(self, xr_frame, _state):
        state = getattr(xr_frame.controllers, self.hand)
        if state is None or state.input.value("grip") < 0.5:
            return None
        return JointTarget((0.1,), timestamp_ns=xr_frame.timestamp_ns)


def run(members, frames, **kwargs):
    session = SequenceSession(frames)
    stats = run_fleet(members, session=session, **kwargs)
    return stats, session


class FleetValidationTests(unittest.TestCase):
    def test_rejects_empty_duplicate_and_unknown_focus(self):
        with self.assertRaises(ValueError):
            run_fleet([], session=SequenceSession([]))
        a = FleetMember("a", FakeRobot(), Deadman())
        with self.assertRaises(ValueError):
            run_fleet([a, FleetMember("a", FakeRobot(), Deadman())], session=SequenceSession([]))
        with self.assertRaises(ValueError):
            run_fleet([a], session=SequenceSession([]), initial_focus=["b"])
        with self.assertRaises(ValueError):
            run_fleet([object()], session=SequenceSession([]))
        with self.assertRaises(ValueError):
            FleetMember(" ", FakeRobot(), Deadman())

    def test_owned_session_requests_union_of_retargeter_streams(self):
        first, second = Deadman(), Deadman()
        first.required_streams = ("head", "controllers")
        second.required_streams = ("controllers", "body")
        owned = SequenceSession([])
        with patch("operator_xr.fleet.XrSession", return_value=owned) as factory:
            run_fleet([FleetMember("a", FakeRobot(), first), FleetMember("b", FakeRobot(), second)])
        self.assertEqual(factory.call_args.args[0].streams, ("head", "controllers", "body"))
        self.assertTrue(owned.closed)

    def test_provided_session_must_cover_every_retargeter(self):
        retargeter = Deadman()
        retargeter.required_streams = ("body",)
        session = SequenceSession([])
        session.config = BridgeConfig(streams=("head", "controllers"))
        with self.assertRaisesRegex(ValueError, "body"):
            run_fleet([FleetMember("a", FakeRobot(), retargeter)], session=session)


class FleetControlTests(unittest.TestCase):
    def test_hand_split_drives_two_robots_independently(self):
        left_robot, right_robot = FakeRobot(), FakeRobot()
        members = [
            FleetMember("left_arm", left_robot, Deadman("left")),
            FleetMember("right_arm", right_robot, Deadman("right")),
        ]
        frames = [
            frame(1),  # both released: clears the startup latch
            frame(2, left=controller(grip=1.0)),
            frame(3, left=controller(grip=1.0), right=controller(grip=1.0)),
            frame(4, right=controller(grip=1.0)),
        ]
        stats, session = run(members, frames)
        self.assertEqual(stats.commands, {"left_arm": 2, "right_arm": 2})
        self.assertEqual(len(left_robot.commands), 2)
        self.assertEqual(len(right_robot.commands), 2)
        self.assertIn("operator deadman released", left_robot.stops)
        self.assertNotIn("operator deadman released", right_robot.stops)
        # Teardown stops and disconnects every robot; the provided session stays open.
        for robot in (left_robot, right_robot):
            self.assertEqual(robot.stops[-1], "operator_xr fleet loop ended")
            self.assertEqual(robot.disconnects, 1)
        self.assertFalse(session.closed)

    def test_deadman_held_at_startup_does_not_move_any_robot(self):
        robot = FakeRobot()
        frames = [frame(1, right=controller(grip=1.0)), frame(2, right=controller(grip=1.0)),
                  frame(3), frame(4, right=controller(grip=1.0))]
        stats, _ = run([FleetMember("a", robot, Deadman())], frames)
        self.assertEqual(stats.commands["a"], 1)
        self.assertEqual(robot.commands[0].timestamp_ns, frames[3].timestamp_ns)

    def test_retargeter_that_never_returns_none_stays_latched(self):
        class AlwaysOn(Deadman):
            def retarget(self, xr_frame, _state):
                return JointTarget((0.1,), timestamp_ns=xr_frame.timestamp_ns)

        robot, retargeter = FakeRobot(), AlwaysOn()
        stats, _ = run([FleetMember("a", robot, retargeter)], [frame(i) for i in range(1, 5)])
        self.assertEqual(stats.commands["a"], 0)
        self.assertEqual(robot.commands, [])
        # Reset on every latched frame so no reference is captured while latched.
        self.assertEqual(retargeter.resets, 4)

    def test_unfocused_members_never_receive_commands(self):
        a, b = FakeRobot(), FakeRobot()
        frames = [frame(1), frame(2, right=controller(grip=1.0))]
        stats, _ = run(
            [FleetMember("a", a, Deadman()), FleetMember("b", b, Deadman())],
            frames,
            initial_focus=["a"],
        )
        self.assertEqual(stats.commands, {"a": 1, "b": 0})
        self.assertEqual(b.commands, [])

    def test_focus_switch_stops_old_robot_and_latches_new_one(self):
        a, b = FakeRobot(), FakeRobot()
        ra, rb = Deadman(), Deadman()
        focus_by_frame = {1: "a", 2: "a", 3: "b", 4: "b", 5: "b", 6: "b"}
        grip = controller(grip=1.0)
        frames = [
            frame(1),
            frame(2, right=grip),  # a moves
            frame(3, right=grip),  # focus -> b with grip held: nothing moves
            frame(4, right=grip),  # still held: b stays latched
            frame(5),  # release clears the latch
            frame(6, right=grip),  # b moves
        ]
        stats, _ = run(
            [FleetMember("a", a, ra), FleetMember("b", b, rb)],
            frames,
            focus=lambda xr_frame: focus_by_frame[xr_frame.frame_id],
        )
        self.assertEqual(stats.commands, {"a": 1, "b": 1})
        self.assertEqual(stats.focus_changes, 2)  # initial all -> {a}, then {a} -> {b}
        self.assertIn("fleet focus moved away", a.stops)
        self.assertEqual(b.commands[0].timestamp_ns, frames[5].timestamp_ns)
        self.assertGreaterEqual(rb.resets, 3)  # focus gain + two latched frames

    def test_focus_selector_none_keeps_current_focus(self):
        a, b = FakeRobot(), FakeRobot()
        frames = [frame(1), frame(2, right=controller(grip=1.0))]
        stats, _ = run(
            [FleetMember("a", a, Deadman()), FleetMember("b", b, Deadman())],
            frames,
            initial_focus=["b"],
            focus=lambda _frame: None,
        )
        self.assertEqual(stats.commands, {"a": 0, "b": 1})
        self.assertEqual(stats.focus_changes, 0)

    def test_focus_selector_unknown_name_fails_stop_all(self):
        a, b = FakeRobot(), FakeRobot()
        with self.assertRaisesRegex(ValueError, "ghost"):
            run(
                [FleetMember("a", a, Deadman()), FleetMember("b", b, Deadman())],
                [frame(1)],
                focus=lambda _frame: ["ghost"],
            )
        for robot in (a, b):
            self.assertEqual(robot.stops[-1], "operator_xr fleet loop ended")
            self.assertEqual(robot.disconnects, 1)

    def test_watchdog_stops_every_robot_and_relatches(self):
        a, b = FakeRobot(), FakeRobot()
        grip = controller(grip=1.0)
        frames = [frame(1), frame(2, right=grip), None, frame(3, right=grip), frame(4), frame(5, right=grip)]
        stats, _ = run(
            [FleetMember("a", a, Deadman()), FleetMember("b", b, Deadman())],
            frames,
            initial_focus=["a"],
            watchdog_timeout=0.0,
        )
        self.assertEqual(stats.watchdog_stops, 1)
        self.assertIn("XR frame watchdog timeout", a.stops)
        self.assertIn("XR frame watchdog timeout", b.stops)
        # Frame 3 still holds the grip after the timeout: no motion until released.
        self.assertEqual(stats.commands, {"a": 2, "b": 0})
        self.assertEqual(a.commands[-1].timestamp_ns, frames[5].timestamp_ns)

    def test_robot_failure_stops_and_disconnects_all(self):
        class Exploding(FakeRobot):
            def write(self, command):
                raise RuntimeError("bus fault")

        a, b = FakeRobot(), Exploding()
        cleanup_failure = FakeRobot()
        cleanup_failure.disconnect = lambda: (_ for _ in ()).throw(OSError("unplugged"))
        with self.assertRaisesRegex(RuntimeError, "bus fault") as raised:
            run(
                [FleetMember("a", a, Deadman()), FleetMember("b", b, Deadman()),
                 FleetMember("c", cleanup_failure, Deadman("left"))],
                [frame(1), frame(2, right=controller(grip=1.0))],
            )
        for robot in (a, b, cleanup_failure):
            self.assertEqual(robot.stops[-1], "operator_xr fleet loop ended")
        self.assertEqual(a.disconnects, 1)
        self.assertEqual(b.disconnects, 1)
        notes = getattr(raised.exception, "__notes__", None)
        if notes is not None:
            self.assertTrue(any("unplugged" in note for note in notes))

    def test_connect_failure_tears_down_already_connected_robots(self):
        class NoConnect(FakeRobot):
            def connect(self):
                raise ConnectionError("offline")

        a, b, c = FakeRobot(), NoConnect(), FakeRobot()
        with self.assertRaises(ConnectionError):
            run(
                [FleetMember("a", a, Deadman()), FleetMember("b", b, Deadman()),
                 FleetMember("c", c, Deadman())],
                [],
            )
        self.assertEqual(a.disconnects, 1)
        self.assertEqual(b.disconnects, 1)
        self.assertFalse(c.connected)
        self.assertEqual(c.disconnects, 0)

    def test_ik_applies_per_member(self):
        class RecordingIK:
            def __init__(self):
                self.calls = 0

            def solve(self, target, _state):
                self.calls += 1
                return JointTarget((0.5,), gripper=target.gripper)

        robot, ik = FakeRobot(), RecordingIK()
        grip = controller(grip=1.0, trigger=0.25)
        stats, _ = run(
            [FleetMember("a", robot, PoseDeltaRetargeter(hand="right"), ik)],
            [frame(1), frame(2, right=grip), frame(3, right=controller((0.3, 1.1, -0.3), grip=1.0))],
        )
        self.assertEqual(stats.commands["a"], 2)
        self.assertEqual(ik.calls, 2)
        self.assertTrue(all(isinstance(cmd, JointTarget) for cmd in robot.commands))

    def test_stop_event_set_mid_run_ends_loop(self):
        stop = threading.Event()

        def select(_frame):
            stop.set()
            return None

        stats, _ = run(
            [FleetMember("a", FakeRobot(), Deadman())],
            [frame(1), frame(2)],
            focus=select,
            stop_event=stop,
        )
        self.assertEqual(stats.frames, 1)

    def test_stop_event_parameter_is_honoured(self):
        stop = threading.Event()
        stop.set()
        stats, _ = run([FleetMember("a", FakeRobot(), Deadman())], [frame(1)], stop_event=stop)
        self.assertEqual(stats.frames, 0)


class CycleFocusTests(unittest.TestCase):
    def test_press_edge_cycles_and_held_button_does_not_repeat(self):
        cycle = CycleFocus(["a", "b", "c"], hand="left", button="by_button")
        pressed = controller(by_button=1.0)
        self.assertEqual(cycle(frame(1, left=pressed)), ("a",))  # held at start: no edge
        self.assertEqual(cycle(frame(2)), ("a",))
        self.assertEqual(cycle(frame(3, left=pressed)), ("b",))
        self.assertEqual(cycle(frame(4, left=pressed)), ("b",))
        self.assertEqual(cycle(frame(5)), ("b",))
        self.assertEqual(cycle(frame(6, left=pressed)), ("c",))
        self.assertEqual(cycle(frame(7)), ("c",))
        self.assertEqual(cycle(frame(8, left=pressed)), ("a",))
        self.assertEqual(cycle.current, "a")

    def test_validation(self):
        with self.assertRaises(ValueError):
            CycleFocus([])
        with self.assertRaises(ValueError):
            CycleFocus(["a", "a"])
        with self.assertRaises(ValueError):
            CycleFocus(["a"], hand="middle")

    def test_cycle_focus_drives_run_fleet(self):
        a, b = FakeRobot(), FakeRobot()
        cycle = CycleFocus(["a", "b"], hand="left")
        grip = controller(grip=1.0)
        button = controller(by_button=1.0)
        frames = [
            frame(1),
            frame(2, right=grip),  # a moves
            frame(3, left=button),  # focus -> b, grip released
            frame(4, right=grip),  # b moves
        ]
        stats, _ = run(
            [FleetMember("a", a, Deadman()), FleetMember("b", b, Deadman())],
            frames,
            focus=cycle,
        )
        self.assertEqual(stats.commands, {"a": 1, "b": 1})
        self.assertEqual(stats.focus_changes, 2)


if __name__ == "__main__":
    unittest.main()
