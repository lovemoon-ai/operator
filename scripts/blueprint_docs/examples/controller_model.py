from operator_xr import BlueprintComponent

component = BlueprintComponent.controller_model(
    "pause.left.controller", side="left", model="auto",
    pose_binding="pause.left.pose", profile_binding="pause.left.profile",
    color_binding="pause.color", visible_binding="pause.visible",
)
# Preserve these historical values while paused; no refresh token is needed.
state = {
    "pause.left.pose": [-0.25, 1.2, -0.4, 0, 0, 0, 1],
    "pause.left.profile": "/interaction_profiles/bytedance/pico4_controller",
    "pause.color": "#99ccff", "pause.visible": True,
}
