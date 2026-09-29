from operator_xr import Blueprint, BlueprintComponent, XrSession

blueprint = Blueprint(
    blueprint_id="demo",
    components=(
        BlueprintComponent.status_lamp("status", anchor="right_controller", state_binding="robot.status"),
        BlueprintComponent.menu_item("gripper", title="Gripper", action="gripper.toggle",
                                     value_binding="gripper.enabled"),
    ),
)

with XrSession() as session:
    session.blueprint.set_blueprint(blueprint)               # structure: send rarely
    session.blueprint.update({"robot.status": "active",      # state: latest wins
                              "gripper.enabled": False})
    for event in session.blueprint.events(timeout=0.25):     # interactions
        if event.action == "gripper.toggle":
            session.blueprint.update({"gripper.enabled": bool(event.value)})
