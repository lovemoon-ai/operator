from operator_xr import BlueprintComponent

channels = ("normal", "tangential", "direction", "proximity", "status")
component = BlueprintComponent.fingertip_tactile(
    "touch",
    left_bindings={name: f"tactile.left.{name}" for name in channels},
    sample_binding="tactile.seq",
)

state = {  # thumb, index, middle, ring, little
    "tactile.left.normal": [65535, 4000, 100, 0, 0],
    "tactile.left.tangential": [1200, 200, 0, 0, 0],
    "tactile.left.direction": [0.0, 90.0, 0.0, 0.0, 0.0],
    "tactile.left.proximity": [0.0, 0.0, 0.2, 0.5, 0.8],
    "tactile.left.status": [0, 0, 0, 0, 0],
    "tactile.seq": 5812,
}
