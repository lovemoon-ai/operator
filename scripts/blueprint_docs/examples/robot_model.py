from operator_xr import BlueprintComponent

# Usually: asset = mujoco_asset.from_mujoco(model, root_body=..., joint_names=...)
#          component = asset.component("robot", asset_port=8765, ...)
component = BlueprintComponent.robot_model(
    "robot",
    asset_sha256="9f2c4e7a1b3d5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8",
    asset_size=1_482_112,
    asset_port=8765,  # served by RobotAssetServer on the robot host
    joint_names=["hip", "knee", "ankle"],
    joint_positions_binding="robot.q",
    base_pose_binding="robot.base",
    sample_binding="robot.sample",
)

state = {
    "robot.q": [0.35, -0.70, 0.35],  # radians, joint_names order
    "robot.base": [0.0, 0.8, -2.0, 0.0, 0.0, 0.0, 1.0],  # x y z qx qy qz qw
    "robot.sample": 1024,  # bump once per new robot sample
}
