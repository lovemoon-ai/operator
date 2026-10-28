extends RefCounted
## Scripted regression on the target device's real renderer, Blueprint runtime
## and Teleop adapter. Network/video/physical-input acceptance is separate.
const CASE_ID := "teleop.status_without_video"
const StatusView := preload("res://scripts/ui/teleop_status_view.gd")
const VideoView := preload("res://addons/live_video/live_video_view.gd")
const Runtime := preload("res://scripts/blueprint/blueprint_runtime.gd")
const Controller := preload("res://scripts/app/modes/teleop_controller.gd")


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var origin := XROrigin3D.new()
	tree.root.add_child(origin)
	var camera := XRCamera3D.new()
	origin.add_child(camera)
	var video := VideoView.new()
	origin.add_child(video)
	var status := StatusView.new()
	origin.add_child(status)
	status.configure(camera, video)
	status.set_presentation_enabled(true)
	status.set_show_system_performance_info(true)
	var runtime := Runtime.new()
	origin.add_child(runtime)
	runtime.configure(origin, camera, null, null, null, ["video_panel"])
	var adapter := Controller.new()
	adapter._robot_view = video
	adapter._teleop_status = status
	adapter._blueprint_runtime = runtime
	runtime.external_view_changed.connect(adapter._on_blueprint_external_view_changed)
	t.is_true(runtime.apply_blueprint(_definition("device.status")), "existing bindings declare status with no video source")
	runtime.set_user_visibility_override("video", null)
	t.is_false(status.visible, "a declaration without valid host values has no empty status shell")
	_state(runtime, "device.status", 1, false, "recording", "REC 00:01", "Control loop 72 Hz", t)
	await tree.process_frame
	_assert_state(status, "recording", "REC 00:01", "Control loop 72 Hz", t)
	t.is_true(status.is_visible_in_tree(), "host status is visible before video initialization or any first frame")
	t.is_false(video.visible, "status does not unhide the blue video placeholder")
	t.is_false(video._initialized, "status does not initialize the video renderer")
	t.is_true(video._video_decoder == null, "status does not create a decoder")
	t.eq(video._configured_width, 0, "status does not configure a video feed")
	t.eq(status.get_child_count(), 2, "one status and one host-performance component exist")
	t.is_false(video.is_ancestor_of(status), "status does not inherit video visibility")
	var compact_position := camera.global_transform.affine_inverse() * status._status_bar.global_position
	t.is_true(compact_position.y < -0.6 and compact_position.z < -1.9, "compact strip sits below the main view")
	t.is_true(status._status_bar.quad_size.x < 2.0, "compact strip is narrower than the video")
	await _capture(status, "no_video", tree, t)

	var compact_viewport: SubViewport = status._status_bar.get("_viewport")
	t.is_true(compact_viewport.size.x <= 768, "short status no longer reserves full video width")
	t.is_true(status._status_bar.quad_size.x < 1.0, "short recording card fits within one metre at two metre distance")
	_assert_surface_bounds(status, t)
	var old_size := compact_viewport.size
	status._status_bar.set_status("recording", "REC 00:02")
	t.eq(compact_viewport.size, old_size, "timer ticks reuse the same quantized swapchain size")
	var long_message := "Recording writer cannot save the current episode. Check the host storage connection before retrying. 主机存储连接异常，请检查后重试。"
	status._status_bar.set_status("error", long_message)
	await tree.process_frame
	await tree.process_frame
	t.eq(compact_viewport.size.x, 768, "long messages have a bounded card width")
	_assert_surface_bounds(status, t)
	t.is_true(compact_viewport.size.y > 72, "long messages gain height for wrapping")
	t.is_true(status._status_bar._label.get_line_count() > 1, "long mixed-language text actually wraps")
	t.is_true(status._status_bar._label.size.y >= status._status_bar._label.get_minimum_size().y, "wrapped error text is not clipped vertically")
	t.is_true(is_equal_approx(status._status_bar.quad_size.x / compact_viewport.size.x, 0.0015), "resizing preserves the physical text scale")
	await _capture(status, "long_message", tree, t)
	status._status_bar.set_status("recording", "REC 00:01")
	t.eq(compact_viewport.size, old_size, "a short status shrinks again after a long message")
	t.log_line("compact status viewport=%s quad=%s host viewport=%s" % [
		compact_viewport.size, status._status_bar.quad_size, status._performance_panel.get("_viewport").size])


	# A requested picture still has no first frame. State updates remain live.
	_state(runtime, "device.status", 2, true, "finishing", "REC 00:02", "Control loop 68 Hz", t)
	await tree.process_frame
	t.is_false(video.visible, "first-frame wait keeps the picture hidden")
	_assert_state(status, "finishing", "REC 00:02", "Control loop 68 Hz", t)
	video.initialize()
	# Feed a rendered RGBA image through the production presentation entrypoint.
	# This tests placement only, not a real decoder/transport.
	var image := Image.create(64, 36, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.4, 0.2))
	video.update_video_texture(image)
	await tree.process_frame
	await tree.process_frame
	t.is_true(video.visible, "a presented image activates the video layout")
	t.is_true(status._status_bar.quad_size.is_equal_approx(Vector2(3.2, 0.23)), "visible video restores the existing status size")
	_assert_surface_bounds(status, t)
	var layout := video.get_status_layout()
	t.is_true(status._status_bar.global_transform.is_equal_approx(layout["status_transform"]), "status attaches to the visible video")
	await tree.create_timer(2.2).timeout
	video._set_performance_metrics()
	var diagnostics: Label = video._performance_panel.get("_performance_label")
	t.eq(diagnostics.text, video.tr("UI_VIDEO_PERFORMANCE_NO_DATA"), "a frozen video picture cannot present cached latency as current")
	_assert_state(status, "finishing", "REC 00:02", "Control loop 68 Hz", t)
	var bar_identity := status._status_bar.get_instance_id()
	var performance_identity := status._performance_panel.get_instance_id()
	runtime.set_user_visibility_override("video", false)
	_state(runtime, "device.status", 3, true, "finished", "Saved episode", "Control loop 74 Hz", t)
	await tree.process_frame
	t.is_false(video.visible, "Minimize override withstands a host visible=true update")
	_assert_state(status, "finished", "Saved episode", "Control loop 74 Hz", t)
	await _capture(status, "minimized", tree, t)
	runtime.set_user_visibility_override("video", null)
	await tree.process_frame
	await tree.process_frame
	t.is_true(video.visible, "reopening restores host-requested picture visibility")
	t.eq(status._status_bar.get_instance_id(), bar_identity, "layout switching reuses the status component")
	t.eq(status._performance_panel.get_instance_id(), performance_identity, "layout switching reuses the host-performance component")
	_assert_state(status, "finished", "Saved episode", "Control loop 74 Hz", t)

	runtime.set_suspended(true)
	_state(runtime, "device.status", 4, true, "error", "Host writer error", "Control loop 61 Hz", t)
	await tree.process_frame
	t.is_false(video.visible, "suspension hides the picture")
	_assert_state(status, "error", "Host writer error", "Control loop 61 Hz", t)
	runtime.set_suspended(false)
	video.clear_video_stream()
	await tree.process_frame
	t.is_false(video.visible, "video cleanup hides the picture")
	_assert_state(status, "error", "Host writer error", "Control loop 61 Hz", t)
	status.set_show_system_performance_info(false)
	t.is_false(status._performance_panel.visible, "system-performance toggle works without video")
	t.is_true(status._status_bar.visible, "performance toggle preserves business status")
	status.set_show_system_performance_info(true)
	t.is_true(status._performance_panel.visible, "system-performance toggle restores valid host data")
	for panel in [status._status_bar, status._performance_panel]:
		t.is_false(panel.is_interaction_target_visible(), "status cannot win controller or hand ray targeting")
		t.is_false(panel.captures_teleop_input(), "status cannot capture teleop controls")
	await _capture(status, "error_no_video", tree, t)

	runtime.clear()
	t.eq(status._status_state, "", "clear invalidates recording state")
	t.eq(status._performance_text, "", "clear invalidates host FPS")
	t.is_false(status._performance_panel.visible, "clear cannot leave cached performance visible")
	t.eq(status._local_notice, status.tr("UI_UNKNOWN"), "clear explicitly marks previous host status unknown")
	status.invalidate(status.tr("UI_DISCONNECTED"))
	t.eq(status._local_notice, status.tr("UI_DISCONNECTED"), "disconnect uses local connection truth")
	await _capture(status, "disconnected", tree, t)
	t.is_true(runtime.apply_blueprint(_definition("device.status.next")), "host replacement creates a fresh declaration")
	t.is_false(status.visible, "a new host has no status until it sends valid values")
	t.is_false(runtime.apply_state(_snapshot("device.status", 5, false, "recording", "OLD", "999 Hz")), "old-session snapshot cannot resurrect prior data")
	_state(runtime, "device.status.next", 1, false, "recording", "NEW host", "Control loop 50 Hz", t)
	_assert_state(status, "recording", "NEW host", "Control loop 50 Hz", t)
	var empty := _snapshot("device.status.next", 2, false, "", "", "")
	empty["values"].erase("perf")
	t.is_true(runtime.apply_state(empty), "missing optional performance binding is accepted")
	t.is_false(status.visible, "empty/missing values remove the shell and old FPS")
	_state(runtime, "device.status.next", 3, false, "recording", "", "", t)
	t.is_true(status._status_bar.visible, "a valid state alone remains visible")
	t.is_false(status._performance_panel.visible, "no performance text means no empty performance panel")
	status.clear()
	t.is_false(status.visible, "leaving host scope removes local notices and all status")
	adapter.free()
	origin.free()
	await tree.process_frame
	t.log_line("Scripted renderer/runtime checks complete; real network and physical-input acceptance remains separate.")


func _assert_surface_bounds(status: TeleopStatusView, t: OperatorTestAssertions) -> void:
	for panel in [status._status_bar, status._performance_panel]:
		t.is_true(panel.layer_viewport == null, "status retains the projection surface without allocating an XR layer")
		if t.is_true(panel._projection_mesh != null, "status has a visible projection surface"):
			t.is_true((panel._projection_mesh.mesh as QuadMesh).size.is_equal_approx(panel.quad_size),
				"actual rendered status size follows compact and attached bounds")


func _definition(id: String) -> Dictionary:
	return {"schema": BlueprintContract.BLUEPRINT_SCHEMA, "blueprint_id": id, "revision": 1,
		"components": [{"id": "video", "type": "video_panel",
			"bindings": {"visible": "show", "status_state": "state", "status_text": "message",
				"system_performance_text": "perf"}}]}


func _snapshot(id: String, sequence: int, show: bool, state: String, message: String, perf: String) -> Dictionary:
	return {"schema": BlueprintContract.STATE_SCHEMA, "blueprint_id": id, "blueprint_revision": 1,
		"sequence": sequence, "timestamp_ns": sequence,
		"values": {"show": show, "state": state, "message": message, "perf": perf}}


func _state(runtime: BlueprintRuntime, id: String, sequence: int, show: bool, state: String, message: String, perf: String, t: OperatorTestAssertions) -> void:
	t.is_true(runtime.apply_state(_snapshot(id, sequence, show, state, message, perf)), "host snapshot %s/%d is accepted" % [id, sequence])


func _assert_state(status: TeleopStatusView, state: String, message: String, perf: String, t: OperatorTestAssertions) -> void:
	t.eq(status._status_state, state, "recording/business state stays current")
	t.eq(status._status_text, message, "business text stays current")
	t.eq(status._performance_text, perf, "performance keeps host control data independently of video")
	t.is_true(status._status_bar.is_visible_in_tree(), "valid status stays visible")
	t.is_true(status._performance_panel.is_visible_in_tree(), "enabled valid host performance stays visible")
	t.log_line("status=%s text=%s host_performance=%s" % [state, message, perf])


func _capture(status: TeleopStatusView, name: String, tree: SceneTree, t: OperatorTestAssertions) -> void:
	# Composition-layer readback can be blank. Capture the same real Controls
	# through an ordinary on-device viewport, like controller_menu_test.
	var preview := SubViewport.new()
	var capture_size := Vector2i(320, 0)
	for surface in [status._status_bar, status._performance_panel]:
		if surface.visible:
			var source: SubViewport = surface.get("_viewport")
			capture_size.x = maxi(capture_size.x, source.size.x)
			capture_size.y += source.size.y + 12
	preview.size = capture_size
	preview.transparent_bg = true
	preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var top := 0.0
	for surface in [status._status_bar, status._performance_panel]:
		if not surface.visible:
			continue
		var source: SubViewport = surface.get("_viewport")
		for child in source.get_children():
			if child is PanelContainer:
				var panel := child.duplicate() as PanelContainer
				preview.add_child(panel)
				panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
				panel.position = Vector2((capture_size.x - source.size.x) * 0.5, top)
				panel.size = Vector2(source.size)
				top += source.size.y + 12.0
	var frame_seen := [false]
	var on_draw := func() -> void: frame_seen[0] = true
	RenderingServer.frame_post_draw.connect(on_draw, CONNECT_ONE_SHOT)
	print("[TeleopStatusCapture] begin=%s frames=%d" % [name, Engine.get_frames_drawn()])
	tree.root.add_child(preview)
	var deadline := Time.get_ticks_msec() + 5000
	while not frame_seen[0] and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	if RenderingServer.frame_post_draw.is_connected(on_draw):
		RenderingServer.frame_post_draw.disconnect(on_draw)
	if not t.is_true(frame_seen[0], "device render frame is available for status capture"):
		print("[TeleopStatusCapture] no-render-frame=%s frames=%d" % [name, Engine.get_frames_drawn()])
		preview.free()
		return
	print("[TeleopStatusCapture] readback=%s" % name)
	var picture := preview.get_texture().get_image()
	print("[TeleopStatusCapture] readback-done=%s" % name)
	if t.is_true(picture != null and not picture.is_empty(), "status renders on the target device GPU"):
		var foreground := 0
		for y in range(0, picture.get_height(), 4):
			for x in range(0, picture.get_width(), 4):
				var pixel := picture.get_pixel(x, y)
				if pixel.a > 0.1 and maxf(pixel.r, maxf(pixel.g, pixel.b)) > 0.25:
					foreground += 1
		t.is_true(foreground > 100, "status screenshot contains rendered text")
		var directory := "/sdcard/Android/data/com.lovemoon.operator/files/test_results"
		DirAccess.make_dir_recursive_absolute(directory)
		t.eq(picture.save_png(directory.path_join("status_%s.png" % name)), OK, "status image saved")
	preview.free()
