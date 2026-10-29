import json
import pytest
from operator_xr.blueprint import Blueprint, BlueprintComponent, BlueprintEvent


def test_choice_dialog_preserves_opaque_identity_and_validates_string_events():
    dialog = BlueprintComponent.choice_dialog(
        "result", action="result.resolve", request_id_binding="id",
        visible_binding="show", available_binding="ready", text_binding="text",
        acknowledged_request_binding="ack", message_binding="error",
        choices=["success", "failure", "discarded"],
        button_labels=["Success + save", "Failure + save", "Discard + delete"],
    )
    bp = Blueprint(blueprint_id="popup", components=(dialog,))
    assert dialog.to_dict()["user_overridable"] is False
    value = json.dumps({"request_id": "1793280000123456789", "choice": "discarded", "attempt": "1"})
    bp.validate_event(BlueprintEvent(blueprint_id="popup", blueprint_revision=1,
        sequence=1, timestamp_ns=1, component_id="result", action="result.resolve", value=value))
    with pytest.raises(ValueError):
        bp.validate_event(BlueprintEvent(blueprint_id="popup", blueprint_revision=1,
            sequence=1, timestamp_ns=1, component_id="result", action="result.resolve", value=True))
