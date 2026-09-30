from operator_xr import BlueprintComponent

component = BlueprintComponent.menu_item(
    "gripper_toggle",
    title="Gripper",
    action="gripper.toggle",
    value_binding="gripper.enabled",
    available_binding="gripper.ready",
    locked_text="Enable",
    unlocked_text="Disable",
)

state = {"gripper.enabled": False, "gripper.ready": True}
# Clicking emits BlueprintEvent(action="gripper.toggle", value=True).
