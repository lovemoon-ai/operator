from operator_xr import BlueprintComponent

channels = ("normal", "tangential", "direction", "proximity", "status")
component = BlueprintComponent.fingertip_tactile(
    "touch",
    left_bindings={name: f"tactile.left.{name}" for name in channels},
    sample_binding="tactile.seq",
)

state = {  # thumb, index, middle, ring, little
    "tactile.left.normal": [0.9, 0.6, 0.3, 0.1, 0.0],
    "tactile.left.tangential": [0.4, 0.2, 0.0, 0.0, 0.0],
    "tactile.left.direction": [0.0, 90.0, 0.0, 0.0, 0.0],
    "tactile.left.proximity": [0.0, 0.0, 0.2, 0.5, 0.8],
    "tactile.left.status": [1, 1, 1, 1, 1],
    "tactile.seq": 5812,
}
