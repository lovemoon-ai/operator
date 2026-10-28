extends RefCounted
## The controller / palm system menu and its lamps must stack above every
## other composition-layer panel (video status bar, sidecar, prompts, ...).
## OpenXR composition layers are ordered only by sort_order, and 3D meshes
## (projection layer, sort 0) are always below them, so lamps are mirrored
## into their own top layer.

const CASE_ID := "teleop.menu_layer_order"
const LayerOrder := preload("res://scripts/ui/composition_layer_order.gd")
const LampLayerScript := preload("res://scripts/ui/composition_lamp_layer.gd")
const HandUnlockButtonScript := preload("res://scripts/ui/hand_unlock_button.gd")
const SystemMenuViewScript := preload("res://scripts/ui/system_menu_view.gd")
const HandControlIndicatorScript := preload("res://scripts/ui/hand_control_indicator.gd")
const RuntimeScript := preload("res://scripts/blueprint/blueprint_runtime.gd")
const SystemMenuBlueprintScript := preload("res://scripts/blueprint/system_menu_blueprint.gd")
const CONTENT_PANELS := [
	"res://scripts/ui/video_status_bar.gd",
	"res://scripts/ui/video_panel_sidecar.gd",
	"res://scripts/ui/video_panel_more_button.gd",
	"res://scripts/ui/video_performance_panel.gd",
	"res://scripts/ui/settings_launcher_button.gd",
	"res://scripts/ui/view_locked_status_popup.gd",
	"res://scripts/ui/host_capture_prompt.gd",
]


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	t.is_true(LayerOrder.SYSTEM_INDICATOR > LayerOrder.SYSTEM_MENU, "lamps stack above the menu they belong to")
	for path in CONTENT_PANELS:
		var panel: OpenXRCompositionLayer = (load(path) as GDScript).new()
		t.is_true(panel.sort_order < LayerOrder.SYSTEM_MENU, "%s stays below the system menu" % path.get_file())
		t.is_true(
			int(panel.call("get_interaction_priority")) < LayerOrder.SYSTEM_MENU_INTERACTION_PRIORITY,
			"%s does not steal rays from the system menu" % path.get_file(),
		)
		panel.free()

	var palm: OpenXRCompositionLayer = HandUnlockButtonScript.new()
	t.eq(palm.sort_order, LayerOrder.SYSTEM_MENU, "palm menu uses the system-menu layer")
	palm.free()

	var tree := Engine.get_main_loop() as SceneTree
	var origin := XROrigin3D.new()
	tree.root.add_child(origin)
	var menu: OpenXRCompositionLayer = SystemMenuViewScript.new()
	origin.add_child(menu)
	t.eq(menu.sort_order, LayerOrder.SYSTEM_MENU, "controller menu uses the system-menu layer")
	t.eq(
		int(menu.call("get_interaction_priority")),
		LayerOrder.SYSTEM_MENU_INTERACTION_PRIORITY,
		"controller menu wins ray routing where it overlaps other panels",
	)

	var source := Node3D.new()
	source.name = "Lamp"
	origin.add_child(source)
	var mesh := MeshInstance3D.new()
	source.add_child(mesh)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.1, 0.8, 0.4, 1.0)
	var layer: OpenXRCompositionLayerQuad = LampLayerScript.attach(origin, source, mesh, material, 0.008)
	t.is_true(layer != null and layer.get_parent() == origin, "lamp layer is a direct child of the XR origin")
	if layer != null:
		t.eq(layer.sort_order, LayerOrder.SYSTEM_INDICATOR, "lamp layer sorts above the menu")
		t.is_true(layer.quad_size.is_equal_approx(Vector2(0.016, 0.016)), "lamp layer matches the lamp diameter")
		t.is_false(mesh.visible, "the covered projection-layer mesh is hidden once mirrored")
	t.is_true(LampLayerScript.attach(null, source, mesh, material, 0.008) == null, "no origin means no layer")

	var indicator: Node3D = HandControlIndicatorScript.new()
	origin.add_child(indicator)
	indicator.call("update_state", Vector3(0.1, 1.0, -0.3), true, false, true)
	var indicator_layer: Variant = indicator.get("_layer")
	t.is_true(is_instance_valid(indicator_layer), "wrist lamp is mirrored into a composition layer")
	if is_instance_valid(indicator_layer):
		t.eq((indicator_layer as OpenXRCompositionLayer).sort_order, LayerOrder.SYSTEM_INDICATOR,
			"wrist lamp layer sorts above the menu")

	var camera := XRCamera3D.new()
	origin.add_child(camera)
	var left := XRController3D.new()
	left.tracker = &"left_hand"
	var right := XRController3D.new()
	right.tracker = &"right_hand"
	origin.add_child(left)
	origin.add_child(right)
	var runtime: Node3D = RuntimeScript.new()
	origin.add_child(runtime)
	runtime.call("configure", origin, camera, left, right, null)
	runtime.call("apply_blueprint", SystemMenuBlueprintScript.definition())
	var lamp_entry: Dictionary = (runtime.get("_components") as Dictionary).get("left_lamp", {})
	runtime.call("_update_lamp", lamp_entry)
	t.is_true(is_instance_valid(lamp_entry.get("layer")), "system menu status lamp is mirrored into a composition layer")
	if is_instance_valid(lamp_entry.get("layer")):
		t.eq((lamp_entry["layer"] as OpenXRCompositionLayer).sort_order, LayerOrder.SYSTEM_INDICATOR,
			"system menu lamp sorts above the menu")

	origin.free()
