from operator_xr import BlueprintComponent

component = BlueprintComponent.choice_dialog(
    "result", action="episode.resolve",
    request_id_binding="result.id", visible_binding="result.visible",
    available_binding="result.available", text_binding="result.text",
    acknowledged_request_binding="result.ack", message_binding="result.message",
    choices=["success", "failure", "discarded"],
    button_labels=["Success + save", "Failure + save", "Discard + delete"],
    title="Recording stopped",
)
state = {"result.id": "episode-42", "result.visible": True, "result.available": True,
         "result.text": "Choose the result", "result.ack": "", "result.message": ""}
# A click emits a JSON string with request_id, choice and a unique attempt.
# Commit on the host, then publish result.visible=False.
# On error echo the exact event value to result.ack and explain in result.message.
