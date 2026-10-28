from operator_xr import BlueprintComponent

component = BlueprintComponent.path(
    "route",
    points_binding="nav.route",
    properties={"width": 0.08, "color": "#33ccff"},
)

# Flat [x0, y0, z0, x1, y1, z1, ...] in metres, Y up.
state = {"nav.route": [0.0, 0.02, 0.0,  0.8, 0.02, -1.5,  2.4, 0.02, -2.6,  3.0, 0.02, -4.5]}
