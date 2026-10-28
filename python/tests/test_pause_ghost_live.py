"""Host extraction/legacy geometry only; no simulated XR/device acceptance."""
import importlib.util
from pathlib import Path
import sys
from types import SimpleNamespace
import unittest

from operator_xr.models import ControllerPair, ControllerState, HandPair, HandState, Joint, Pose

EXAMPLES = Path(__file__).resolve().parents[1] / "examples"
sys.path.insert(0, str(EXAMPLES))
try:
    spec = importlib.util.spec_from_file_location("pause_ghost_live_example", EXAMPLES / "pause_ghost_live.py")
    live = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(live)
finally:
    sys.path.pop(0)


class LivePauseGhostHostTests(unittest.TestCase):
    def test_exported_controller_pose_and_historical_profile_are_unmodified(self):
        pose = Pose(valid=True, position=(1, 2, 3), rotation=(0, 0, 0, 2))
        controller = ControllerState(pose=pose, interaction_profile="/interaction_profiles/bytedance/pico4_controller")
        frame = SimpleNamespace(controllers=ControllerPair(left=controller), hands=HandPair())
        values = live.capture_values(frame, "models", False, "#99ccff")
        self.assertEqual(values["pause.left.pose"], [1, 2, 3, 0, 0, 0, 2])
        self.assertEqual(values["pause.left.profile"], controller.interaction_profile)
        self.assertTrue(values["pause.left.visible"])
        self.assertFalse(values["pause.right.visible"])
        self.assertNotIn("pause.right.pose", values)
        live.build_blueprint("models", False, 7).validate_state_values(values)
        self.assertIsNone(live.controller_snapshot(ControllerState(pose=Pose(valid=True, rotation=(0, 0, 0, 0)))))
        self.assertIsNone(live.controller_snapshot(ControllerState()))

    def test_hand_requires_all_26_valid_joints_and_preserves_absolute_positions(self):
        joints = tuple(Joint(joint=i, tracked=True,
                            pose=Pose(valid=True, position=(float(i), 2, 3)))
                       for i in range(26))
        hand = HandState(active=True, joints=joints)
        frame = SimpleNamespace(controllers=ControllerPair(), hands=HandPair(right=hand))
        values = live.capture_values(frame, "models", True, "#00ff00")
        self.assertEqual(len(values["pause.right.joints"]), 182)
        self.assertEqual(values["pause.right.joints"][25*7:25*7+3], [25, 2, 3])
        self.assertFalse(values["pause.left.visible"])
        live.build_blueprint("models", True, 8).validate_state_values(values)
        self.assertIsNone(live.hand_snapshot(HandState(active=True, joints=joints[:-1])))

    def test_legacy_controller_direction_uses_quaternion_and_normalizes_only_for_geometry(self):
        self.assertEqual(live.line_points([1, 2, 3, 0, 0, 0, 2], False), [1, 2, 3, 1, 2, 2.88])
        # Half turn around Y turns local -Z into world +Z.
        self.assertEqual(live.line_points([1, 2, 3, 0, 1, 0, 0], False), [1, 2, 3, 1, 2, 3.12])

    def test_legacy_hands_use_openxr_finger_chains_and_schema_valid_paths(self):
        joints = tuple(Joint(joint=i, tracked=True,
                            pose=Pose(valid=True, position=(float(i), 2, 3)))
                       for i in range(26))
        frame = SimpleNamespace(controllers=ControllerPair(),
                                hands=HandPair(left=HandState(active=True, joints=joints)))
        values = live.capture_values(frame, "lines", True, "#ff0000")
        self.assertEqual(values["pause.left.line_points"][:18],
                         [1, 2, 3, 2, 2, 3, 3, 2, 3, 4, 2, 3, 5, 2, 3, 1, 2, 3])
        blueprint = live.build_blueprint("lines", True, 9)
        self.assertTrue(all(node.type == "path" for node in blueprint.components))
        blueprint.validate_state_values(values)
