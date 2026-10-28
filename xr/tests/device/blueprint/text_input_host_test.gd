extends RefCounted
## text_input round trip against a live operator_xr host over the real ctrl
## transport: Blueprint in, typed string BlueprintEvent out, host-echoed
## BlueprintState back into the row. Run through
## cicd/10_blueprint_text_input.sh, which starts cicd/serve_text_input_host.py
## and pushes CONFIG_PATH.
const CASE_ID := "blueprint.text_input_host"
const Runtime := preload("res://scripts/blueprint/blueprint_runtime.gd")
const Host := preload("res://scripts/blueprint/system_menu_host.gd")
const Router := preload("res://scripts/ui/settings_interaction_router.gd")
const Editor := preload("res://tests/device/blueprint/text_input_test.gd")
const CONFIG_PATH := "/sdcard/Android/data/com.lovemoon.operator/files/text_input_host.json"
const TYPED := "hi g1"


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if not t.is_true(raw is Dictionary, "host configuration exists (run cicd/10_blueprint_text_input.sh)"):
		return
	var port := int((raw as Dictionary).get("port", 0))
	var tree := Engine.get_main_loop() as SceneTree
	var origin := XROrigin3D.new()
	tree.root.add_child(origin)
	var camera := XRCamera3D.new()
	origin.add_child(camera)
	camera.position = Vector3(0, 1.6, 0)
	var trackers: Array[XRPositionalTracker] = []
	var controllers: Array[XRController3D] = []
	for side in ["left", "right"]:
		var tracker := XRPositionalTracker.new()
		tracker.name = "operator_text_input_host_" + side
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.profile = "/interaction_profiles/bytedance/pico4s_controller"
		XRServer.add_tracker(tracker)
		var controller := XRController3D.new()
		controller.tracker = StringName(tracker.name)
		controller.pose = &"default"
		origin.add_child(controller)
		Editor._set_pose(tracker, Transform3D(Basis.IDENTITY, Vector3(-0.2 if side == "left" else 0.2, 1, -0.5)))
		trackers.append(tracker)
		controllers.append(controller)
	var remote := Runtime.new()
	origin.add_child(remote)
	remote.configure(origin, camera, controllers[0], controllers[1], null)
	var menu_host := Host.new()
	origin.add_child(menu_host)
	menu_host.configure(origin, camera, controllers[0], controllers[1], null, remote)
	menu_host.set_process(false)
	var menu: Node3D = menu_host.menu
	var ctrl := TcpHandler.new()
	origin.add_child(ctrl)
	var session := HostSession.new()
	origin.add_child(session)
	session.setup(ctrl)
	session.blueprint_received.connect(func(blueprint: Dictionary) -> void: remote.apply_blueprint(blueprint))
	session.blueprint_state_received.connect(func(state: Dictionary) -> void: remote.apply_state(state))
	var send_results: Array = []
	remote.event_emitted.connect(func(event: Dictionary) -> void:
		send_results.append(session.send_blueprint_event(event)))
	ctrl.connect_to_robot("127.0.0.1", port)
	var row_ready := func() -> bool:
		var rows: Array[Dictionary] = remote.menu_entries()
		return not rows.is_empty() and bool(rows[0]["available"])
	if not t.is_true(await _wait(tree, 20.0, row_ready), "the host Blueprint and ready state arrive over ctrl"):
		_cleanup(origin, session, trackers)
		return
	menu_host.update_context(true, false, true)
	var router := Router.new()
	origin.add_child(router)
	router.configure(origin, camera, controllers[0], controllers[1], null)
	router.controller_source_filter = func(_pointer: XRController3D) -> bool: return true
	router.set_targets([menu])
	trackers[0].set_input(&"menu_button", false)
	Editor._present(menu)
	trackers[0].set_input(&"menu_button", true)
	Editor._present(menu)
	await Editor.open_editor_by_ray(menu, router, trackers[1], controllers[1], tree)
	t.is_true(bool(menu.call("is_editing_text")), "the host text_input row opens the editor")
	for ch in TYPED:
		var label := "space" if ch == " " else ch
		await Editor.click_by_ray(menu, router, trackers[1], controllers[1], Editor.key_action(menu, label), tree)
	t.eq((menu.get("_editor_field") as LineEdit).text, TYPED, "typed text reaches the editor")
	await Editor.click_by_ray(menu, router, trackers[1], controllers[1], &"edit_submit", tree)
	t.eq(send_results, [OK], "the string BlueprintEvent is sent to the host once")
	var echoed := func() -> bool:
		var rows: Array[Dictionary] = remote.menu_entries()
		return not rows.is_empty() and str(rows[0]["value"]) == "host:" + TYPED
	t.is_true(await _wait(tree, 10.0, echoed), "the host echo returns as BlueprintState")
	t.eq(str(menu.call("_action_status_text", &"robot_0")), "Prompt\nhost:" + TYPED,
		"the row shows the host-accepted text")
	router.free()
	_cleanup(origin, session, trackers)
	t.log_line("Completed text_input host round trip on port %d" % port)


func _wait(tree: SceneTree, seconds: float, condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(condition.call()):
			return true
		await tree.process_frame
	return bool(condition.call())


func _cleanup(origin: Node, session: HostSession, trackers: Array[XRPositionalTracker]) -> void:
	session.disconnect_all()
	origin.free()
	for tracker in trackers:
		XRServer.remove_tracker(tracker)
