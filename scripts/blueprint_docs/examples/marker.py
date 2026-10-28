from operator_xr import BlueprintComponent

component = BlueprintComponent.marker(
    "goal",
    shape="pin",  # sphere | ring | arrow | pin
    text="Goal A",
    position_binding="nav.goal",
    properties={"size": 0.3, "pulse": True},
)

state = {"nav.goal": [3.0, 0.0, -4.5]}
