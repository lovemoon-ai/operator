from operator_xr import BlueprintComponent

# Include only when the current peer Hello advertises blueprint_hand_ops_v1
# (check session.stats().peer_capabilities); old APKs never receive it.
component = BlueprintComponent.menu_action(
    "rec.toggle", action="rec.toggle", text="Start recording", style="primary",
    order=10, text_binding="rec.text", intent_binding="rec.intent",
    highlight_binding="rec.active", ack_sequence_binding="ui.ack.sequence",
    ack_result_binding="ui.ack.result", ack_text_binding="ui.ack.text",
)

state = {"rec.text": "Start recording", "rec.intent": "start", "rec.active": False}
# A press emits BlueprintEvent(action="rec.toggle", value="start"). Check the
# intent against your state, then acknowledge in the same update that applies it:
# {"ui.ack.sequence": event.sequence, "ui.ack.result": "deferred",
#  "ui.ack.text": "Countdown"}
