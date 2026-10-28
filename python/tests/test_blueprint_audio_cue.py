"""Host contracts only. Playback/lifecycle/wearer coverage runs on target XR."""
import importlib.util
from pathlib import Path
from types import SimpleNamespace
import pytest
from operator_xr import Blueprint, BlueprintComponent
from operator_xr._blueprint_spec import PRIMITIVES

def component():
    return BlueprintComponent.audio_cue("sound", pulse_binding="p", notes_binding="n",
        enabled_binding="e", volume_binding="v")

def test_defaults_required_declarations_and_complete_snapshots():
    c = component()
    assert c.properties == {"enabled": True, "volume": 1.}
    spec = PRIMITIVES[c.type]
    assert spec["anchors"] == ["world"] and not spec["singleton"]
    assert spec["bindings"]["notes"]["items_enum"] == ["do", "re", "mi", "fa", "low"]
    for bindings in ({}, {"pulse":"p"}, {"notes":"n"}):
        with pytest.raises(ValueError):
            BlueprintComponent("bad", "audio_cue", bindings=bindings)
    b = Blueprint("sound", (c,))
    for values in ({}, {"e":False}, {"p":0,"n":[]}, {"p":-1.,"n":["low"]},
                   {"p":9007199254740991,"n":["do","re","mi","fa"],"e":True,"v":1},
                   {"p":-9007199254740991,"n":["fa"],"v":0}):
        b.validate_state_values(values)
    # Array-order arbitration is runtime-global, not one queue per instance.
    Blueprint("sound", (c, BlueprintComponent.audio_cue("other", pulse_binding="p", notes_binding="n")))

@pytest.mark.parametrize("values", [
    {"p":1}, {"n":[]}, {"p":None,"n":[]}, {"p":True,"n":[]},
    {"p":2**53,"n":[]}, {"p":1.5,"n":[]}, {"p":float("nan"),"n":[]},
    {"p":float("inf"),"n":[]}, {"p":10**400,"n":[]},
    *({"p":1,"n":n} for n in (None, "do", [True], [1], ["DO"], ["do"]*5)),
    *({"e":v} for v in (1, "true", None)),
    *({"v":v} for v in (True, "1", None, -.01, 1.01, float("nan"), float("inf"))),
])
def test_invalid_snapshot(values):
    with pytest.raises(ValueError):
        Blueprint("sound", (component(),)).validate_state_values(values)

@pytest.mark.parametrize("kwargs", [{"enabled":1},{"volume":-1},{"volume":True},{"volume":float("inf")}])
def test_invalid_properties(kwargs):
    with pytest.raises(ValueError):
        BlueprintComponent.audio_cue("sound", pulse_binding="p", notes_binding="n", **kwargs)

def test_live_hello_gate_and_runnable_example_batches():
    path = Path(__file__).resolve().parents[1] / "examples/audio_cue.py"
    spec = importlib.util.spec_from_file_location("audio_example", path)
    example = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(example)
    def stats(caps, connected=True, supported=True):
        return SimpleNamespace(connected=connected,blueprint_supported=supported,
            peer_capabilities=caps,generation=1,connection_generation=2)
    for s in [stats([]), stats(["blueprint_v1"]), stats([example.CAPABILITY],False),
              stats([example.CAPABILITY], supported=False)]:
        assert example.components(s) == []
    s = stats([example.CAPABILITY,"blueprint_v1@sha256:old"])
    assert len(example.components(s)) == 1
    s.peer_capabilities.append(example.HAPTIC)
    components = example.components(s)
    assert [c.type for c in components] == ["audio_cue","controller_haptic","controller_haptic"]
    b = Blueprint("demo", tuple(components))
    for pulse,(notes,enabled,volume) in enumerate(example.batches(),1):
        b.validate_state_values({"p":pulse,"notes":notes,"enabled":enabled,"volume":volume,
                                "left.pulse":pulse,"right.pulse":pulse})
    assert ["do","re","mi","fa"] in [n for n,_,_ in example.batches()]
    assert example.generation(s) == (1,2)

def test_client_validates_groups_before_native_and_preserves_merged_state():
    # Host publisher boundary only, including the supported legacy native call.
    from operator_xr.blueprint import BlueprintClient
    from operator_xr._blueprint_spec import SPEC_SHA256
    class Native:
        def __init__(self):
            self.states = []
        def blueprint_spec_sha256(self):
            return SPEC_SHA256
        def set_blueprint_json(self, _payload):
            pass
        def publish_blueprint_state_json(self, payload):
            self.states.append(payload)
        def clear_blueprint(self):
            pass
    native = Native()
    client = BlueprintClient(native, lambda: True)
    definition = Blueprint("audio", (component(),))
    client.set_blueprint(definition)
    with pytest.raises(ValueError):
        client.update({"p":0})
    assert native.states == []
    assert client.update({"p":0,"n":[]}) == 1
    assert client.update({"p":1}) == 2  # A patch merges previous notes.
    assert len(native.states) == 2
    with pytest.raises(ValueError):
        client.update({"p":2,"n":["invalid"]})
    assert len(native.states) == 2
    client.clear()
    client.set_blueprint(definition)
    client.update({"e":False})
    with pytest.raises(ValueError):
        client.update({"p":2})  # Resend cannot inherit old notes.
    assert len(native.states) == 3
