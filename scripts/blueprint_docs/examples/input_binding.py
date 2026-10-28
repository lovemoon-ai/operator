from operator_xr import BlueprintComponent

component = BlueprintComponent.input_binding(
    "reset_hold",
    action="robot.reset",
    available_binding="reset.available",
    required_binding="reset.required",
    acknowledged_request_binding="reset.ack",
    success_binding="reset.ok",
    target_component="robot",
    hold_seconds=1.0,
)

# After handling the event, echo its request ID with the result:
state = {"reset.available": True, "reset.required": False,
         "reset.ack": "req-7f3a", "reset.ok": True}
