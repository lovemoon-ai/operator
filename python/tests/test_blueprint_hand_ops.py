"""Host-side contract coverage for the bare-hand operation primitives.

No XR rendering or touch behaviour is implied; that needs a real headset.
"""
from __future__ import annotations

import json

import pytest

from operator_xr import (
    BLUEPRINT_CONTROLLER_HAPTIC_CAPABILITY,
    BLUEPRINT_HAND_OPS_CAPABILITY,
    Blueprint,
    BlueprintClient,
    BlueprintComponent,
    BlueprintEvent,
)
from operator_xr._blueprint_spec import PRIMITIVES, SPEC_SHA256
from operator_xr.blueprint import primitive_peer_capability

ACK = dict(ack_sequence_binding="ui.ack.sequence", ack_result_binding="ui.ack.result",
           ack_text_binding="ui.ack.text")


class FakeNative:
    def __init__(self) -> None:
        self.blueprints: list[dict] = []
        self.states: list[dict] = []
        self.events: list[str] = []

    def set_blueprint_json(self, payload: str) -> None:
        self.blueprints.append(json.loads(payload))

    def blueprint_spec_sha256(self) -> str:
        return SPEC_SHA256

    def clear_blueprint(self) -> None:
        pass

    def publish_blueprint_state_json(self, payload: str) -> None:
        self.states.append(json.loads(payload))

    def poll_blueprint_event_json(self, _timeout):
        return self.events.pop(0) if self.events else None


def stop(**kwargs):
    return BlueprintComponent.menu_action(
        "stop", action="robot.stop", text="STOP", style="danger",
        intent_binding="stop.intent", **{**ACK, **kwargs})


def countdown(**kwargs):
    return BlueprintComponent.countdown(
        active_binding="cd.active", remaining_ms_binding="cd.remaining_ms",
        sample_binding="cd.sample", total_ms_binding="cd.total_ms",
        text_binding="cd.text", cancel_hint_binding="cd.hint",
        outcome_binding="cd.outcome", outcome_text_binding="cd.outcome_text", **kwargs)


def joystick(side="left", **kwargs):
    return BlueprintComponent.hand_joystick(
        f"walk.{side}", side=side, active_binding=f"js.{side}.active",
        origin_binding=f"js.{side}.origin", frame_binding=f"js.{side}.frame",
        axes_binding=f"js.{side}.axes", sample_binding=f"js.{side}.sample",
        displacement_binding=f"js.{side}.displacement", text_binding=f"js.{side}.text",
        **kwargs)


def test_capability_constants_come_from_the_spec():
    assert BLUEPRINT_HAND_OPS_CAPABILITY == "blueprint_hand_ops_v1"
    assert BLUEPRINT_CONTROLLER_HAPTIC_CAPABILITY == "blueprint_controller_haptic_v1"
    for kind in ("countdown", "menu_action", "hand_joystick"):
        assert primitive_peer_capability(kind) == BLUEPRINT_HAND_OPS_CAPABILITY
    assert primitive_peer_capability("controller_haptic") == BLUEPRINT_CONTROLLER_HAPTIC_CAPABILITY
    assert primitive_peer_capability("menu_item") is None


def test_menu_action_defaults_and_wire_shape():
    c = stop()
    assert c.anchor == "world" and c.user_overridable is False
    assert dict(c.properties) == dict(action="robot.stop", text="STOP", detail="",
        unavailable_text="", style="danger", order=0, item_key="")
    assert dict(c.bindings) == {"intent": "stop.intent", "ack_sequence": "ui.ack.sequence",
                                "ack_result": "ui.ack.result", "ack_text": "ui.ack.text"}
    assert PRIMITIVES["menu_action"]["events"]["action"]["value_type"] == "string"
    with pytest.raises(ValueError):
        BlueprintComponent("x", "menu_action", properties={"action": "a"}, user_overridable=True)


@pytest.mark.parametrize("kwargs", [
    dict(style="loud"), dict(order=101), dict(order=-101), dict(order=1.5), dict(text=3),
])
def test_menu_action_rejects_bad_properties(kwargs):
    with pytest.raises(ValueError):
        BlueprintComponent.menu_action("a", action="a", **kwargs)
    with pytest.raises(ValueError):
        BlueprintComponent("a", "menu_action", properties={"action": "a", **kwargs})


def test_menu_action_requires_action():
    with pytest.raises(ValueError):
        BlueprintComponent("a", "menu_action", properties={"text": "Go"})


@pytest.mark.parametrize("key,bad", [
    ("ui.ack.result", "ok"), ("ui.ack.result", None), ("ui.ack.sequence", -1),
    ("ui.ack.sequence", 1.5), ("ui.ack.sequence", True), ("ui.ack.text", 1),
    ("stop.intent", False),
])
def test_ack_and_intent_state_values_are_validated(key, bad):
    with pytest.raises(ValueError):
        Blueprint("ops", (stop(),)).validate_state_values({key: bad})


def test_ack_keys_are_shared_between_rows_of_different_primitives():
    rec = BlueprintComponent.menu_item(
        "rec", title="Record", action="rec.toggle", value_binding="rec.on",
        text_binding="rec.text", title_binding="rec.title", detail_binding="rec.detail",
        order=10, **ACK)
    mode = BlueprintComponent.palm_menu(
        "mode", title="Mode", action="mode.toggle", value_binding="mode.teleop",
        text_binding="mode.text", order=0, **ACK)
    pick = BlueprintComponent.menu_select(
        "task", title="Task", action="task.set", options_binding="task.options",
        value_binding="task.value", title_binding="task.title", detail_binding="task.detail",
        order=30, **ACK)
    lock = BlueprintComponent.controller_menu(
        "lock", title="Teleop", action="teleop.lock", value_binding="teleop.on",
        text_binding="lock.text", title_binding="lock.title", order=-5, **ACK)
    b = Blueprint("ops", (stop(), rec, mode, pick, lock))
    for c in (rec, mode, pick, lock):
        assert {"ack_sequence", "ack_result", "ack_text"} <= set(c.bindings)
    assert rec.properties["order"] == 10 and lock.properties["order"] == -5
    assert b.binding_types()["ui.ack.sequence"] == "integer"
    b.validate_state_values({"ui.ack.sequence": 7, "ui.ack.result": "deferred",
                             "ui.ack.text": "Countdown", "rec.text": "Stop 00:12",
                             "rec.detail": "", "task.title": "Task"})
    with pytest.raises(ValueError):
        BlueprintComponent.menu_item("m", title="t", action="a", value_binding="v", order=200)


def test_existing_menu_builders_serialize_unchanged_without_new_arguments():
    item = BlueprintComponent.menu_item("m", title="t", action="a", value_binding="v")
    assert "order" not in item.properties and set(item.bindings) == {"value"}
    palm = BlueprintComponent.palm_menu("p", title="t", action="a", value_binding="v")
    assert "order" not in palm.properties and set(palm.bindings) == {"value"}
    menu = BlueprintComponent.controller_menu("c", title="t", action="a", value_binding="v",
                                              detail_binding="d")
    assert set(menu.bindings) == {"value", "detail"}
    select = BlueprintComponent.menu_select("s", title="t", action="a", options_binding="o",
                                            value_binding="v")
    assert set(select.bindings) == {"options", "value"}
    with pytest.raises(TypeError):  # menu_select has no status text binding
        BlueprintComponent.menu_select("s", title="t", action="a", options_binding="o",
                                       value_binding="v", text_binding="x")


def test_countdown_contract():
    c = countdown()
    assert c.anchor == "head" and c.user_overridable is False
    assert PRIMITIVES["countdown"]["singleton"] and not PRIMITIVES["countdown"]["events"]
    assert PRIMITIVES["countdown"]["bindings"]["sample"]["semantics"] == "refresh_token"
    b = Blueprint("cd", (c,))
    b.validate_state_values({"cd.active": True, "cd.remaining_ms": 2400.5, "cd.total_ms": 3000,
                             "cd.sample": 12, "cd.text": "Start recording", "cd.hint": "",
                             "cd.outcome": "", "cd.outcome_text": ""})
    b.validate_state_values({"cd.active": False, "cd.outcome": "cancelled", "cd.sample": 13})
    with pytest.raises(ValueError):
        Blueprint("cd", (c, countdown(id="second")))
    with pytest.raises(ValueError):
        BlueprintComponent("cd", "countdown", bindings={"active": "a", "remaining_ms": "r"})


@pytest.mark.parametrize("key,bad", [
    ("cd.remaining_ms", -1), ("cd.remaining_ms", 60001), ("cd.remaining_ms", "1"),
    ("cd.total_ms", 60001), ("cd.sample", -1), ("cd.sample", 1.5), ("cd.active", 1),
    ("cd.outcome", "done"), ("cd.outcome_text", None),
])
def test_countdown_rejects_bad_state(key, bad):
    with pytest.raises(ValueError):
        Blueprint("cd", (countdown(),)).validate_state_values({key: bad})


@pytest.mark.parametrize("kwargs", [
    dict(stale_after_ms=99), dict(stale_after_ms=5001), dict(outcome_ms=-1),
    dict(outcome_ms=3001), dict(text=None),
])
def test_countdown_rejects_bad_properties(kwargs):
    with pytest.raises(ValueError):
        countdown(**kwargs)


def test_hand_joystick_contract():
    left, right = joystick(), joystick("right", mode="lateral", saturation_m=0.15)
    assert left.anchor == "world" and left.user_overridable is True
    assert dict(right.properties)["mode"] == "lateral"
    b = Blueprint("js", (left, right))
    b.validate_state_values({"js.left.active": True, "js.left.origin": [0.1, 1.0, -0.3],
                             "js.left.frame": [0, 0.38, 0, 0.92], "js.left.axes": [0.0, 0.42],
                             "js.left.displacement": [0, 0, -0.05], "js.left.sample": 9,
                             "js.left.text": "0.42 m/s"})


@pytest.mark.parametrize("key,bad", [
    ("js.left.origin", [0, 1]), ("js.left.frame", [0, 0, 0]), ("js.left.axes", [0, 0, 0]),
    ("js.left.displacement", [0, 0]), ("js.left.axes", [0, "1"]), ("js.left.sample", -2),
    ("js.left.active", "yes"),
])
def test_hand_joystick_rejects_bad_lengths_and_types(key, bad):
    with pytest.raises(ValueError):
        Blueprint("js", (joystick(),)).validate_state_values({key: bad})


@pytest.mark.parametrize("kwargs", [
    dict(side="center"), dict(mode="circular"), dict(dead_zone_m=0.2),
    dict(saturation_m=0.01), dict(saturation_m=0.5), dict(stale_after_ms=10),
    dict(dead_zone_m=0.1, saturation_m=0.05), dict(color="blue"),
])
def test_hand_joystick_rejects_bad_properties(kwargs):
    with pytest.raises(ValueError):
        joystick(**kwargs)


def test_publish_and_receive_menu_action_with_ack():
    native = FakeNative()
    client = BlueprintClient(native, lambda: True)
    client.set_blueprint(Blueprint("ops", (stop(), countdown(), joystick())))
    wire = native.blueprints[-1]
    assert [c["type"] for c in wire["components"]] == ["menu_action", "countdown", "hand_joystick"]
    client.update({"stop.intent": "stop", "cd.active": False, "cd.remaining_ms": 0,
                   "cd.sample": 0}, timestamp_ns=10)
    native.events.append(json.dumps({
        "schema": "operator.blueprint_event.v1", "blueprint_id": "ops", "blueprint_revision": 1,
        "sequence": 41, "timestamp_ns": 123456789, "component_id": "stop",
        "action": "robot.stop", "value": "stop"}))
    event = client.poll_event(0)
    assert isinstance(event, BlueprintEvent) and event.value == "stop"
    assert event.timestamp_ns == 123456789
    client.update({"ui.ack.sequence": event.sequence, "ui.ack.result": "accepted",
                   "ui.ack.text": "Stopped"}, timestamp_ns=20)
    assert native.states[-1]["values"]["ui.ack.sequence"] == 41
    assert native.states[-1]["values"]["stop.intent"] == "stop"
    native.events.append(json.dumps({
        "schema": "operator.blueprint_event.v1", "blueprint_id": "ops", "blueprint_revision": 1,
        "sequence": 42, "timestamp_ns": 1, "component_id": "stop",
        "action": "robot.stop", "value": True}))
    with pytest.raises(ValueError):  # menu_action events carry the intent string
        client.poll_event(0)


def test_menu_action_shares_item_key_identity():
    a = BlueprintComponent.menu_action("a", action="rec", text="Rec", item_key="rec")
    b = BlueprintComponent.menu_action("b", action="rec", text="Rec", item_key="rec")
    Blueprint("ops", (a, b))
    other = BlueprintComponent.menu_action("c", action="other", item_key="rec")
    with pytest.raises(ValueError):
        Blueprint("ops", (a, other))
