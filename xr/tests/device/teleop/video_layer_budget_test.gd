extends RefCounted
## Render real video UI alongside twelve composition layers on the headset.
## The old per-decoration layers overflowed the PICO runtime on Show video.
const CASE_ID := "teleop.video_layer_budget"
const Surface := preload("res://scripts/ui/composition_viewport_ui.gd")
const Video := preload("res://addons/live_video/live_video_view.gd")
const Status := preload("res://scripts/ui/teleop_status_view.gd")


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var xr := XRServer.find_interface("OpenXR")
	var was_initialized := xr != null and xr.is_initialized()
	if not t.is_true(xr != null and (was_initialized or xr.initialize()),
			"real headset OpenXR interface initializes for layer-budget regression"):
		return
	var was_using_xr := tree.root.use_xr
	tree.root.use_xr = true
	# Let the runtime enter its visible session before allocating UI swapchains.
	await tree.create_timer(2.0).timeout
	var origin := XROrigin3D.new()
	tree.root.add_child(origin)
	var camera := XRCamera3D.new()
	origin.add_child(camera)
	camera.make_current()
	var view := Video.new()
	origin.add_child(view)
	view.initialize()
	var status := Status.new()
	origin.add_child(status)
	status.configure(camera, view)
	status.set_presentation_enabled(true)
	status.set_show_system_performance_info(true)
	status.apply_host_properties({"status_state": "ready", "status_text": "Video layer budget",
		"system_performance_text": "Host loop 72 Hz"})
	view.set_show_performance_info(true)
	view._receiving_video = true
	var decorations: Array = [view._panel_sidecar, view._performance_panel,
		status._performance_panel, view._more_button, status._status_bar]
	for panel_v: Variant in decorations:
		var panel := panel_v as CompositionViewportUI
		t.is_true(panel.layer_viewport == null,
			"%s consumes no OpenXR composition layer" % panel.name)
		t.is_true(panel._projection_mesh != null,
			"%s has a scene projection surface" % panel.name)

	# Ordinary menus retain compositor rendering and their existing priority.
	for index in range(12):
		var surface := Surface.new()
		var viewport := surface._setup_viewport_layer("BudgetPanel", Vector2i(64, 64), Vector2(0.1, 0.1), 1)
		var label := Label.new()
		label.text = str(index)
		viewport.add_child(label)
		surface.position = Vector3(float(index % 4) * 0.15 - 0.2, float(index / 4) * 0.15, -1.0)
		origin.add_child(surface)
		t.is_true(surface.layer_viewport == viewport, "ordinary menu retains its compositor viewport")

	await tree.create_timer(1.0).timeout
	var button: CompositionViewportUI = view._more_button
	var clicks: Array[bool] = []
	button.connect("pressed", func() -> void: clicks.append(true))
	for _cycle in range(8):
		view.set_show_video_panel(false)
		await tree.process_frame
		t.is_false(button.is_visible_in_tree(), "hide removes the projected video controls")
		view.set_show_video_panel(true)
		await tree.process_frame
		await RenderingServer.frame_post_draw
		await tree.create_timer(0.15).timeout
		t.is_true(button.is_visible_in_tree(), "show restores the projected video controls")
		var point := button.global_position
		var forward := button.global_basis.z.normalized()
		t.is_true(button.update_pointer_from_ray(point + forward, -forward),
			"controller ray intersects the projected More button")
		button.set_pointer_pressed(true)
		button.set_pointer_pressed(false)
	t.eq(clicks.size(), 8, "More still responds exactly once per controller click after restore")

	var viewport: SubViewport = button._viewport
	var image := viewport.get_texture().get_image()
	t.is_true(image != null and not image.is_empty(), "projected control renders on the device GPU")
	if image != null and not image.is_empty():
		t.is_true(image.get_pixel(image.get_width() / 2, image.get_height() / 2).a > 0.1,
			"projected More button contains visible UI pixels")
	button.set_viewport_width(256)
	t.is_true(button.layer_viewport == null, "resizing never reattaches a composition layer")
	t.is_true((button._projection_mesh.mesh as QuadMesh).size.is_equal_approx(button.quad_size),
		"resizing keeps the projection surface and ray bounds aligned")
	origin.free()
	tree.root.use_xr = was_using_xr
	if not was_initialized:
		xr.uninitialize()
