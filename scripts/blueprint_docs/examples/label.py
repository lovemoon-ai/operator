from operator_xr import BlueprintComponent, BlueprintTransform

component = BlueprintComponent.label(
    "battery",
    anchor="world",
    transform=BlueprintTransform(position=(0.0, 1.6, -2.0)),
    text_binding="robot.battery_text",
    properties={"font_size": 40, "color": "#ffffff"},
)

state = {"robot.battery_text": "Battery 87%"}
