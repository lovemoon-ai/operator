extends RefCounted
## A robot menu_select row opens the world-space choose-one dialog, and the
## dialog's real Buttons take right-controller ray clicks through the shared
## router (no OptionButton popup involved).
const CASE_ID := "blueprint.menu_select"
const Runtime := preload("res://scripts/blueprint/blueprint_runtime.gd")
const Host := preload("res://scripts/blueprint/system_menu_host.gd")
const Router := preload("res://scripts/ui/settings_interaction_router.gd")
const BLUEPRINT_ID := "device.menu_select"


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
		tracker.name = "operator_menu_select_test_" + side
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
	var dialog: Node3D = host.select_dialog
	var events: Array = []
	remote.event_emitted.connect(func(event: Dictionary) -> void: events.append(event))
	host.update_context(true, false, true)
	t.is_true(remote.apply_blueprint(_definition()), "a menu_select Blueprint is accepted")
	_state(remote, 1, ["Pick cup", "Open drawer"], "", true)
	var groups: Dictionary = menu.get("_groups")
	t.eq(groups["robot"].size(), 1, "the choose-one row joins the robot section")
	t.eq(str(menu.call("_action_status_text", &"robot_0")), "Task\nNot set", "the row shows title and empty_text")
	var router := Router.new()
	origin.add_child(router)
	router.configure(origin, camera, controllers[0], controllers[1], null)
	router.controller_source_filter = func(_pointer: XRController3D) -> bool: return true
	router.set_targets([dialog, menu])
	_toggle(trackers[0], menu)
	t.is_true(menu.visible, "left Menu opens the system menu")
	# The new row locks its slot briefly (relayout protection); wait it out.
	await tree.create_timer(0.35).timeout
	_click(trackers[1], controllers[1], router, menu, _menu_rect(menu, &"robot_0"))
	t.eq(events.size(), 0, "opening the dialog sends nothing to the robot")
	t.is_true(bool(dialog.call("is_open")), "clicking the row opens the dialog")
	t.is_false(menu.visible, "the system menu steps aside for the dialog")
	var offset := dialog.global_position - camera.global_position
	t.is_true(offset.dot(-camera.global_basis.z) > 0.3, "the dialog opens in front of the user")
	await tree.process_frame
	_click(trackers[1], controllers[1], router, dialog, _button_rect(dialog, 1))
	t.eq(dialog.call("selected"), "Open drawer", "a ray click selects an option in the dialog")
	_click(trackers[1], controllers[1], router, dialog, (dialog.get("_confirm") as Button).get_rect())
	t.eq(events.size(), 1, "a ray click on Confirm sends one event")
	if not events.is_empty():
		t.eq(events[0]["component_id"], "task", "the event identifies the menu_select row")
		t.eq(events[0]["action"], "task.select", "the event uses the robot action")
		t.eq(events[0]["value"], "Open drawer", "the event carries the chosen option")
	t.is_false(bool(dialog.call("is_open")), "Confirm closes the dialog")

	_open(host, remote)
	t.is_true(bool(dialog.call("is_open")), "the row reopens the dialog")
	await tree.process_frame
	_click(trackers[1], controllers[1], router, dialog, (dialog.get("_cancel") as Button).get_rect())
	t.is_false(bool(dialog.call("is_open")), "Cancel closes the dialog")
	t.eq(events.size(), 1, "Cancel sends nothing")

	_open(host, remote)
	dialog.call("_on_option_pressed", 0)
	_state(remote, 2, ["Wipe table", "Pick cup"], "", true)
	t.is_true(bool(dialog.call("is_open")), "an options update keeps the dialog open")
	t.eq(dialog.call("selected"), "Pick cup", "an options update keeps a still-offered selection")
	_state(remote, 3, ["Wipe table", "Pick cup"], "", false)
	t.is_false(bool(dialog.call("is_open")), "available=false closes the dialog")
	_state(remote, 4, ["Wipe table"], "", true)
	_open(host, remote)
	remote.apply_blueprint(_definition())
	t.is_false(bool(dialog.call("is_open")), "a Blueprint replacement closes the dialog")
	_state(remote, 1, ["Wipe table"], "", true)
	_open(host, remote)
	var empty := _definition()
	empty["components"] = []
	remote.apply_blueprint(empty)
	t.is_false(bool(dialog.call("is_open")), "removing the row closes the dialog")
	remote.apply_blueprint(_definition())
	_state(remote, 1, ["Wipe table"], "", true)
	_open(host, remote)
	host.update_context(false, false, true)
	t.is_false(bool(dialog.call("is_open")), "disconnect closes the dialog")
	t.eq(events.size(), 1, "no lifecycle path sends an event")
	await _check_live_updates_and_empty_option(host, remote, dialog, router, trackers[1], controllers[1], events, t)
	host.free()
	remote.free()
	router.free()
	origin.free()
	for tracker in trackers:
		XRServer.remove_tracker(tracker)
	t.log_line("Completed menu_select row, ray dialog, confirm/cancel and lifecycle checks")


func _check_live_updates_and_empty_option(host: Node, remote: Node, dialog: Node3D,
		router: Node, tracker: XRPositionalTracker, controller: XRController3D,
		events: Array, t: OperatorTestAssertions) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	host.call("update_context", true, false, true)
	_state(remote, 2, ["Pick cup", "Open drawer"], "Pick cup", true)
	_open(host, remote)
	await tree.process_frame
	var before := events.size()
	_press(tracker, controller, router, dialog, _button_rect(dialog, 0))
	_state(remote, 3, ["Open drawer", "Pick cup"], "Pick cup", true)
	router.call("_on_controller_button_released", &"trigger_click", controller)
	t.eq(dialog.call("selected"), "Pick cup", "an option reorder cancels a held option press")
	t.eq(events.size(), before, "an options update sends no event")

	var confirm := dialog.get("_confirm") as Button
	_press(tracker, controller, router, dialog, confirm.get_rect())
	_state(remote, 4, ["Open drawer"], "Open drawer", true)
	router.call("_on_controller_button_released", &"trigger_click", controller)
	t.eq(dialog.call("selected"), "Open drawer", "a withdrawn choice falls back to the offered current value")
	t.eq(events.size(), before, "a held Confirm cannot confirm a replacement choice")
	t.is_true(bool(dialog.call("is_open")), "a cancelled Confirm leaves the dialog open")

	# Unchanged choices must still confirm while other bound state updates.
	_press(tracker, controller, router, dialog, confirm.get_rect())
	_state(remote, 5, ["Open drawer"], "unoffered", true)
	router.call("_on_controller_button_released", &"trigger_click", controller)
	t.eq(events.size(), before + 1, "an unchanged offered choice survives a current-value update during Confirm")
	if events.size() == before + 1:
		t.eq(events.back()["value"], "Open drawer", "the fresh Confirm emits the reviewed choice")

	_state(remote, 6, ["", "Pick cup"], "Pick cup", true)
	_open(host, remote)
	await tree.process_frame
	_click(tracker, controller, router, dialog, _button_rect(dialog, 0))
	t.eq(dialog.call("selected"), "", "a ray click selects the empty-string option")
	t.is_false(confirm.disabled, "an empty-string option enables Confirm")
	_state(remote, 7, ["", "Open drawer"], "Open drawer", true)
	t.eq(dialog.call("selected"), "", "an empty-string selection survives an options update")
	_click(tracker, controller, router, dialog, confirm.get_rect())
	t.eq(events.size(), before + 2, "a ray Confirm emits the empty-string option")
	if events.size() == before + 2:
		t.eq(events.back()["value"], "", "the event preserves the empty-string value")
	t.is_false(bool(dialog.call("is_open")), "confirming the empty-string option closes the dialog")


func _definition() -> Dictionary:
	return {"schema": BlueprintContract.BLUEPRINT_SCHEMA, "blueprint_id": BLUEPRINT_ID, "revision": 1,
		"components": [{"id": "task", "type": "menu_select",
			"properties": {"title": "Task", "action": "task.select", "dialog_title": "Choose a task"},
			"bindings": {"options": "task.options", "value": "task.current", "available": "task.ready"}}]}


func _state(runtime: Node, sequence: int, options: Array, value: String, ready: bool) -> void:
	runtime.call("apply_state", {"schema": BlueprintContract.STATE_SCHEMA, "blueprint_id": BLUEPRINT_ID,
		"blueprint_revision": 1, "sequence": sequence, "timestamp_ns": sequence,
		"values": {"task.options": options, "task.current": value, "task.ready": ready}})


func _open(host: Node, runtime: Node) -> void:
	var row: Dictionary = (runtime.call("menu_entries") as Array)[0]
	row["owner"] = "robot"
	host.call("_on_menu_item", row)


func _toggle(tracker: XRPositionalTracker, menu: Node) -> void:
	tracker.set_input(&"menu_button", false)
	_present(menu)
	tracker.set_input(&"menu_button", true)
	_present(menu)


func _present(menu: Node) -> void:
	menu.call("update_presentation", "controllers", true, {}, Transform3D.IDENTITY, null, 0.02)


func _menu_rect(menu: Node3D, slot: StringName) -> Rect2:
	var rects: Dictionary = menu.get("_action_rects")
	var rect: Rect2 = rects[slot]
	return rect


func _button_rect(dialog: Node3D, index: int) -> Rect2:
	return ((dialog.get("_option_buttons") as Array)[index] as Button).get_rect()


func _click(tracker: XRPositionalTracker, controller: XRController3D, router: Node, panel: Node3D, rect: Rect2) -> void:
	_press(tracker, controller, router, panel, rect)
	router.call("_on_controller_button_released", &"trigger_click", controller)


func _press(tracker: XRPositionalTracker, controller: XRController3D, router: Node, panel: Node3D, rect: Rect2) -> void:
	var size: Vector2i = panel.get("_viewport_size")
	var quad: Vector2 = panel.get("quad_size")
	var local := Vector3((rect.get_center().x / size.x - 0.5) * quad.x, (0.5 - rect.get_center().y / size.y) * quad.y, 0)
	var point := panel.global_transform * local
	_set_pose(tracker, Transform3D(panel.global_basis, point + panel.global_basis.z * 0.4))
	router.call("_on_controller_button_pressed", &"trigger_click", controller)


func _set_pose(tracker: XRPositionalTracker, pose: Transform3D) -> void:
	tracker.set_pose(&"default", pose, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
