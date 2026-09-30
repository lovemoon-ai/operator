from operator_xr import BlueprintComponent

component = BlueprintComponent.palm_menu(
    "teleop_lock",
    title="Teleop",
    action="teleop.lock",
    value_binding="teleop.unlocked",
    anchor="left_palm",
)

state = {"teleop.unlocked": False}
# Touching "Unlock" emits BlueprintEvent(action="teleop.lock", value=True).
