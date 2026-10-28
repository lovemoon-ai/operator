from operator_xr import BlueprintComponent

component = BlueprintComponent.controller_help(
    visible_binding="ui.show_help",
    properties={"settings_label": "Controller help"},
)

state = {"ui.show_help": True}
