from operator_xr import BlueprintComponent

component = BlueprintComponent.menu_select(
    "task",
    title="Task",
    action="task.select",
    options_binding="task.options",
    value_binding="task.current",
    available_binding="task.ready",
    dialog_title="Choose a task",
)

state = {"task.options": ["Pick cup", "Open drawer", "Wipe table"],
         "task.current": "", "task.ready": True}
# Choosing "Open drawer" and pressing Confirm emits
# BlueprintEvent(action="task.select", value="Open drawer").
# Publish {"task.current": "Open drawer"} once the host accepts it.
