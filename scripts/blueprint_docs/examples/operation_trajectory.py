from operator_xr import BlueprintComponent

component = BlueprintComponent.operation_trajectory(
    visible_binding="ui.show_trail",
    properties={"settings_label": "Operation trajectory"},
)

state = {"ui.show_trail": True}
