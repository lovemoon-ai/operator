import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import socket
import threading
import unittest
import urllib.error
import urllib.request

from operator_xr.relay import Relay, RelayConfig, RobotEndpoint
from operator_xr.relay.links import FocusedVideo
from operator_xr.relay.policy import (
    ALL,
    FOCUS_LABEL_ID,
    MergeEntry,
    merge_blueprints,
    namespaced_values,
    split_namespace,
    MAX_COMPONENTS,
    RELAY_BLUEPRINT_ID,
    AssetRoute,
    FocusController,
    controls_released,
    focus_label,
    neutral_frame,
    restrict_streams,
    rewrite_blueprint,
    union_streams,
    with_input_presence,
)
from operator_xr.relay.servers import AnnexBPipe, AssetProxy
from operator_xr.relay.links import RobotLink
from operator_xr.relay.wire import (
    BASELINE_CAPABILITIES,
    LINK_CAPABILITIES,
    robot_hello_capabilities,
    annex_b,
    encode_command,
    encode_timed_nal,
    is_keyframe,
    is_param_set,
    read_command,
    read_timed_nal,
)


def controller(**values):
    return {
        "pose": {"valid": True, "sample_timestamp_ns": 1, "position": [0, 1, 0], "rotation": [0, 0, 0, 1]},
        "input": {"sample_timestamp_ns": 1, "values": dict(values)},
        "interaction_profile": "controller",
    }


def frame(frame_id=1, left=None, right=None, **extra):
    data = {
        "schema_version": 1,
        "frame_id": frame_id,
        "timestamp_ns": 1000 + frame_id,
        "coordinate_space": "godot_world",
        "head": {"valid": True, "sample_timestamp_ns": 1, "position": [0, 1.6, 0], "rotation": [0, 0, 0, 1]},
        "controllers": {"left": left, "right": right},
        "hands": {"left": {"active": True, "sample_timestamp_ns": 1, "joints": []}, "right": None},
        "body": {"active": True, "sample_timestamp_ns": 1, "joint_set": "pico_bd_24", "joints": []},
        "motion_trackers": [{"serial": "t1"}],
    }
    data.update(extra)
    return data


def grip_of(sent_frame, hand="right"):
    state = sent_frame["controllers"][hand]
    return state["input"]["values"].get("grip", 0.0) if state else 0.0


class FrameShapingTests(unittest.TestCase):
    def test_neutral_frame_zeroes_inputs_and_withholds_body_and_hands(self):
        source = frame(right=controller(grip=1.0, trigger=0.7, primary_x=0.3))
        neutral = neutral_frame(source)
        self.assertEqual(neutral["controllers"]["right"]["input"]["values"],
                         {"grip": 0.0, "trigger": 0.0, "primary_x": 0.0})
        self.assertEqual(neutral["controllers"]["right"]["pose"], source["controllers"]["right"]["pose"])
        self.assertEqual(neutral["hands"], {"left": None, "right": None})
        self.assertIsNone(neutral["body"])
        self.assertEqual(neutral["motion_trackers"], [])
        self.assertEqual(neutral["head"], source["head"])
        # The source is never mutated.
        self.assertEqual(source["controllers"]["right"]["input"]["values"]["grip"], 1.0)

    def test_neutral_frame_is_an_explicit_release_of_every_known_input(self):
        # The SDK keeps an input held while its object (or key) is missing, so
        # a neutral frame must name every key the robot may have seen held.
        no_input = {"pose": {"valid": True}, "interaction_profile": "controller"}
        known = {"left": {"trigger"}, "right": {"grip", "trigger"}}
        neutral = neutral_frame(frame(left=None, right=no_input), known)
        right = neutral["controllers"]["right"]
        self.assertEqual(right["input"]["values"], {"grip": 0.0, "trigger": 0.0})
        self.assertEqual(right["pose"], {"valid": True})
        # An absent controller with known keys becomes an untracked, released one.
        left = neutral["controllers"]["left"]
        self.assertFalse(left["pose"]["valid"])
        self.assertEqual(left["input"]["values"], {"trigger": 0.0})
        # Without known keys an absent controller stays absent, a present one
        # still gets an explicit (empty) input object.
        bare = neutral_frame(frame(left=None, right=no_input))
        self.assertIsNone(bare["controllers"]["left"])
        self.assertEqual(bare["controllers"]["right"]["input"], {"sample_timestamp_ns": 0, "values": {}})
        self.assertEqual(neutral_frame({"controllers": None}, known)["controllers"]["left"]["input"]["values"],
                         {"trigger": 0.0})

    def test_with_input_presence_restores_unknown_input(self):
        decoded = frame(left=controller(), right=controller(grip=0.0))
        self.assertIs(with_input_presence(decoded, None), decoded)
        self.assertIn("input", decoded["controllers"]["left"])
        with_input_presence(decoded, [False, True])
        self.assertNotIn("input", decoded["controllers"]["left"])
        self.assertIn("input", decoded["controllers"]["right"])
        self.assertEqual(with_input_presence({"controllers": None}, [False, False]), {"controllers": None})
        self.assertEqual(with_input_presence(frame(), [False, False])["controllers"], {"left": None, "right": None})

    def test_controls_released_ignores_axes_and_the_focus_button(self):
        self.assertTrue(controls_released(frame(right=controller(primary_x=0.9, grip=0.1))))
        self.assertFalse(controls_released(frame(right=controller(grip=0.5))))
        self.assertFalse(controls_released(frame(left=controller(ax_button=1.0))))
        self.assertTrue(controls_released(frame(left=controller(by_button=1.0)), ignore=[("left", "by_button")]))
        self.assertTrue(controls_released({"controllers": None}))
        self.assertTrue(controls_released(frame(right={"input": {"values": {"grip": "x"}}})))

    def test_restrict_streams_only_forwards_what_the_robot_requested(self):
        restricted = restrict_streams(frame(right=controller(grip=1.0)), ("head", "controllers"))
        self.assertIsNotNone(restricted["head"])
        self.assertIsNotNone(restricted["controllers"]["right"])
        self.assertEqual(restricted["hands"], {"left": None, "right": None})
        self.assertIsNone(restricted["body"])
        self.assertEqual(restricted["motion_trackers"], [])
        only_body = restrict_streams(frame(right=controller()), ("body",))
        self.assertIsNone(only_body["head"])
        self.assertEqual(only_body["controllers"], {"left": None, "right": None})
        self.assertIsNotNone(only_body["body"])

    def test_union_streams(self):
        self.assertEqual(union_streams([("head", "controllers"), ("controllers", "body")], ("head",)),
                         ("head", "controllers", "body"))
        self.assertEqual(union_streams([], ("head",)), ("head",))


class FocusControllerTests(unittest.TestCase):
    def test_validation(self):
        with self.assertRaises(ValueError):
            FocusController([])
        with self.assertRaises(ValueError):
            FocusController(["a", "a"])
        with self.assertRaises(ValueError):
            FocusController(["a"], focus_hand="middle")
        with self.assertRaises(ValueError):
            FocusController(["a"], release_frames=0)
        with self.assertRaises(ValueError):
            FocusController(["a"]).set_focus("ghost")

    def test_starts_latched_until_every_button_is_released(self):
        focus = FocusController(["a", "b"])
        out = focus.on_frame(frame(right=controller(grip=1.0)))
        self.assertEqual([name for name, _ in out.sends], ["a"])
        self.assertEqual(grip_of(out.sends[0][1]), 0.0)
        self.assertTrue(focus.latched)
        out = focus.on_frame(frame(right=controller(grip=0.0)))
        self.assertFalse(focus.latched)
        out = focus.on_frame(frame(right=controller(grip=1.0)))
        self.assertEqual(grip_of(out.sends[0][1]), 1.0)
        self.assertIsNotNone(out.sends[0][1]["body"])

    def test_focus_button_edge_releases_old_robot_and_latches_new_one(self):
        focus = FocusController(["a", "b"], release_frames=2)
        focus.on_frame(frame())
        focus.on_frame(frame(right=controller(grip=1.0)))
        # Y pressed while the grip is still held.
        out = focus.on_frame(frame(left=controller(by_button=1.0), right=controller(grip=1.0)))
        self.assertTrue(out.focus_changed)
        self.assertEqual(focus.focused, ("b",))
        targets = [name for name, _ in out.sends]
        self.assertEqual(targets, ["a", "a", "b"])
        for _, sent in out.sends:
            self.assertEqual(grip_of(sent), 0.0)
        self.assertEqual(out.sends[-1][1]["controllers"]["left"]["input"]["values"]["by_button"], 0.0)
        # Holding Y does not cycle again; the grip still holds b latched.
        out = focus.on_frame(frame(left=controller(by_button=1.0), right=controller(grip=1.0)))
        self.assertFalse(out.focus_changed)
        self.assertEqual(grip_of(out.sends[0][1]), 0.0)
        # Release, then re-engage: b moves, a receives nothing.
        focus.on_frame(frame())
        out = focus.on_frame(frame(right=controller(grip=1.0)))
        self.assertEqual([(name, grip_of(sent)) for name, sent in out.sends], [("b", 1.0)])

    def test_button_held_at_startup_is_not_an_edge_and_is_never_forwarded(self):
        focus = FocusController(["a", "b"])
        out = focus.on_frame(frame(left=controller(by_button=1.0)))
        self.assertFalse(out.focus_changed)
        self.assertFalse(focus.latched)  # the focus button does not hold the latch
        self.assertEqual(out.sends[0][1]["controllers"]["left"]["input"]["values"]["by_button"], 0.0)

    def test_focus_cycles_back_to_the_first_robot(self):
        focus = FocusController(["a", "b", "c"])
        pressed, released = frame(left=controller(by_button=1.0)), frame()
        focus.on_frame(released)
        for expected in ("b", "c", "a"):
            focus.on_frame(pressed)
            focus.on_frame(released)
            self.assertEqual(focus.focused, (expected,))
        self.assertEqual(focus.focus_changes, 3)

    def test_single_robot_never_switches_and_focus_input_can_be_disabled(self):
        focus = FocusController(["a"])
        focus.on_frame(frame())
        out = focus.on_frame(frame(left=controller(by_button=1.0)))
        self.assertFalse(out.focus_changed)
        free = FocusController(["a", "b"], focus_input=None)
        free.on_frame(frame())
        out = free.on_frame(frame(left=controller(by_button=1.0)))
        self.assertFalse(out.focus_changed)
        self.assertEqual(out.sends[0][1]["controllers"]["left"]["input"]["values"]["by_button"], 1.0)

    def test_gap_and_relatch(self):
        focus = FocusController(["a", "b"])
        self.assertEqual(focus.on_gap().sends, [])  # nothing seen yet: nothing to release
        focus.on_frame(frame())
        focus.on_frame(frame(right=controller(grip=1.0)))
        out = focus.on_gap()
        self.assertEqual([(name, grip_of(sent)) for name, sent in out.sends], [("a", 0.0)] * 3)
        self.assertTrue(focus.latched)
        focus.on_frame(frame())
        focus.relatch("b")  # not focused: the focused robot is unaffected
        self.assertFalse(focus.latched)
        focus.relatch("a")
        self.assertTrue(focus.latched)
        self.assertFalse(focus.set_focus("a").focus_changed)


class FocusReleaseTests(unittest.TestCase):
    def test_release_zeroes_keys_seen_earlier_even_when_input_went_unknown(self):
        focus = FocusController(["a", "b"])
        focus.on_frame(frame(right=controller()))
        out = focus.on_frame(frame(right=controller(grip=1.0, trigger=0.2)))
        self.assertEqual(grip_of(out.sends[0][1]), 1.0)
        # The right controller then stops sending input entirely.
        unknown = {k: v for k, v in controller().items() if k != "input"}
        focus.on_frame(frame(right=unknown))
        out = focus.set_focus("b")
        released = [f for name, f in out.sends if name == "a"]
        self.assertTrue(released)
        self.assertEqual(released[0]["controllers"]["right"]["input"]["values"], {"grip": 0.0, "trigger": 0.0})
        # A gap release names them too, even with the controller gone.
        focus.on_frame(frame(right=None))
        gap = focus.on_gap()
        self.assertEqual(gap.sends[0][1]["controllers"]["right"]["input"]["values"], {"grip": 0.0, "trigger": 0.0})
        self.assertFalse(gap.sends[0][1]["controllers"]["right"]["pose"]["valid"])


class CapabilityTests(unittest.TestCase):
    def test_baseline_before_any_headset(self):
        self.assertEqual(robot_hello_capabilities(None), BASELINE_CAPABILITIES)
        self.assertIn("blueprint_v1", BASELINE_CAPABILITIES)
        self.assertNotIn("blueprint_controller_haptic_v1", BASELINE_CAPABILITIES)
        self.assertNotIn("capture_streams_v1", BASELINE_CAPABILITIES)

    def test_headset_capabilities_are_forwarded_minus_what_the_relay_cannot_carry(self):
        headset = ["xr_state_v1", "dedicated_telemetry_v1", "blueprint_v1", "blueprint_v1@sha256:abc",
                   "blueprint_v1@sha256:old", "blueprint_pause_ghost_v1", "blueprint_controller_haptic_v1",
                   "capture_streams_v1", "hand_tracking", "body_tracking", "motion_trackers", "controller",
                   "blueprint_v1", "something_new_v3"]
        self.assertEqual(robot_hello_capabilities(headset), LINK_CAPABILITIES + (
            "blueprint_v1", "blueprint_v1@sha256:abc", "blueprint_v1@sha256:old", "blueprint_pause_ghost_v1",
            "blueprint_controller_haptic_v1", "hand_tracking", "body_tracking", "motion_trackers", "controller"))

    def test_headset_without_blueprint_is_not_upgraded_by_the_relay(self):
        self.assertEqual(robot_hello_capabilities(["xr_state_v1"]), LINK_CAPABILITIES)
        self.assertEqual(robot_hello_capabilities([]), LINK_CAPABILITIES)

    def test_link_redials_only_when_its_hello_changes(self):
        link = RobotLink(RobotEndpoint("a", "127.0.0.1", 9))
        self.assertEqual(link.capabilities, BASELINE_CAPABILITIES)
        self.assertFalse(link.set_capabilities(BASELINE_CAPABILITIES))
        # Not connected: the next dial simply uses the new Hello.
        self.assertFalse(link.set_capabilities(LINK_CAPABILITIES))
        self.assertEqual(link.capabilities, LINK_CAPABILITIES)
        left, right = socket.socketpair()
        self.addCleanup(left.close)
        self.addCleanup(right.close)
        link._sock = left
        # Connected with exactly the wanted Hello already: nothing to do.
        link.hello_capabilities = BASELINE_CAPABILITIES
        link._capabilities = LINK_CAPABILITIES
        self.assertFalse(link.set_capabilities(BASELINE_CAPABILITIES))
        self.assertFalse(link._redial.is_set())
        link.hello_capabilities = LINK_CAPABILITIES
        link._capabilities = LINK_CAPABILITIES
        self.assertTrue(link.set_capabilities(BASELINE_CAPABILITIES))
        self.assertTrue(link._redial.is_set())
        self.assertEqual(right.recv(1), b"")  # the old connection was shut down


class SyncFocusTests(unittest.TestCase):
    def test_cycle_includes_all_robots_only_in_sync_mode(self):
        plain = FocusController(["a", "b"])
        self.assertEqual(plain.targets, [("a",), ("b",)])
        with self.assertRaisesRegex(ValueError, "sync"):
            plain.set_focus(ALL)
        with self.assertRaisesRegex(ValueError, "sync"):
            FocusController(["a", "b"], initial=ALL)
        with self.assertRaises(ValueError):
            FocusController(["a", ALL])
        synced = FocusController(["a", "b"], sync=True, initial=ALL)
        self.assertEqual(synced.focused, ("a", "b"))
        self.assertEqual((synced.focus_name, synced.primary, synced.position), ("all robots", "a", (2, 3)))
        with self.assertRaises(ValueError):
            synced.set_focus(["a", "ghost"])
        self.assertFalse(synced.set_focus(["b", "a"]).focus_changed)  # same set, any order
        self.assertEqual(FocusController(["a"], sync=True).targets, [("a",)])

    def test_all_robots_follow_the_same_stream_with_their_own_latch(self):
        focus = FocusController(["a", "b"], sync=True, initial=ALL)
        out = focus.on_frame(frame(right=controller(grip=1.0)))
        self.assertEqual([(name, grip_of(sent)) for name, sent in out.sends], [("a", 0.0), ("b", 0.0)])
        focus.on_frame(frame())
        out = focus.on_frame(frame(right=controller(grip=1.0)))
        self.assertEqual([(name, grip_of(sent)) for name, sent in out.sends], [("a", 1.0), ("b", 1.0)])
        self.assertIs(out.sends[0][1], out.sends[1][1])  # one shared frame, not N copies

    def test_joining_robot_is_latched_while_the_staying_robot_keeps_moving(self):
        focus = FocusController(["a", "b"], sync=True)
        focus.on_frame(frame())
        focus.on_frame(frame(right=controller(grip=1.0)))  # a moving
        focus.on_frame(frame(left=controller(by_button=1.0), right=controller(grip=1.0)))  # -> b
        focus.on_frame(frame(right=controller(grip=0.0)))
        focus.on_frame(frame(right=controller(grip=1.0)))  # b moving
        out = focus.on_frame(frame(left=controller(by_button=1.0), right=controller(grip=1.0)))  # -> all
        self.assertTrue(out.focus_changed)
        self.assertEqual(focus.focused, ("a", "b"))
        self.assertEqual([(name, grip_of(sent)) for name, sent in out.sends], [("a", 0.0), ("b", 1.0)])
        self.assertTrue(focus.is_latched("a"))
        self.assertFalse(focus.is_latched("b"))
        # Back to a alone: b is released, a (still latched) waits for a release.
        out = focus.on_frame(frame(left=controller(by_button=0.0), right=controller(grip=1.0)))
        out = focus.on_frame(frame(left=controller(by_button=1.0), right=controller(grip=1.0)))
        self.assertEqual(focus.focused, ("a",))
        self.assertEqual([name for name, _ in out.sends], ["b", "b", "b", "a"])
        self.assertTrue(all(grip_of(sent) == 0.0 for _, sent in out.sends))

    def test_gap_releases_every_focused_robot(self):
        focus = FocusController(["a", "b"], sync=True, initial=ALL, release_frames=1)
        focus.on_frame(frame())
        focus.on_frame(frame(right=controller(grip=1.0)))
        out = focus.on_gap()
        self.assertEqual([(name, grip_of(sent)) for name, sent in out.sends], [("a", 0.0), ("b", 0.0)])
        self.assertTrue(focus.is_latched("a") and focus.is_latched("b"))
        focus.relatch()
        self.assertTrue(focus.latched)


class MergeBlueprintTests(unittest.TestCase):
    def scene(self, blueprint_id="so101"):
        return {
            "schema": "operator.blueprint.v1", "blueprint_id": blueprint_id, "revision": 1,
            "components": [
                {"id": "ground", "type": "ground_grid", "properties": {"placement_target": "arm"},
                 "transform": {"position": [0.0, 0.0, -0.45]}},
                {"id": "lighting", "type": "model_lighting", "properties": {}},
                {"id": "arm", "type": "robot_model", "anchor": "world",
                 "transform": {"position": [0.0, 0.75, -0.45], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
                 "properties": {"asset_sha256": "ab" * 32, "asset_size": 10, "asset_port": 8001},
                 "bindings": {"joint_positions": "arm.joints", "base_pose": "arm.base", "sample": "arm.sample"}},
                {"id": "status", "type": "label", "anchor": "left_controller", "bindings": {"text": "ui.status"}},
                {"id": "home", "type": "menu_item", "properties": {"item_key": "home", "title": "Home"},
                 "bindings": {"value": "ui.home"}},
                {"id": "video", "type": "video_panel", "properties": {}},
            ],
        }

    def merged(self, **overrides):
        options = dict(primary="beta", asset_port=9000, label=focus_label("all robots", 2, 3, ""),
                       spacing=1.0, video_robot="beta", relay_revision=5)
        options.update(overrides)
        return merge_blueprints(
            [MergeEntry("alpha", "10.0.0.1", self.scene()), MergeEntry("beta", "10.0.0.2", self.scene()),
             MergeEntry("gamma", "10.0.0.3", None)],
            **options,
        )

    def test_same_program_twice_is_namespaced_and_spread_out(self):
        result = self.merged()
        payload = result.payload
        self.assertEqual((payload["blueprint_id"], payload["revision"]), (RELAY_BLUEPRINT_ID, 5))
        by_id = {c["id"]: c for c in payload["components"]}
        self.assertEqual(by_id["alpha:arm"]["transform"]["position"], [-1.0, 0.75, -0.45])
        self.assertEqual(by_id["beta:arm"]["transform"]["position"], [0.0, 0.75, -0.45])
        self.assertEqual(by_id["alpha:ground"]["transform"]["position"], [-1.0, 0.0, -0.45])
        self.assertEqual(by_id["alpha:ground"]["properties"]["placement_target"], "alpha:arm")
        self.assertEqual(by_id["alpha:home"]["properties"]["item_key"], "alpha:home")
        self.assertEqual(by_id["alpha:home"]["properties"]["title"], "alpha: Home")
        self.assertEqual(by_id["alpha:arm"]["bindings"]["joint_positions"], "alpha:arm.joints")
        self.assertEqual(by_id["alpha:arm"]["properties"]["asset_port"], 9000)
        self.assertEqual(sorted(route.host for route in result.assets), ["10.0.0.1", "10.0.0.2"])
        # Hand-anchored UI and singletons come from the primary robot only.
        self.assertIn("beta:status", by_id)
        self.assertNotIn("alpha:status", by_id)
        self.assertIn("beta:lighting", by_id)
        self.assertNotIn("alpha:lighting", by_id)
        self.assertIn("beta:video", by_id)
        self.assertNotIn("alpha:video", by_id)
        self.assertEqual(payload["components"][-1]["id"], FOCUS_LABEL_ID)
        self.assertIn("alpha:arm.joints", result.bound_keys)
        self.assertNotIn("alpha:ui.status", result.bound_keys)
        self.assertIn("beta:ui.status", result.bound_keys)

    def test_operator_space_primitives_and_new_menu_rows(self):
        def program(name):
            scene = self.scene(f"{name}-ui")
            scene["components"] += [
                {"id": "buzz", "type": "controller_haptic", "properties": {"side": "right"},
                 "bindings": {"pulse": "fb.pulse"}},
                {"id": "ghost", "type": "controller_model", "properties": {"side": "left"},
                 "transform": {"position": [0.1, 1.0, -0.3]}, "bindings": {"pose": "g.pose", "profile": "g.p"}},
                {"id": "hand", "type": "hand_model", "properties": {"side": "right"},
                 "bindings": {"joints": "g.joints"}},
                {"id": "mode", "type": "menu_select", "properties": {"title": "Mode", "action": "mode",
                                                                     "item_key": "mode"},
                 "bindings": {"options": "ui.modes", "value": "ui.mode"}},
                {"id": "recenter", "type": "input_binding", "properties": {"action": "recenter"},
                 "bindings": {"available": "r.a", "required": "r.r", "acknowledged_request": "r.k",
                              "success": "r.s"}},
            ]
            return scene

        result = merge_blueprints(
            [MergeEntry("alpha", "10.0.0.1", program("alpha")), MergeEntry("beta", "10.0.0.2", program("beta"))],
            primary="beta", asset_port=9000, label=None, spacing=1.0, video_robot=None, relay_revision=1,
        )
        by_id = {c["id"]: c for c in result.payload["components"]}
        # Haptics and pause ghosts are the operator's own: primary only, never spread.
        for kind_id in ("buzz", "ghost", "hand"):
            self.assertIn(f"beta:{kind_id}", by_id)
            self.assertNotIn(f"alpha:{kind_id}", by_id)
        self.assertEqual(by_id["beta:ghost"]["transform"]["position"], [0.1, 1.0, -0.3])
        self.assertNotIn("transform", by_id["beta:buzz"])
        self.assertIn("beta:fb.pulse", result.bound_keys)
        self.assertNotIn("alpha:fb.pulse", result.bound_keys)
        # Every robot's menu_select shares the system menu, titled and namespaced.
        self.assertEqual(by_id["alpha:mode"]["properties"]["title"], "alpha: Mode")
        self.assertEqual(by_id["alpha:mode"]["properties"]["item_key"], "alpha:mode")
        self.assertEqual(by_id["alpha:mode"]["bindings"]["options"], "alpha:ui.modes")
        # The primary's recenter binding stays aimed at its own robot model.
        self.assertEqual(by_id["beta:recenter"]["properties"]["target_component"], "beta:arm")
        explicit = program("beta")
        explicit["components"][-1]["properties"]["target_component"] = "arm"
        result = merge_blueprints([MergeEntry("beta", "10.0.0.2", explicit)], primary="beta", asset_port=1,
                                  label=None, spacing=1.0, video_robot=None, relay_revision=1)
        by_id = {c["id"]: c for c in result.payload["components"]}
        self.assertEqual(by_id["beta:recenter"]["properties"]["target_component"], "beta:arm")

    def test_video_panel_needs_relayable_video_and_limits_hold(self):
        by_id = {c["id"] for c in self.merged(video_robot=None).payload["components"]}
        self.assertFalse(any(name.endswith(":video") for name in by_id))
        crowded = {"schema": "operator.blueprint.v1", "blueprint_id": "x", "revision": 1,
                   "components": [{"id": f"l{i}", "type": "label"} for i in range(200)]
                   + [{"id": "odd", "type": "not_a_primitive"}, "junk"]}
        result = merge_blueprints([MergeEntry("a", "h", crowded), MergeEntry("b", "h", crowded)],
                                  primary="a", asset_port=1, label=focus_label("a", 0, 2, ""),
                                  spacing=1.0, video_robot=None, relay_revision=1)
        self.assertEqual(len(result.payload["components"]), MAX_COMPONENTS)
        self.assertEqual(result.payload["components"][-1]["id"], FOCUS_LABEL_ID)

    def test_namespaced_values_and_split(self):
        bound = frozenset({"alpha:arm.joints"})
        self.assertEqual(namespaced_values("alpha", {"arm.joints": [1.0], "ui.status": "x"}, bound),
                         {"alpha:arm.joints": [1.0]})
        self.assertEqual(split_namespace("alpha:home"), ("alpha", "home"))
        self.assertEqual(split_namespace("alpha:a:b"), ("alpha", "a:b"))
        for bad in ("home", ":home", "alpha:"):
            self.assertIsNone(split_namespace(bad))


class BlueprintRewriteTests(unittest.TestCase):
    def blueprint(self, *components):
        return {"schema": "operator.blueprint.v1", "blueprint_id": "arm", "revision": 4,
                "components": list(components)}

    def test_assets_are_proxied_and_label_injected(self):
        model = {"id": "robot", "type": "robot_model",
                 "properties": {"asset_sha256": "ab" * 32, "asset_size": 100, "asset_port": 8123}}
        label = focus_label("arm", 0, 2, "Y: next robot")
        result = rewrite_blueprint(self.blueprint(model), robot_host="10.0.0.5", asset_port=9000,
                                   label=label, allow_video_panel=True, relay_revision=1)
        components = result.payload["components"]
        self.assertEqual(components[0]["properties"]["asset_port"], 9000)
        self.assertEqual(result.assets, [AssetRoute("ab" * 32, 100, "10.0.0.5", 8123)])
        self.assertEqual(components[-1]["id"], FOCUS_LABEL_ID)
        self.assertIn("arm (1/2)", components[-1]["properties"]["text"])
        self.assertEqual((result.payload["blueprint_id"], result.payload["revision"]), ("arm", 4))
        self.assertEqual(model["properties"]["asset_port"], 8123)  # input untouched

    def test_video_panel_dropped_without_relayable_video(self):
        panel = {"id": "video", "type": "video_panel", "properties": {}}
        result = rewrite_blueprint(self.blueprint(panel), robot_host="h", asset_port=1, label=None,
                                   allow_video_panel=False, relay_revision=1)
        self.assertEqual(result.payload["components"], [])
        kept = rewrite_blueprint(self.blueprint(panel), robot_host="h", asset_port=1, label=None,
                                 allow_video_panel=True, relay_revision=1)
        self.assertEqual(len(kept.payload["components"]), 1)

    def test_incomplete_model_and_full_blueprint(self):
        broken = {"id": "robot", "type": "robot_model", "properties": {"asset_sha256": "ab" * 32}}
        result = rewrite_blueprint(self.blueprint(broken, "junk"), robot_host="h", asset_port=1,
                                   label=None, allow_video_panel=True, relay_revision=1)
        self.assertEqual(result.assets, [])
        self.assertEqual(len(result.payload["components"]), 1)
        full = [{"id": f"l{i}", "type": "label", "properties": {}} for i in range(MAX_COMPONENTS)]
        result = rewrite_blueprint(self.blueprint(*full), robot_host="h", asset_port=1,
                                   label=focus_label("arm", 0, 1, ""), allow_video_panel=True, relay_revision=1)
        self.assertEqual(len(result.payload["components"]), MAX_COMPONENTS)

    def test_robot_without_blueprint_gets_relay_label(self):
        result = rewrite_blueprint(None, robot_host="h", asset_port=1,
                                   label=focus_label("arm", 1, 3, "Y: next robot"),
                                   allow_video_panel=False, relay_revision=7)
        self.assertEqual(result.payload["blueprint_id"], RELAY_BLUEPRINT_ID)
        self.assertEqual(result.payload["revision"], 7)
        self.assertEqual(result.payload["components"][0]["properties"]["text"],
                         "Controlling: arm (2/3)  ·  Y: next robot")
        self.assertEqual(focus_label("arm", 0, 1, "Y: next robot")["properties"]["text"],
                         "Controlling: arm (1/1)")


class WireTests(unittest.TestCase):
    def test_command_and_timed_video_round_trip(self):
        left, right = socket.socketpair()
        with left, right:
            left.sendall(encode_command("Hello", b'{"x":1}') + encode_timed_nal(9, b"\x00\x00\x00\x01\x65AB"))
            self.assertEqual(read_command(right), ("Hello", b'{"x":1}'))
            timed = read_timed_nal(right)
            self.assertEqual((timed.frame_id, timed.nal), (9, b"\x00\x00\x00\x01\x65AB"))
            left.close()
            with self.assertRaises(ConnectionError):
                read_command(right)

    def test_nal_classification(self):
        self.assertTrue(is_param_set(b"\x00\x00\x00\x01\x67", "h264"))
        self.assertTrue(is_param_set(b"\x00\x00\x01\x68", "h264"))
        self.assertTrue(is_keyframe(b"\x00\x00\x00\x01\x65", "h264"))
        self.assertFalse(is_keyframe(b"\x00\x00\x00\x01\x41", "h264"))
        self.assertTrue(is_param_set(bytes([0, 0, 0, 1, 33 << 1, 1]), "hevc"))
        self.assertTrue(is_keyframe(bytes([0, 0, 0, 1, 19 << 1, 1]), "hevc"))
        self.assertFalse(is_keyframe(bytes([0, 0, 0, 1, 1 << 1, 1]), "hevc"))
        self.assertFalse(is_keyframe(b"\x00\x00\x00\x01", "h264"))
        self.assertEqual(annex_b(b"\x65"), b"\x00\x00\x00\x01\x65")
        self.assertEqual(annex_b(b"\x00\x00\x01\x65"), b"\x00\x00\x01\x65")

    def test_endpoint_parse(self):
        self.assertEqual(RobotEndpoint.parse("a=10.0.0.2:7000#wrist"),
                         RobotEndpoint("a", "10.0.0.2", 7000, "wrist"))
        self.assertEqual(RobotEndpoint.parse("b=robot-b.local"), RobotEndpoint("b", "robot-b.local"))
        for bad in ("nohost", "=h", "a=", "a=h:0"):
            with self.assertRaises(ValueError):
                RobotEndpoint.parse(bad)


class RelayStartupTests(unittest.TestCase):
    def test_config_validation(self):
        with self.assertRaises(ValueError):
            RelayConfig(robots=())
        with self.assertRaises(ValueError):
            RelayConfig(robots=(RobotEndpoint("a", "h"), RobotEndpoint("a", "g")))
        with self.assertRaises(ValueError):
            RelayConfig(robots=("a=h",))
        with self.assertRaises(ValueError):
            RelayConfig(robots=(RobotEndpoint("a", "h"),), gap_timeout=0)
        with self.assertRaises(ValueError):
            RelayConfig(robots=(RobotEndpoint("a", "h"),), view="grid")
        with self.assertRaises(ValueError):
            RelayConfig(robots=(RobotEndpoint("a", "h"),), initial_focus="*")

    def test_start_fails_cleanly_when_a_robot_does_not_answer(self):
        with socket.socket() as closed:
            closed.bind(("127.0.0.1", 0))
            port = closed.getsockname()[1]
        started = []
        relay = Relay(
            RelayConfig(robots=(RobotEndpoint("ghost", "127.0.0.1", port),), connect_timeout=0.3),
            _session_factory=lambda config: started.append(config),
        )
        with self.assertRaisesRegex(TimeoutError, "ghost"):
            relay.start()
        self.assertEqual(started, [])  # the headset-facing side never came up
        self.assertFalse(relay.status()["robots"]["ghost"]["connected"])


class FocusedVideoTests(unittest.TestCase):
    SPS, PPS = b"\x00\x00\x00\x01\x67", b"\x00\x00\x00\x01\x68"

    def nal(self, kind, tag):
        return b"\x00\x00\x00\x01" + bytes([kind]) + tag

    def test_switch_primes_new_robot_and_drops_until_keyframe(self):
        written = []
        video = FocusedVideo("h264", written.append)
        video.set_focus("a")
        for name in ("a", "b"):
            video.push(name, self.SPS + name.encode())
            video.push(name, self.PPS + name.encode())
        video.push("a", self.nal(0x41, b"a-p0"))  # P before first IDR: dropped
        video.push("a", self.nal(0x65, b"a-i1"))
        video.push("b", self.nal(0x65, b"b-i1"))  # unfocused: never written
        video.push("a", self.nal(0x41, b"a-p1"))
        self.assertEqual(written, [self.SPS + b"a", self.PPS + b"a", self.nal(0x65, b"a-i1"), self.nal(0x41, b"a-p1")])
        written.clear()
        video.set_focus("b")
        video.push("b", self.nal(0x41, b"b-p1"))
        video.push("a", self.nal(0x41, b"a-p2"))
        video.push("b", self.nal(0x65, b"b-i2"))
        video.push("b", self.SPS + b"b2")  # new parameter set while primed passes through
        self.assertEqual(written, [self.SPS + b"b", self.PPS + b"b", self.nal(0x65, b"b-i2"), self.SPS + b"b2"])
        self.assertEqual(video.dropped, 2)


class ServerTests(unittest.TestCase):
    def test_annex_b_pipe_fans_bytes_to_its_reader(self):
        pipe = AnnexBPipe().start()
        try:
            reader = socket.create_connection(pipe.address, timeout=2.0)
            with reader:
                deadline = threading.Event()
                for _ in range(200):
                    if pipe.clients:
                        break
                    deadline.wait(0.01)
                pipe.write(b"abc")
                self.assertEqual(reader.recv(3), b"abc")
                reader.close()
                for _ in range(5):
                    pipe.write(b"x" * 65536)
        finally:
            pipe.close()

    def test_asset_proxy_verifies_before_serving(self):
        body = b"glTF" + b"\x01" * 60
        good = hashlib.sha256(body).hexdigest()
        wrong = hashlib.sha256(b"other").hexdigest()

        class Origin(BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *_args):
                return

        origin = ThreadingHTTPServer(("127.0.0.1", 0), Origin)
        threading.Thread(target=origin.serve_forever, daemon=True).start()
        proxy = AssetProxy(host="127.0.0.1").start()
        try:
            port = origin.server_address[1]
            proxy.register(AssetRoute(good, len(body), "127.0.0.1", port))
            proxy.register(AssetRoute(wrong, len(body), "127.0.0.1", port))
            url = f"http://127.0.0.1:{proxy.port}/blueprint-assets/%s.glb"
            with urllib.request.urlopen(url % good, timeout=5) as response:
                self.assertEqual(response.read(), body)
            with urllib.request.urlopen(url % good, timeout=5) as response:  # cached
                self.assertEqual(response.read(), body)
            for sha, status in ((wrong, 502), ("cd" * 32, 404)):
                with self.assertRaises(urllib.error.HTTPError) as raised:
                    urllib.request.urlopen(url % sha, timeout=5)
                self.assertEqual(raised.exception.code, status)
            with self.assertRaises(urllib.error.HTTPError) as raised:
                urllib.request.urlopen(f"http://127.0.0.1:{proxy.port}/etc/passwd", timeout=5)
            self.assertEqual(raised.exception.code, 404)
            origin.shutdown()
            origin.server_close()
            unreachable = hashlib.sha256(b"gone").hexdigest()
            proxy.register(AssetRoute(unreachable, 10, "127.0.0.1", port))
            with self.assertRaises(urllib.error.HTTPError) as raised:
                urllib.request.urlopen(url % unreachable, timeout=5)
            self.assertEqual(raised.exception.code, 502)
        finally:
            proxy.close()


if __name__ == "__main__":
    unittest.main()
