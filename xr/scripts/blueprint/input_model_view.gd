extends Node3D
## Historical input-device renderer. Only tick()/update_sample() drive its mesh.
## No XR node/modifier, stale timer, physics body, collision or input handler.

signal warning_raised(message: String)

const Catalog := preload("res://scripts/blueprint/input_model_catalog.gd")
const HAND_BONES := [
	"", "wrist", "thumb-metacarpal", "thumb-phalanx-proximal",
	"thumb-phalanx-distal", "thumb-tip",
	"index-finger-metacarpal", "index-finger-phalanx-proximal",
	"index-finger-phalanx-intermediate", "index-finger-phalanx-distal", "index-finger-tip",
	"middle-finger-metacarpal", "middle-finger-phalanx-proximal",
	"middle-finger-phalanx-intermediate", "middle-finger-phalanx-distal", "middle-finger-tip",
	"ring-finger-metacarpal", "ring-finger-phalanx-proximal",
	"ring-finger-phalanx-intermediate", "ring-finger-phalanx-distal", "ring-finger-tip",
	"pinky-finger-metacarpal", "pinky-finger-phalanx-proximal",
	"pinky-finger-phalanx-intermediate", "pinky-finger-phalanx-distal", "pinky-finger-tip",
]

var registration_status := "no_snapshot"
var selected_model := ""
var selected_profile := ""
var reported_action := ""
var _kind := ""
var _side := ""
var _model := "auto"
var _opacity := 0.4
var _smoothing_s := 0.04
var _context: RefCounted
var _visual: Node3D
var _skeleton: Skeleton3D
var _bone_joints: Dictionary = {}
var _materials: Array[Dictionary] = []
var _target: Array[Transform3D] = []
var _shown: Array[Transform3D] = []
var _raw_target: Array = []
var _input_profile := ""
var _relative := Transform3D.IDENTITY
var _invalidated := false
var _tint := Color.WHITE
var _asset_ready := false
# Godot 4.5 OpenXR converts joint axes to Humanoid. Undo that for the WebXR skin.
const GODOT_TO_WEBXR := Basis(Vector3(-1, 0, 0), Vector3(0, 0, -1), Vector3(0, -1, 0))


func configure(kind: String, properties: Dictionary, context: RefCounted) -> bool:
	_kind = kind
	_side = str(properties.get("side", ""))
	_model = str(properties.get("model", "auto"))
	_opacity = float(properties.get("opacity", 0.4))
	_smoothing_s = float(properties.get("smoothing_ms", 40)) / 1000.0
	_context = context
	if _side not in ["left", "right"]:
		warning_raised.emit("Input model side must be left or right")
		return false
	if kind == "controller_model" and _model != "auto" and not Catalog.valid_model(_model):
		warning_raised.emit("Unknown controller model: " + _model)
		return false
	return true


func invalidate_space() -> void:
	_invalidated = true
	_target.clear()
	_shown.clear()
	_raw_target.clear()
	registration_status = "space_invalidated"
	if _visual != null:
		_visual.visible = false


func update_sample(values: Variant, profile: Variant = "", tint: Color = Color.WHITE) -> bool:
	_tint = tint
	_apply_tint()
	if _invalidated or values == null:
		return false
	var count := 26 if _kind == "hand_model" else 1
	if not values is Array or (values as Array).size() != count * 7:
		return false
	# Enforce the same contract when called outside BlueprintRuntime as well.
	var contract := {"type": "number_array", "length": count * 7, "pose_array": true}
	if not BlueprintContract._field_value_error(values, contract).is_empty():
		return false
	var bound_profile := str(profile) if profile is String else ""
	if values == _raw_target and bound_profile == _input_profile:
		return true # Color/visibility updates cannot recapture a live pose relation.
	var first := _target.is_empty()
	var targets: Array[Transform3D] = []
	for offset in range(0, count * 7, 7):
		var q := Quaternion(float(values[offset + 3]), float(values[offset + 4]),
			float(values[offset + 5]), float(values[offset + 6])).normalized()
		targets.append(Transform3D(Basis(q),
			Vector3(float(values[offset]), float(values[offset + 1]), float(values[offset + 2]))))
	var profile_key := selected_profile
	if _kind == "controller_model":
		profile_key = bound_profile if not bound_profile.is_empty() else str(_context.get("profiles").get(_side, ""))
		var model_key := _model if _model != "auto" else Catalog.model_for_profile(profile_key)
		if not _load_visual(model_key):
			return false
		# A historical instance owns this copy. Later runtime changes cannot alter it.
		if first or profile_key != selected_profile or registration_status != "runtime_relation":
			var relation: Dictionary = _context.call("relation", _side, profile_key)
			_relative = Transform3D.IDENTITY
			registration_status = "approximate_reported_origin"
			reported_action = ""
			if not relation.is_empty():
				_relative = relation["relative"]
				reported_action = str(relation.get("reported_action", ""))
				registration_status = "runtime_relation"
			if _model != "auto" and _model != "generic" and Catalog.model_for_profile(profile_key) != _model:
				registration_status = "approximate_model_profile_mismatch"
			if model_key == "generic":
				registration_status = "approximate_generic_geometry"
			if registration_status != "runtime_relation":
				warning_raised.emit("Controller ghost %s/%s: %s (profile=%s, model=%s)" % [
					name, _side, registration_status, profile_key, model_key])
		selected_profile = profile_key
	else:
		if not _load_visual("hand"):
			return false
		registration_status = "historical_joints"
	_target = targets
	_raw_target = (values as Array).duplicate()
	_input_profile = bound_profile
	if first or _smoothing_s <= 0:
		_shown = _target.duplicate()
	_apply_pose()
	return true


func tick(delta: float) -> void:
	if _invalidated or _target.is_empty():
		return
	var alpha := 1.0 if _smoothing_s <= 0 else 1.0 - exp(-maxf(delta, 0.0) / _smoothing_s)
	for index in range(_target.size()):
		var a := _shown[index]
		var b := _target[index]
		_shown[index] = Transform3D(
			Basis(a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(), alpha)),
			a.origin.lerp(b.origin, alpha))
	_apply_pose()


func _load_visual(model: String) -> bool:
	if selected_model == model and _visual != null:
		return _asset_ready
	var packed := Catalog.scene(model, _side)
	if packed == null:
		warning_raised.emit("Bundled input model unavailable: " + model)
		return false
	var replacement := packed.instantiate() as Node3D
	if replacement == null:
		return false
	if _visual != null:
		_visual.free()
	_visual = Node3D.new()
	_visual.add_child(replacement)
	_asset_ready = false
	selected_model = model
	_materials.clear()
	_bone_joints.clear()
	_skeleton = null
	_visual.visible = false
	add_child(_visual)
	_prepare_visual(_visual)
	if _kind == "hand_model":
		if _skeleton == null:
			warning_raised.emit("Bundled hand has no skeleton")
			return false
		for joint in range(1, 26):
			var bone := _skeleton.find_bone(HAND_BONES[joint])
			if bone < 0:
				# Godot's importer may sanitize glTF bone names.
				bone = _skeleton.find_bone(str(HAND_BONES[joint]).replace("-", "_"))
			if bone < 0:
				warning_raised.emit("Missing bundled hand bone: " + str(HAND_BONES[joint]))
				return false
			_bone_joints[bone] = joint
	_asset_ready = true
	_apply_tint()
	return true


func _prepare_visual(node: Node) -> void:
	if node is AnimationPlayer or node is SkeletonModifier3D:
		node.process_mode = Node.PROCESS_MODE_DISABLED
	if node is Skeleton3D:
		_skeleton = node as Skeleton3D
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		for surface in range(mesh_instance.mesh.get_surface_count()):
			var original := mesh_instance.get_active_material(surface) as StandardMaterial3D
			var material: StandardMaterial3D = original.duplicate(false) as StandardMaterial3D if original != null else StandardMaterial3D.new()
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.render_priority = -100
			material.no_depth_test = false
			mesh_instance.set_surface_override_material(surface, material)
			_materials.append({"material": material, "color": material.albedo_color})
	for child in node.get_children():
		_prepare_visual(child)


func _apply_tint() -> void:
	for entry in _materials:
		var material: StandardMaterial3D = entry["material"]
		var base: Color = entry["color"]
		material.albedo_color = base * _tint * Color(1, 1, 1, _opacity)


func _apply_pose() -> void:
	if _visual == null or _shown.is_empty():
		return
	_visual.visible = true
	if _kind == "controller_model":
		_visual.transform = _shown[0] * _relative
		return
	if _skeleton == null or not is_inside_tree():
		return
	# Root the imported skin at historical palm; never at the current real hand.
	var space: Transform3D = _context.call("hand_space_to_world")
	_visual.transform = space * _shown[0]
	var skeleton_inverse := _skeleton.global_transform.affine_inverse()
	var targets: Dictionary = {}
	for bone_v in _bone_joints:
		var bone := int(bone_v)
		var joint := int(_bone_joints[bone])
		var joint_pose := _shown[joint]
		joint_pose.basis = joint_pose.basis * GODOT_TO_WEBXR
		targets[bone] = skeleton_inverse * global_transform * space * joint_pose
	for bone_v in _bone_joints:
		var bone := int(bone_v)
		var parent := _skeleton.get_bone_parent(bone)
		var local_pose: Transform3D = targets[bone]
		if parent >= 0:
			var parent_pose: Transform3D = targets.get(parent, _skeleton.get_bone_global_rest(parent))
			local_pose = parent_pose.affine_inverse() * local_pose
		_skeleton.set_bone_pose(bone, local_pose)
