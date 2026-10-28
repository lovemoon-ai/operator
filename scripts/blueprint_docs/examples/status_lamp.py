from operator_xr import BlueprintComponent

component = BlueprintComponent.status_lamp(
    "robot_status",
    text="Robot",
    anchor="right_controller",
    state_binding="robot.status",
    text_binding="robot.status_text",
    properties={
        "colors": {"connecting": "#3b82f6"},  # custom state colour
        "pulse_states": ["connecting", "warning"],
    },
)

state = {"robot.status": "active", "robot.status_text": "Ready"}
