from operator_xr import BlueprintComponent, BlueprintTransform

component = BlueprintComponent.ground_grid(
    "floor",
    placement_target="robot",  # moves with the robot's recenter
    transform=BlueprintTransform(position=(0.0, 0.0, 0.0)),
    properties={"size": 6.0, "spacing": 0.5, "major_every": 4},
)

state = {}
