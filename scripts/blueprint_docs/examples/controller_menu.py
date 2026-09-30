from operator_xr import BlueprintComponent

component = BlueprintComponent.controller_menu(
    "arm_menu",
    title="Arm power",
    action="arm.power",
    value_binding="arm.powered",
    detail_binding="arm.detail",
    secondary_action="arm.reset",
    secondary_text="Reset",
)

state = {"arm.powered": True, "arm.detail": "Joint 3 warm (61 °C)"}
