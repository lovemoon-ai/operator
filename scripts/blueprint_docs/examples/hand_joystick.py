from operator_xr import BlueprintComponent

# Include only when the current peer Hello advertises blueprint_hand_ops_v1.
component = BlueprintComponent.hand_joystick(
    "walk", side="left", active_binding="walk.active", origin_binding="walk.origin",
    frame_binding="walk.frame", axes_binding="walk.axes", sample_binding="walk.sample",
    displacement_binding="walk.displacement", text_binding="walk.text",
)

# origin/displacement: metres in the XrFrame.hands space; frame: head yaw at
# fist close [qx, qy, qz, qw]; axes: [right, forward] in -1..1.
state = {"walk.active": True, "walk.origin": [0.12, 1.05, -0.32],
         "walk.frame": [0.0, 0.0, 0.0, 1.0], "walk.displacement": [0.02, 0.0, -0.05],
         "walk.axes": [0.0, 0.42], "walk.sample": 31, "walk.text": "0.42 m/s"}
