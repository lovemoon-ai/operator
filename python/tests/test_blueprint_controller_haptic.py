"""Host-side contract coverage, not XR hardware/tactile verification."""
import importlib.util
from pathlib import Path
from types import SimpleNamespace

import pytest
from operator_xr import Blueprint, BlueprintComponent
from operator_xr._blueprint_spec import PRIMITIVES

ROOT = Path(__file__).resolve().parents[2]


def component(**kwargs):
    return BlueprintComponent.controller_haptic(
        "haptic", side="left", pulse_binding="p", amplitude_binding="a",
        duration_ms_binding="d", enabled_binding="e", **kwargs,
    )


def test_defaults_bindings_and_independent_instances():
    c = component()
    assert dict(c.properties) == dict(side="left", amplitude=.5, duration_ms=50,
        enabled=True)
    spec = PRIMITIVES[c.type]
    assert spec["host"] == "node3d" and spec["anchors"] == ["world"]
    assert not spec["singleton"] and not spec["events"]
    assert spec["bindings"]["pulse"]["semantics"] == "refresh_token"
    Blueprint("test", (c, BlueprintComponent.controller_haptic(
        "same.side", side="left", pulse_binding="p"),
        BlueprintComponent.controller_haptic("right", side="right", pulse_binding="r")))
    with pytest.raises(ValueError):
        BlueprintComponent("bad", "controller_haptic", properties={"side": "left"})


@pytest.mark.parametrize("token", [0, -1, 1., -9007199254740991, 9007199254740991])
def test_exact_json_integer_endpoints_and_parameter_boundaries(token):
    b = Blueprint("test", (component(),))
    b.validate_state_values({"p": token, "a": 0, "d": 10, "e": False})
    b.validate_state_values({"p": token, "a": 1, "d": 1000, "e": True})
    b.validate_state_values({})  # Omitted pulse never synthesizes an event.


@pytest.mark.parametrize("key,bad", [
    *(('p', v) for v in [True, "1", None, [], 1.5, float('nan'), float('inf'),
                        -float('inf'), 2**53, -(2**53), 2**63-1, 10**400]),
    *(('a', v) for v in [True, "0.5", None, float('nan'), float('inf'), -.001, 1.001]),
    *(('d', v) for v in [True, "50", None, float('nan'), float('inf'), 9.99, 1000.01]),
    *(('e', v) for v in [0, 1, "true", None]),
])
def test_invalid_bound_values_rejected(key, bad):
    with pytest.raises(ValueError):
        Blueprint("test", (component(),)).validate_state_values({key: bad})


@pytest.mark.parametrize("property,bad", [
    ("side", "center"), ("side", True), ("amplitude", True), ("amplitude", -1),
    ("amplitude", float('nan')), ("duration_ms", 9), ("duration_ms", 1001),
    ("duration_ms", float('inf')), ("enabled", 1),
])
def test_raw_schema_and_builder_reject_invalid_properties(property, bad):
    with pytest.raises(ValueError):
        BlueprintComponent("h", "controller_haptic", properties={"side": "left", property: bad}, bindings={"pulse": "p"})
    kwargs = {"side": "left", property: bad}
    with pytest.raises(ValueError):
        BlueprintComponent.controller_haptic("h", pulse_binding="p", **kwargs)


def test_real_peer_gate_is_conservative_and_hash_independent():
    spec = importlib.util.spec_from_file_location("haptic_example", ROOT / "python/examples/controller_haptic.py")
    example = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(example)
    for caps, connected, enabled in [([], True, True), (["blueprint_v1"], True, True),
        ([example.CAPABILITY], False, True), ([example.CAPABILITY], True, False)]:
        assert example.components(SimpleNamespace(peer_capabilities=caps, connected=connected, blueprint_supported=enabled)) == []
    stats = SimpleNamespace(peer_capabilities=[example.CAPABILITY, "blueprint_v1@sha256:older"],
        connected=True, blueprint_supported=True)
    assert len(example.components(stats)) == 2
