extends RefCounted
## Blueprint text_input on the real headset runtime: a system-menu row opens
## the in-panel editor; ray and index-touch type on the shared virtual
## keyboard; Submit emits one string BlueprintEvent; Cancel, empty text and a
## withdrawn row emit nothing.
const CASE_ID := "blueprint.text_input"
const Runtime := preload("res://scripts/blueprint/blueprint_runtime.gd")
const Host := preload("res://scripts/blueprint/system_menu_host.gd")
const Router := preload("res://scripts/ui/settings_interaction_router.gd")
const BLUEPRINT_ID := "device.text_input"


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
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
		tracker.name = "operator_text_input_test_" + side
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.profile = "/interaction_profiles/bytedance/pico4s_controller"
		XRServer.add_tracker(tracker)
		var controller := XRController3D.new()
		controller.tracker = StringName(tracker.name)
		controller.pose = &"default"
		origin.add_child(controller)
		_set_pose(tracker, Transform3D(Basis.IDENTITY, Vector3(-0.2 if side == "left" else 0.2, 1, -0.5)))
		trackers.append(tracker)
		controllers.append(controller)
	var remote := Runtime.new()
	origin.add_child(remote)
	remote.configure(origin, camera, controllers[0], controllers[1], null)
	var host := Host.new()
	origin.add_child(host)
	host.configure(origin, camera, controllers[0], controllers[1], null, remote)
	host.set_process(false)
	var menu: Node3D = host.menu
	var events: Array = []
	remote.event_emitted.connect(func(event: Dictionary) -> void: events.append(event))
	host.update_context(true, false, true)
	t.is_true(remote.apply_blueprint(definition()), "a text_input Blueprint is accepted")
	apply_ready_state(remote, 1, "")
	var router := Router.new()
	origin.add_child(router)
	router.configure(origin, camera, controllers[0], controllers[1], null)
	router.controller_source_filter = func(_pointer: XRController3D) -> bool: return true
	router.set_targets([menu])
	trackers[0].set_input(&"menu_button", false)
	_present(menu)
	trackers[0].set_input(&"menu_button", true)
	_present(menu)
	t.is_true(menu.visible, "left Menu opens the system panel")
	t.eq(str(menu.call("_action_status_text", &"robot_0")), "Prompt\nType a prompt",
		"an empty text row shows its title and placeholder")

	# Ray: open the editor, type, submit.
	await open_editor_by_ray(menu, router, trackers[1], controllers[1], tree)
	t.is_true(bool(menu.call("is_editing_text")), "ray click on a text row opens the editor")
	t.eq(events.size(), 0, "opening the editor emits nothing")
	var keyboard: VirtualKeyboardBar = menu.get("_editor_keyboard")
	t.is_true(keyboard != null and keyboard.is_visible_in_tree(), "the virtual keyboard shows with the editor")
	for label in ["h", "i", "space", "5", "?"]:
		await click_by_ray(menu, router, trackers[1], controllers[1], key_action(menu, label), tree)
	var field: LineEdit = menu.get("_editor_field")
	t.eq(field.text, "hi 5?", "ray key presses type into the editor")
	await click_by_ray(menu, router, trackers[1], controllers[1], &"edit_submit", tree)
	t.is_false(bool(menu.call("is_editing_text")), "Submit returns to the menu rows")
	if t.eq(events.size(), 1, "Submit emits exactly one event"):
		var event: Dictionary = events[0]
		t.eq(event.get("component_id"), "prompt", "the event identifies the text_input")
		t.eq(event.get("action"), "prompt.submit", "the event carries the declared action")
		t.eq(event.get("value"), "hi 5?", "the event value is the typed string")
		t.eq(event.get("blueprint_id"), BLUEPRINT_ID, "the event targets the robot Blueprint")
	apply_ready_state(remote, 2, "hi 5?")
	t.eq(str(menu.call("_action_status_text", &"robot_0")), "Prompt\nhi 5?",
		"the row shows the host-echoed text")

	# Empty and whitespace-only submissions never leave the headset; Cancel discards.
	await open_editor_by_ray(menu, router, trackers[1], controllers[1], tree)
	await click_by_ray(menu, router, trackers[1], controllers[1], &"edit_submit", tree)
	t.is_true(bool(menu.call("is_editing_text")), "an empty Submit keeps the editor open")
	await click_by_ray(menu, router, trackers[1], controllers[1], key_action(menu, "space"), tree)
	await click_by_ray(menu, router, trackers[1], controllers[1], &"edit_submit", tree)
	t.eq(events.size(), 1, "whitespace-only text emits nothing")
	await click_by_ray(menu, router, trackers[1], controllers[1], key_action(menu, "a"), tree)
	await click_by_ray(menu, router, trackers[1], controllers[1], &"edit_cancel", tree)
	t.is_false(bool(menu.call("is_editing_text")), "Cancel returns to the menu rows")
	t.eq(events.size(), 1, "Cancel emits nothing")

	# Host state keeps flowing while typing; a disabled row closes the editor.
	await open_editor_by_ray(menu, router, trackers[1], controllers[1], tree)
	await click_by_ray(menu, router, trackers[1], controllers[1], key_action(menu, "b"), tree)
	apply_ready_state(remote, 3, "echo")
	t.is_true(bool(menu.call("is_editing_text")), "a host echo does not interrupt typing")
	t.eq((menu.get("_editor_field") as LineEdit).text, "b", "the draft survives host state updates")
	remote.apply_state({"schema": BlueprintContract.STATE_SCHEMA, "blueprint_id": BLUEPRINT_ID,
		"blueprint_revision": 1, "sequence": 4, "timestamp_ns": 4, "values": {"ready": false}})
	t.is_false(bool(menu.call("is_editing_text")), "disabling the row closes its editor")
	apply_ready_state(remote, 5, "echo")

	# Index touch uses the same editor on the palm-sized quad.
	var palm := {"tracked": true, "facing": 1.0, "openness": 1.0, "anchor_position": Vector3(-0.2, 1, -0.5)}
	for _frame in range(12):
		menu.call("update_presentation", "hands", true, palm, camera.transform, null, 0.02)
	t.is_true(menu.visible, "palm pose opens the same panel")
	touch(menu, palm, camera, &"robot_0")
	t.is_true(bool(menu.call("is_editing_text")), "index touch opens the editor")
	await tree.process_frame
	for label in ["o", "k"]:
		touch(menu, palm, camera, key_action(menu, label))
		await tree.process_frame
	t.eq((menu.get("_editor_field") as LineEdit).text, "ok", "index touch types into the editor")
	touch(menu, palm, camera, &"edit_submit")
	if t.eq(events.size(), 2, "touch Submit emits one more event"):
		t.eq((events[1] as Dictionary).get("value"), "ok", "the touch event carries the typed string")

	# Disconnect while editing: the row's token dies with the source runtime.
	touch(menu, palm, camera, &"robot_0")
	t.is_true(bool(menu.call("is_editing_text")), "the editor reopens")
	remote.clear()
	host.update_context(false, false, true)
	t.is_false(bool(menu.call("is_editing_text")), "disconnect closes the editor")
	t.eq(events.size(), 2, "disconnect emits nothing")
	host.free()
	remote.free()
	router.free()
	origin.free()
	for tracker in trackers:
		XRServer.remove_tracker(tracker)
	t.log_line("Completed text_input editor ray, touch, submit, cancel, empty and lifecycle checks")


static func definition() -> Dictionary:
	return {"schema": BlueprintContract.BLUEPRINT_SCHEMA, "blueprint_id": BLUEPRINT_ID, "revision": 1,
		"components": [{"id": "prompt", "type": "text_input",
			"properties": {"title": "Prompt", "action": "prompt.submit", "placeholder": "Type a prompt",
				"max_length": 40},
			"bindings": {"value": "prompt", "available": "ready"}}]}


static func apply_ready_state(runtime: Node, sequence: int, prompt: String) -> void:
	runtime.apply_state({"schema": BlueprintContract.STATE_SCHEMA, "blueprint_id": BLUEPRINT_ID,
		"blueprint_revision": 1, "sequence": sequence, "timestamp_ns": sequence,
		"values": {"prompt": prompt, "ready": true}})


static func key_action(menu: Node, label: String) -> StringName:
	var controls: Dictionary = menu.get("_editor_controls")
	for action_v: Variant in controls:
		var control: Variant = controls[action_v]
		if control is Button and (control as Button).text == label:
			return StringName(action_v)
	return &""


static func open_editor_by_ray(menu: Node3D, router: Node, tracker: XRPositionalTracker,
		controller: XRController3D, tree: SceneTree) -> void:
	await click_by_ray(menu, router, tracker, controller, &"robot_0", tree)
	# Keyboard keys are container-laid-out; let the layout settle once.
	await tree.process_frame
	_present(menu)


static func click_by_ray(menu: Node3D, router: Node, tracker: XRPositionalTracker,
		controller: XRController3D, action: StringName, tree: SceneTree) -> void:
	_present(menu)
	await tree.create_timer(0.32).timeout
	_aim(tracker, menu, action)
	router.call("_on_controller_button_pressed", &"trigger_click", controller)
	router.call("_on_controller_button_released", &"trigger_click", controller)
	# Key presses reach the LineEdit through a deferred push_input.
	await tree.process_frame


static func touch(menu: Node3D, palm: Dictionary, camera: XRCamera3D, action: StringName) -> void:
	menu.call("update_presentation", "hands", true, palm, camera.transform, null, 0.02)
	var point := _slot_local(menu, action)
	for depth in [0.04, 0.003]:
		var tip := menu.transform * (point + Vector3(0, 0, depth))
		menu.call("update_presentation", "hands", true, palm, camera.transform, tip, 0.02)


static func _present(menu: Node) -> void:
	menu.call("update_presentation", "controllers", true, {}, Transform3D.IDENTITY, null, 0.02)


static func _slot_local(menu: Node3D, slot: StringName) -> Vector3:
	var rects: Dictionary = menu.get("_action_rects")
	var rect: Rect2 = rects[slot]
	var size: Vector2i = menu.get("_viewport_size")
	var quad: Vector2 = menu.get("quad_size")
	return Vector3((rect.get_center().x / size.x - 0.5) * quad.x, (0.5 - rect.get_center().y / size.y) * quad.y, 0)


static func _aim(tracker: XRPositionalTracker, menu: Node3D, slot: StringName) -> void:
	var point := menu.global_transform * _slot_local(menu, slot)
	_set_pose(tracker, Transform3D(menu.global_basis, point + menu.global_basis.z * 0.4))


static func _set_pose(tracker: XRPositionalTracker, pose: Transform3D) -> void:
	tracker.set_pose(&"default", pose, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
