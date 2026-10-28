"""Host contract tests only; these do not establish XR/device registration."""
import importlib.util
import math
from pathlib import Path
import unittest

from operator_xr import Blueprint, BlueprintComponent
from operator_xr._blueprint_spec import PRIMITIVES
from operator_xr.blueprint import _validate_value

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("pause_ghost_example", ROOT / "python/examples/pause_ghost.py")
example = importlib.util.module_from_spec(spec)
spec.loader.exec_module(example)


class PauseGhostContractTests(unittest.TestCase):
    def setUp(self):
        self.components = (
            BlueprintComponent.controller_model("left.a", side="left", pose_binding="pose",
                profile_binding="profile", visible_binding="show", color_binding="color"),
            BlueprintComponent.controller_model("left.b", side="left", model="pico_4",
                pose_binding="pose", visible_binding="show"),
            BlueprintComponent.controller_model("right", side="right", pose_binding="right_pose"),
            BlueprintComponent.hand_model("hand.a", side="left", joints_binding="joints"),
            BlueprintComponent.hand_model("hand.b", side="left", joints_binding="joints"),
        )
        self.blueprint = Blueprint("pause", self.components)
        self.pose = [1, 2, 3, 0, 0, 0, 1]
        self.joints = self.pose * 26

    def test_independent_instances_and_static_values_have_no_refresh_requirement(self):
        self.blueprint.validate_state_values({"pose": self.pose, "joints": self.joints,
            "show": True, "color": "#99ccff66", "profile": "/interaction_profiles/bytedance/pico4_controller"})
        # Omitted snapshots are legal; visible=false is the initial no-snapshot state.
        self.blueprint.validate_state_values({"show": False})
        for kind, key, size in (("controller_model", "pose", 7), ("hand_model", "joints", 182)):
            primitive = PRIMITIVES[kind]
            self.assertFalse(primitive["singleton"])
            self.assertEqual(primitive["anchors"], ["world"])
            self.assertEqual(primitive["bindings"][key]["length"], size)
            self.assertNotIn("sample", primitive["bindings"])
            self.assertNotIn("stale_after_ms", primitive["properties"])
            self.assertEqual(primitive["properties"]["smoothing_ms"]["default"], 40)
        for _ in range(3):
            self.blueprint.validate_state_values({"pose": self.pose, "joints": self.joints})

    def test_bad_samples_are_rejected_at_each_joint_and_do_not_mutate_input(self):
        before = list(self.joints)
        for key, value in (("pose", self.pose[:-1]), ("pose", self.pose + [0]),
                           ("joints", self.joints[:-1]), ("joints", self.joints + [0]),
                           ("show", 1), ("profile", 42), ("color", "blue")):
            with self.subTest(key=key, size=len(value) if isinstance(value, list) else None):
                with self.assertRaises(ValueError):
                    self.blueprint.validate_state_values({key: value})
        for offset in range(26):
            bad = self.joints.copy()
            bad[offset * 7 + 6] = 0
            with self.subTest(joint=offset), self.assertRaisesRegex(ValueError, "quaternion"):
                self.blueprint.validate_state_values({"joints": bad})
        for invalid in (math.nan, math.inf, -math.inf, 1e308, True):
            bad = self.pose.copy()
            bad[0] = invalid
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                self.blueprint.validate_state_values({"pose": bad})
        self.assertEqual(self.joints, before)
        self.blueprint.validate_state_values({"joints": self.joints})

    def test_bounds_world_anchor_and_builder_choices(self):
        for side in ("left", "right"):
            for model in ("auto", "pico_4", "pico_4_ultra", "quest_2", "quest_3",
                          "quest_3s", "quest_pro", "generic"):
                BlueprintComponent.controller_model("id", side=side, model=model,
                    pose_binding="p", opacity=0, smoothing_ms=0)
        for side in ("unknown", ""):
            with self.assertRaises(ValueError):
                BlueprintComponent.hand_model("id", side=side, joints_binding="j")
        with self.assertRaises(ValueError):
            BlueprintComponent.controller_model("id", side="left", model="quest",
                pose_binding="p")
        for opacity in (-0.01, 1.01):
            with self.assertRaises(ValueError):
                BlueprintComponent.hand_model("id", side="left", joints_binding="j",
                    opacity=opacity)
        for value in (-1, 1001):
            with self.assertRaises(ValueError):
                BlueprintComponent.hand_model("id", side="left", joints_binding="j",
                    smoothing_ms=value)
        with self.assertRaises(ValueError):
            BlueprintComponent(id="x", type="hand_model", anchor="head",
                properties={"side": "left"}, bindings={"joints": "j"})
        for kind, key in (("controller_model", "pose"), ("hand_model", "joints")):
            with self.assertRaises(ValueError):
                BlueprintComponent(id="x", type=kind, properties={"side": "left"})

    def test_explicit_compatibility_and_real_peer_capability_selection(self):
        new = ["blueprint_v1", example.CAPABILITY, "blueprint_v1@sha256:new"]
        old = ["blueprint_v1", "blueprint_v1@sha256:old"]
        for requested, caps, expected in (
            ("auto", new, "models"), ("auto", old, "lines"), ("auto", None, "lines"),
            ("models", None, "models"), ("lines", new, "lines"),
            ("models", [], "off"), ("auto", [], "off"), ("off", new, "off")):
            with self.subTest(requested=requested, caps=caps):
                mode = example.select_mode(requested, caps)
                self.assertEqual(mode, expected)
                for hand_tracking in (True, False):
                    components = example.components("left", mode, hand_tracking=hand_tracking)
                    bp = Blueprint("mode", tuple(components))
                    if expected == "lines":
                        self.assertEqual([c.type for c in bp.components], ["path"])
                        bp.validate_state_values({"pause.left.line_points": [0, 0, 0, 0, 1, 0]})
                    if expected == "off":
                        self.assertEqual(bp.components, ())

    def test_only_complete_historical_hand_snapshots_are_publishable(self):
        joints = [{"joint": i, "tracked": True,
                   "pose": {"valid": True, "position": self.pose[:3], "rotation": self.pose[3:]}}
                  for i in range(26)]
        hand = {"active": True, "joints": joints}
        self.assertEqual(example.valid_hand_snapshot(hand), self.joints)
        for i in range(26):
            joints[i]["pose"]["valid"] = False
            self.assertIsNone(example.valid_hand_snapshot(hand))
            joints[i]["pose"]["valid"] = True
        joints[-1]["pose"]["rotation"] = [0, 0, 0, 0]
        self.assertIsNone(example.valid_hand_snapshot(hand))
        self.assertIsNone(example.valid_hand_snapshot({"active": True, "joints": joints[:-1]}))
