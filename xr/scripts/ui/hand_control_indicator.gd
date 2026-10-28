class_name HandControlIndicator
extends Node3D
## Small wrist-mounted status lamp for bare-hand Revo2 control.

const DISCONNECTED_COLOR := Color(0.32, 0.34, 0.38, 0.95)
const CONNECTED_COLOR := Color(0.08, 1.0, 0.28, 1.0)
const CONTROL_ENABLED_COLOR := Color(1.0, 0.48, 0.06, 1.0)
const LAMP_RADIUS := 0.012
const MAX_TRACKED_POSITION_SQUARED := 1_000_000.0
const CompositionLampLayerScript := preload("res://scripts/ui/composition_lamp_layer.gd")

var _material: StandardMaterial3D
var _lamp: MeshInstance3D
var _layer: Node


func _ready() -> void:
	var lamp := MeshInstance3D.new()
	lamp.name = "Lamp"
	var mesh := SphereMesh.new()
	mesh.radius = LAMP_RADIUS
	mesh.height = LAMP_RADIUS * 2.0
	mesh.radial_segments = 20
	mesh.rings = 10
	lamp.mesh = mesh
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.no_depth_test = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.emission_enabled = true
	_material.emission_energy_multiplier = 1.4
	lamp.material_override = _material
	add_child(lamp)
	_lamp = lamp
	set_status(false, false)
	visible = false


func update_state(
	wrist_position: Variant,
	connected: bool,
	control_enabled: bool,
	shown: bool
) -> void:
	if not shown \
		or not wrist_position is Vector3 \
		or not position_is_safe(wrist_position as Vector3):
		visible = false
		return
	position = wrist_position as Vector3
	set_status(connected, control_enabled)
	visible = true
	_ensure_layer()


## The mesh would be covered by every composition-layer panel (video status
## bar, menus); draw the lamp as a top-sorted composition layer instead.
func _ensure_layer() -> void:
	if is_instance_valid(_layer) or _lamp == null:
		return
	var origin := get_parent() as XROrigin3D
	if origin == null or not origin.is_inside_tree():
		return
	_layer = CompositionLampLayerScript.attach(origin, self, _lamp, _material, LAMP_RADIUS)


func set_status(connected: bool, control_enabled: bool) -> void:
	if _material == null:
		return
	var color := status_color(connected, control_enabled)
	_material.albedo_color = color
	_material.emission = Color(color.r, color.g, color.b, 1.0)


static func status_color(connected: bool, control_enabled: bool) -> Color:
	if not connected:
		return DISCONNECTED_COLOR
	return CONTROL_ENABLED_COLOR if control_enabled else CONNECTED_COLOR


static func position_is_safe(value: Vector3) -> bool:
	if not is_finite(value.x) or not is_finite(value.y) or not is_finite(value.z):
		return false
	var length_squared := value.length_squared()
	return is_finite(length_squared) and length_squared <= MAX_TRACKED_POSITION_SQUARED
