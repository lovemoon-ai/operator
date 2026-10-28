extends Node3D
## Blueprint `hand_joystick`: a passive overlay of a host-computed bare-hand
## joystick. The host owns fist detection, origin, dead zone and saturation;
## the headset only draws what it is told and never infers from hand joints.
##
## `origin` / `displacement` / `frame` are in the same space as the
## XrStateFrame.hands joint positions (play space, metres, Y-up). They are
## placed with InputModelContext.hand_space_to_world(), the transform the
## `hand_model` ghost uses. Any XR origin / reference-frame / world-scale
## change (or recenter) hides the joystick until a sample token newer than the
## change arrives.

const InputModelContext := preload("res://scripts/blueprint/input_model_context.gd")

const MAX_ABS := 100000.0
const MIN_QUAT_NORM_SQ := 1e-12
const LABEL_HEIGHT_M := 0.06
const LABEL_SIDE_OFFSET_M := 0.02
const RING_HALF_WIDTH_M := 0.0015
const DISPLACEMENT_RADIUS_M := 0.010
const ARROW_HEAD_LENGTH_M := 0.018
const ARROW_HEAD_RADIUS_M := 0.009
const ARROW_SHAFT_WIDTH_M := 0.005
const DIM_ALPHA := 0.16
const RING_ALPHA := 0.45
const HIGHLIGHT_ALPHA := 0.85
const MARK_ALPHA := 0.6
const COOL := Color(0.30, 0.75, 1.0)
const WARM := Color(1.0, 0.45, 0.15)


## Pure validation and freshness logic (unit tested without a scene).
class Logic:
	extends RefCounted

	var _sample: Variant = null
	var _sample_us := 0
	var _awaiting_new_sample := false

	## Record the bound refresh token; true when it changed.
	func observe_sample(sample: Variant, now_us: int) -> bool:
		if not BlueprintContract.value_matches_type(sample, "integer") or float(sample) < 0.0:
			return false
		if _sample != null and sample == _sample:
			return false
		_sample = sample
		_sample_us = now_us
		_awaiting_new_sample = false
		return true

	## Space changed: hide until a sample token newer than this call.
	func invalidate_space() -> void:
		_awaiting_new_sample = true

	func fresh(now_us: int, stale_after_ms: float) -> bool:
		return _sample != null and not _awaiting_new_sample \
			and float(now_us - _sample_us) <= stale_after_ms * 1000.0

	## Validated presentation values, or {} when anything required is invalid.
	static func resolve(values: Dictionary, properties: Dictionary) -> Dictionary:
		var origin_v: Variant = vector(values.get("origin", null), 3)
		var frame_v: Variant = rotation(values.get("frame", null))
		var axes_v: Variant = vector(values.get("axes", null), 2)
		if origin_v == null or frame_v == null or axes_v == null:
			return {}
		var displacement: Variant = null
		var displacement_raw: Variant = values.get("displacement", null)
		if displacement_raw != null:
			displacement = vector(displacement_raw, 3)
			if displacement == null:
				return {}
		var axes_raw := axes_v as Vector3
		var axes := Vector2(clampf(axes_raw.x, -1.0, 1.0), clampf(axes_raw.y, -1.0, 1.0))
		var saturation := _number(values.get("saturation_m", null), 0.02, 0.3,
			_number(properties.get("saturation_m", 0.1), 0.02, 0.3, 0.1))
		var dead_zone := _number(values.get("dead_zone_m", null), 0.0, 0.1,
			_number(properties.get("dead_zone_m", 0.02), 0.0, 0.1, 0.02))
		var text_v: Variant = values.get("text", "")
		return {
			"origin": origin_v as Vector3,
			"rotation": frame_v as Quaternion,
			"displacement": displacement,
			"axes": axes,
			"magnitude": minf(axes.length(), 1.0),
			"saturated": axes.length() >= 1.0 - 1e-6,
			"saturation_m": saturation,
			"dead_zone_m": minf(dead_zone, saturation),
			"text": str(text_v) if text_v is String else "",
		}

	## A finite number array of `length` (2 or 3) with |x| <= MAX_ABS, as a
	## Vector3 (z = 0 for length 2), or null.
	static func vector(value: Variant, length: int) -> Variant:
		var numbers: Variant = _numbers(value, length)
		if numbers == null:
			return null
		var items: PackedFloat64Array = numbers
		return Vector3(items[0], items[1], items[2] if length >= 3 else 0.0)

	## Normalized [x, y, z, w] quaternion, or null when invalid/degenerate.
	static func rotation(value: Variant) -> Variant:
		var numbers: Variant = _numbers(value, 4)
		if numbers == null:
			return null
		var items: PackedFloat64Array = numbers
		var q := Quaternion(items[0], items[1], items[2], items[3])
		if q.length_squared() < MIN_QUAT_NORM_SQ:
			return null
		return q.normalized()

	static func arrow_color(magnitude: float) -> Color:
		return COOL.lerp(WARM, clampf(magnitude, 0.0, 1.0))

	static func _numbers(value: Variant, length: int) -> Variant:
		if not (value is Array or value is PackedFloat32Array or value is PackedFloat64Array \
				or value is PackedInt32Array or value is PackedInt64Array):
			return null
		var items: Array = []
		if value is Array:
			items = value as Array
		else:
			for item: Variant in value:
				items.append(item)
		if items.size() != length:
			return null
		var result := PackedFloat64Array()
		for item: Variant in items:
			if not (item is int or item is float):
				return null
			var number := float(item)
			if not is_finite(number) or absf(number) > MAX_ABS:
				return null
			result.append(number)
		return result

	static func _number(value: Variant, minimum: float, maximum: float, fallback: float) -> float:
		if not (value is int or value is float):
			return fallback
		var number := float(value)
		if not is_finite(number) or number < minimum or number > maximum:
			return fallback
		return number


var _logic := Logic.new()
var _space: RefCounted
var _origin: XROrigin3D
var _side := "left"
var _mode := "planar"
var _color := Color(0.31, 0.76, 0.97)
var _stale_after_ms := 300.0
var _properties: Dictionary = {}
var _values: Dictionary = {}
var _enabled := false
var _visual: Node3D
var _planar: Node3D
var _lateral: Node3D
var _dead_disc: MeshInstance3D
var _saturation_ring: MeshInstance3D
var _ring_mesh: TorusMesh
var _hand_mark: MeshInstance3D
var _arrow: Node3D
var _arrow_shaft: MeshInstance3D
var _arrow_head: MeshInstance3D
var _bar: MeshInstance3D
var _bar_dead: MeshInstance3D
var _slider: MeshInstance3D
var _label: Label3D
var _materials: Dictionary = {}


func configure(properties: Dictionary, origin: XROrigin3D) -> bool:
	_properties = properties
	_origin = origin
	_side = str(properties.get("side", ""))
	_mode = str(properties.get("mode", "planar"))
	if _side not in ["left", "right"] or _mode not in ["planar", "lateral"]:
		return false
	_stale_after_ms = clampf(float(properties.get("stale_after_ms", 300)), 50.0, 2000.0)
	_color = _parse_color(properties.get("color", "#4fc3f7"), _color)
	_reset_space()
	_build()
	return true


## Space changed (recenter, reference frame, origin move): hide until a newer sample.
func invalidate_space() -> void:
	_logic.invalidate_space()
	_reset_space()
	_set_shown(false)


## Resolved property/binding values from BlueprintRuntime; `enabled` is
## `visible and not suspended`.
func update_state(values: Dictionary, enabled: bool) -> void:
	_enabled = enabled
	_values = values
	_logic.observe_sample(values.get("sample", null), Time.get_ticks_usec())
	_render()


func tick(_delta: float) -> void:
	if _space != null and bool(_space.call("poll")):
		invalidate_space()
	_render()


func is_showing() -> bool:
	return _visual != null and _visual.visible and is_visible_in_tree()


func _reset_space() -> void:
	_space = InputModelContext.new()
	_space.call("configure", _origin, null)


func _render() -> void:
	if not _enabled or not is_inside_tree() or not is_visible_in_tree():
		_set_shown(false)
		return
	var active_v: Variant = _values.get("active", false)
	if not active_v is bool or not bool(active_v) \
			or not _logic.fresh(Time.get_ticks_usec(), _stale_after_ms):
		_set_shown(false)
		return
	var state := Logic.resolve(_values, _properties)
	if state.is_empty():
		_set_shown(false)
		return
	var space: Transform3D = _space.call("hand_space_to_world")
	var origin: Vector3 = state["origin"]
	var rotation: Quaternion = state["rotation"]
	var frame := Transform3D(Basis(rotation), origin)
	var visual_pose := space * frame
	if not visual_pose.is_finite():
		_set_shown(false)
		return
	_visual.global_transform = visual_pose
	var axes: Vector2 = state["axes"]
	var saturation: float = state["saturation_m"]
	var dead_zone: float = state["dead_zone_m"]
	var magnitude: float = state["magnitude"]
	var mark_color := Logic.arrow_color(magnitude)
	if _mode == "planar":
		_dead_disc.visible = dead_zone > 0.0
		_dead_disc.scale = Vector3(maxf(dead_zone, 0.0001), 1.0, maxf(dead_zone, 0.0001))
		if not is_equal_approx(_ring_mesh.outer_radius, saturation + RING_HALF_WIDTH_M):
			_ring_mesh.inner_radius = saturation - RING_HALF_WIDTH_M
			_ring_mesh.outer_radius = saturation + RING_HALF_WIDTH_M
		var ring_color := _color.lerp(Color.WHITE, 0.5) if bool(state["saturated"]) else _color
		_tint(_saturation_ring, ring_color, HIGHLIGHT_ALPHA if bool(state["saturated"]) else RING_ALPHA)
		var displacement_v: Variant = state["displacement"]
		_hand_mark.visible = displacement_v is Vector3
		if displacement_v is Vector3:
			# Displacement is in play space; express it in the frame's local axes.
			_hand_mark.position = rotation.inverse() * (displacement_v as Vector3)
		var direction := Vector3(axes.x, 0.0, -axes.y) * saturation
		var length := direction.length()
		_arrow.visible = length > 0.002
		if _arrow.visible:
			_arrow.basis = Basis(Vector3.UP, atan2(-direction.z, direction.x))
			var head := minf(ARROW_HEAD_LENGTH_M, length * 0.5)
			var shaft := maxf(length - head, 0.0005)
			_arrow_shaft.scale = Vector3(shaft, 1.0, 1.0)
			_arrow_shaft.position = Vector3(shaft * 0.5, 0.0, 0.0)
			_arrow_head.scale = Vector3(head / ARROW_HEAD_LENGTH_M, head / ARROW_HEAD_LENGTH_M, head / ARROW_HEAD_LENGTH_M)
			_arrow_head.position = Vector3(length - head * 0.5, 0.0, 0.0)
			_tint(_arrow_shaft, mark_color, MARK_ALPHA)
			_tint(_arrow_head, mark_color, MARK_ALPHA)
	else:
		_bar.scale = Vector3(saturation * 2.0, 1.0, 1.0)
		_bar_dead.visible = dead_zone > 0.0
		_bar_dead.scale = Vector3(maxf(dead_zone * 2.0, 0.0001), 1.0, 1.0)
		_slider.position = Vector3(axes.x * saturation, 0.0, 0.0)
		_tint(_slider, mark_color, MARK_ALPHA)
		_tint(_bar, _color.lerp(Color.WHITE, 0.5) if bool(state["saturated"]) else _color,
			HIGHLIGHT_ALPHA if bool(state["saturated"]) else RING_ALPHA)
	var text := str(state["text"])
	_label.visible = not text.is_empty()
	if _label.visible:
		_label.text = text
		var side_sign := -1.0 if _side == "left" else 1.0
		var label_play := origin + rotation * Vector3(side_sign * LABEL_SIDE_OFFSET_M, 0.0, 0.0) \
			+ Vector3(0.0, LABEL_HEIGHT_M, 0.0)
		_label.global_position = space * label_play
	_set_shown(true)


func _set_shown(shown: bool) -> void:
	if _visual != null:
		_visual.visible = shown
	if _label != null and not shown:
		_label.visible = false


func _build() -> void:
	_visual = Node3D.new()
	_visual.name = "Joystick"
	_visual.visible = false
	add_child(_visual)
	_planar = Node3D.new()
	_planar.visible = _mode == "planar"
	_visual.add_child(_planar)
	_lateral = Node3D.new()
	_lateral.visible = _mode == "lateral"
	_visual.add_child(_lateral)
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.001
	disc.radial_segments = 48
	disc.rings = 1
	_dead_disc = _mesh(_planar, disc, _color, DIM_ALPHA)
	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 0.1 - RING_HALF_WIDTH_M
	_ring_mesh.outer_radius = 0.1 + RING_HALF_WIDTH_M
	_ring_mesh.rings = 64
	_ring_mesh.ring_segments = 6
	_saturation_ring = _mesh(_planar, _ring_mesh, _color, RING_ALPHA)
	var sphere := SphereMesh.new()
	sphere.radius = DISPLACEMENT_RADIUS_M
	sphere.height = DISPLACEMENT_RADIUS_M * 2.0
	sphere.radial_segments = 16
	sphere.rings = 8
	_hand_mark = _mesh(_planar, sphere, Color.WHITE, MARK_ALPHA)
	_arrow = Node3D.new()
	_planar.add_child(_arrow)
	var shaft := BoxMesh.new()
	shaft.size = Vector3(1.0, ARROW_SHAFT_WIDTH_M * 0.5, ARROW_SHAFT_WIDTH_M)
	_arrow_shaft = _mesh(_arrow, shaft, COOL, MARK_ALPHA)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = ARROW_HEAD_RADIUS_M
	cone.height = ARROW_HEAD_LENGTH_M
	cone.radial_segments = 12
	cone.rings = 1
	_arrow_head = _mesh(_arrow, cone, COOL, MARK_ALPHA)
	# CylinderMesh points along +Y; the arrow points along its local +X.
	_arrow_head.rotation = Vector3(0.0, 0.0, -PI * 0.5)
	var bar := BoxMesh.new()
	bar.size = Vector3(1.0, 0.003, 0.010)
	_bar = _mesh(_lateral, bar, _color, RING_ALPHA)
	var bar_dead := BoxMesh.new()
	bar_dead.size = Vector3(1.0, 0.004, 0.012)
	_bar_dead = _mesh(_lateral, bar_dead, _color.darkened(0.5), DIM_ALPHA * 2.0)
	var slider := BoxMesh.new()
	slider.size = Vector3(0.008, 0.022, 0.022)
	_slider = _mesh(_lateral, slider, COOL, MARK_ALPHA)
	_label = Label3D.new()
	_label.name = "Text"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 32
	_label.pixel_size = 0.0005
	_label.outline_size = 8
	_label.shaded = false
	_label.double_sided = true
	_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tint := Color(0.75, 0.88, 1.0) if _side == "left" else Color(1.0, 0.88, 0.72)
	_label.modulate = _color.lerp(tint, 0.6)
	_label.visible = false
	add_child(_label)


func _mesh(parent: Node3D, mesh: Mesh, color: Color, alpha: float) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	instance.material_override = material
	parent.add_child(instance)
	return instance


static func _tint(instance: MeshInstance3D, color: Color, alpha: float) -> void:
	var material := instance.material_override as StandardMaterial3D
	if material != null:
		material.albedo_color = Color(color.r, color.g, color.b, alpha)


static func _parse_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value as Color
	if value is String and Color.html_is_valid(str(value)):
		return Color.from_string(str(value), fallback)
	if value is Array and (value as Array).size() >= 3:
		var channels := value as Array
		for channel: Variant in channels:
			if not (channel is int or channel is float):
				return fallback
		return Color(float(channels[0]), float(channels[1]), float(channels[2]),
			float(channels[3]) if channels.size() >= 4 else 1.0)
	return fallback
