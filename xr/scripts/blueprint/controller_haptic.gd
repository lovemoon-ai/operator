extends Node3D
## A state edge, never an event queue. A fresh instance always starts silent.
## Runtime visits instances in Blueprint array order; last eligible same-side wins.

const MAX_TOKEN := 9007199254740991
var _has_token := false
var _token := 0
var _controller: XRController3D


func configure(controller: XRController3D) -> void:
	_controller = controller


func update_sample(token: Variant, amplitude: Variant, duration_ms: Variant,
		enabled: Variant, active: bool) -> void:
	# Defend this dynamic boundary as well as the canonical state validator.
	if not (token is int or token is float) or not is_finite(float(token)):
		return
	if absf(float(token)) > MAX_TOKEN or float(token) != floorf(float(token)):
		return
	if not _valid_number(amplitude, 0.0, 1.0) or not _valid_number(duration_ms, 10.0, 1000.0) or not enabled is bool:
		return
	var next_token := int(token)
	var changed := _has_token and next_token != _token
	_has_token = true
	_token = next_token # Consume before every readiness/visibility/enabled gate.
	if not changed or not enabled or not active or not _controller_ready():
		return
	# OpenXR replaces the active vibration on this action/side; delay=0 in pulse.
	# Do not call fire_confirm, schedule a timer, or enqueue old token edges.
	_play_pulse(float(amplitude), float(duration_ms) / 1000.0)


func _play_pulse(amplitude: float, duration_seconds: float) -> void:
	Haptics.pulse(_controller, amplitude, duration_seconds)


func _controller_ready() -> bool:
	if not is_instance_valid(_controller) or not _controller.get_is_active():
		return false
	var tracker: XRPositionalTracker = XRServer.get_tracker(_controller.tracker) as XRPositionalTracker
	if tracker == null:
		return false
	var profile := String(tracker.profile)
	if profile.is_empty() or profile == Haptics.INTERACTION_PROFILE_NONE:
		return false
	var pose: XRPose = tracker.get_pose(_controller.pose)
	if pose == null or not pose.has_tracking_data or pose.tracking_confidence == XRPose.XR_TRACKING_CONFIDENCE_NONE:
		return false
	return Haptics.should_use_controller_feedback(_controller)


func _valid_number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= minimum and float(value) <= maximum
