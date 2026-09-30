extends OpenXRCompositionLayerQuad
## Status lamp drawn as a composition layer above every UI panel.
##
## A lamp mesh lives in the projection layer, which the compositor always
## blends *under* composition-layer panels (video status bar, sidecar, ...),
## whatever its material depth settings. This layer mirrors a source lamp
## (position, visibility, and the colour of its material) as a small
## head-facing disc at `LayerOrder.SYSTEM_INDICATOR`, and hides the source
## mesh so the lamp is not drawn twice.
##
## OpenXR composition layers take their pose from their local transform, so
## the layer must be a direct child of the XROrigin3D; use `attach()`.

const LayerOrder := preload("res://scripts/ui/composition_layer_order.gd")
const HandUnlockButtonScript := preload("res://scripts/ui/hand_unlock_button.gd")

const VIEWPORT_PX := 64
const RIM_PX := 5
const RIM_COLOR := Color(0.0, 0.0, 0.0, 0.55)

var _source: Node3D
var _mesh: MeshInstance3D
var _material: StandardMaterial3D
var _viewport: SubViewport
var _style: StyleBoxFlat
var _color := Color(0.0, 0.0, 0.0, 0.0)


## Create a layer under `origin` that mirrors `source`. `mesh` is hidden once
## the layer is live; `material` supplies the lamp colour every frame.
static func attach(
		origin: XROrigin3D,
		source: Node3D,
		mesh: MeshInstance3D,
		material: StandardMaterial3D,
		radius: float,
) -> OpenXRCompositionLayerQuad:
	if origin == null or not origin.is_inside_tree() or source == null:
		return null
	var script: GDScript = load("res://scripts/ui/composition_lamp_layer.gd")
	var layer: OpenXRCompositionLayerQuad = script.new()
	layer.name = "%sLayer" % source.name
	layer.call("_track", source, mesh, material, radius)
	origin.add_child(layer)
	return layer


func _init() -> void:
	sort_order = LayerOrder.SYSTEM_INDICATOR
	alpha_blend = true
	# Run after the owners that place the source lamp this frame.
	process_priority = 100
	_viewport = SubViewport.new()
	_viewport.name = "LampViewport"
	_viewport.size = Vector2i(VIEWPORT_PX, VIEWPORT_PX)
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	layer_viewport = _viewport
	var disc := Panel.new()
	disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	disc.position = Vector2.ZERO
	disc.size = Vector2(VIEWPORT_PX, VIEWPORT_PX)
	_style = StyleBoxFlat.new()
	_style.set_corner_radius_all(VIEWPORT_PX / 2)
	_style.corner_detail = 16
	_style.anti_aliasing = true
	_style.set_border_width_all(RIM_PX)
	_style.border_color = RIM_COLOR
	disc.add_theme_stylebox_override("panel", _style)
	_viewport.add_child(disc)
	visible = false


func _track(source: Node3D, mesh: MeshInstance3D, material: StandardMaterial3D, radius: float) -> void:
	_source = source
	_mesh = mesh
	_material = material
	var diameter := maxf(radius, 0.001) * 2.0
	quad_size = Vector2(diameter, diameter)
	if is_instance_valid(_mesh):
		_mesh.visible = false
	_sync_color()


func _process(_delta: float) -> void:
	# A lamp node already queued for deletion (BlueprintRuntime.clear) must
	# not keep its layer on screen for another frame. (From duplicate task
	# cc1327's status_lamp_layer.gd.)
	if not is_instance_valid(_source) or _source.is_queued_for_deletion():
		queue_free()
		return
	var parent := get_parent() as Node3D
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if not _source.is_inside_tree() or not _source.is_visible_in_tree() \
			or parent == null or camera == null \
			or not HandUnlockButtonScript.position_is_safe(_source.global_position):
		visible = false
		return
	var pose: Transform3D = HandUnlockButtonScript.face_head_transform(
		_source.global_position, camera.global_transform
	)
	if not HandUnlockButtonScript.transform_is_safe(pose):
		visible = false
		return
	transform = parent.global_transform.affine_inverse() * pose
	_sync_color()
	visible = true


func _sync_color() -> void:
	if _material == null or _style == null:
		return
	var color := _material.albedo_color
	if color == _color:
		return
	_color = color
	_style.bg_color = color
