extends RefCounted
## One Blueprint generation's relation cache. Never caches pose samples to pair.
## Frozen historical instances copy a relation; live tracker loss cannot move them.

var profiles: Dictionary = {}
var _relations: Dictionary = {}
var _trackers: Dictionary = {}
var _last_poll_frame := -1
var _origin: XROrigin3D
var _provider: Object
var _origin_transform := Transform3D.IDENTITY
var _reference_frame := Transform3D.IDENTITY
var _world_scale := 1.0
var invalidated := false


func configure(origin: XROrigin3D, provider: Object) -> void:
	_origin = origin
	_provider = provider
	_origin_transform = (origin.global_transform if origin.is_inside_tree() else origin.transform) if origin != null else Transform3D.IDENTITY
	_reference_frame = XRServer.get_reference_frame()
	_world_scale = XRServer.world_scale


func invalidate() -> void:
	invalidated = true
	_relations.clear()


func poll() -> bool:
	if invalidated:
		return false
	var origin_transform: Transform3D = (_origin.global_transform if _origin.is_inside_tree() else _origin.transform) if _origin != null else Transform3D.IDENTITY
	if not origin_transform.is_equal_approx(_origin_transform) \
			or not XRServer.get_reference_frame().is_equal_approx(_reference_frame) \
			or not is_equal_approx(XRServer.world_scale, _world_scale):
		invalidate()
		return true
	if _provider == null or not _provider.has_method("get_controller_model_sample"):
		return false
	var process_frame := Engine.get_process_frames()
	if _last_poll_frame == process_frame:
		return false
	_last_poll_frame = process_frame
	for side in ["left", "right"]:
		var hand := 0 if side == "left" else 1
		var sample_v: Variant = _provider.call("get_controller_model_sample", hand)
		if not sample_v is Dictionary:
			continue
		var sample: Dictionary = sample_v
		var profile := str(sample.get("profile", ""))
		profiles[side] = profile
		var tracker_id := int(sample.get("tracker_id", 0))
		if _trackers.has(side) and int(_trackers[side]) != tracker_id:
			for key in _relations.keys():
				if str(key).begins_with(side + ":"):
					_relations.erase(key)
		_trackers[side] = tracker_id
		if profile.is_empty() or not bool(sample.get("valid", false)):
			continue
		var relative_v: Variant = sample.get("relative")
		if relative_v is Transform3D and (relative_v as Transform3D).is_finite():
			var cache_key: String = str(side) + ":" + profile
			var previous: Dictionary = _relations.get(cache_key, {})
			if not previous.is_empty() and str(previous.get("reported_action", "")) != str(sample.get("reported_action", "")):
				invalidate()
				return true
			if previous.is_empty():
				print("[BlueprintGhost] side=%s profile=%s reported=%s aim_available=%s correction=%s frame=%s" % [
					side, profile, str(sample.get("reported_action", "")),
					str(sample.get("aim_available", false)), str(relative_v), str(sample.get("process_frame", -1))])
			_relations[cache_key] = sample.duplicate(true)
	return false


func relation(side: String, profile: String) -> Dictionary:
	return (_relations.get(side + ":" + profile, {}) as Dictionary).duplicate(true)


func hand_space_to_world() -> Transform3D:
	# Same spatial joint space emitted by TrackingProvider, never bone-local.
	return _origin_transform * _reference_frame * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * _world_scale), Vector3.ZERO)
