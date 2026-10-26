from operator_xr import BlueprintComponent

component = BlueprintComponent.hand_model(
    "pause.left.hand", side="left", joints_binding="pause.left.joints",
    color_binding="pause.color", visible_binding="pause.visible",
)
# An illustrative spatial snapshot, NOT live tracker data or a device test.
# Production: capture all 26 valid positions AND orientations in OpenXR order.
positions = [(-0.25, 1.2, -0.4), (-0.25, 1.16, -0.4)]
positions += [(-0.29, 1.19 + 0.015 * i, -0.4) for i in range(4)]
for finger in range(4):
    positions += [(-0.28 + 0.02 * finger, 1.2 + 0.02 * i, -0.4) for i in range(5)]
state = {
    "pause.left.joints": [value for p in positions for value in (*p, 0, 0, 0, 1)],
    "pause.color": "#99ccff", "pause.visible": True,
}
