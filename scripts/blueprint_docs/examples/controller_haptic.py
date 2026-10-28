from operator_xr import BlueprintComponent

# Include only when the current peer Hello advertises
# blueprint_controller_haptic_v1; see python/examples/controller_haptic.py.
component = BlueprintComponent.controller_haptic(
    "align.left.haptic", side="left", pulse_binding="align.left.pulse",
    amplitude_binding="align.amplitude", duration_ms_binding="align.duration_ms",
    enabled_binding="align.enabled",
)
# Initial value is silent. Update parameters AND token together to vibrate once.
state = {"align.left.pulse": 0, "align.amplitude": 0.6,
         "align.duration_ms": 60, "align.enabled": True}
