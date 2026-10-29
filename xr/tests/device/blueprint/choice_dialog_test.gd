extends RefCounted
## Run on an XR device: actual composition layer, router, buttons and runtime.
const CASE_ID := "blueprint.choice_dialog"
const Runtime := preload("res://scripts/blueprint/blueprint_runtime.gd")
const Router := preload("res://scripts/ui/settings_interaction_router.gd")
const ID := "device.choice_dialog"


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var origin := XROrigin3D.new()
	tree.root.add_child(origin)
	var camera := XRCamera3D.new()
	origin.add_child(camera)
	camera.position = Vector3(0, 1.6, 0)
	var tracker := XRPositionalTracker.new()
	tracker.name = "operator_choice_dialog_test"
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.profile = "/interaction_profiles/bytedance/pico4s_controller"
	XRServer.add_tracker(tracker)
	var controller := XRController3D.new()
	controller.tracker = StringName(tracker.name)
	controller.pose = &"default"
	origin.add_child(controller)
	_set_pose(tracker, Transform3D(Basis.IDENTITY, Vector3(0.2, 1, -0.5)))
	var runtime := Runtime.new()
	origin.add_child(runtime)
	runtime.configure(origin, camera, controller, controller, null)
	var events: Array = []
	runtime.event_emitted.connect(func(event: Dictionary) -> void: events.append(event))
	t.is_true(runtime.apply_blueprint(_definition()), "result popup primitive accepted")
	var entry: Dictionary = runtime.get("_components")["result"]
	var dialog: Node3D = entry["node"]
	var buttons: Array = dialog.get("_buttons")
	var router := Router.new()
	origin.add_child(router)
	router.configure(origin, camera, controller, controller, null)
	router.controller_source_filter = func(_pointer: XRController3D) -> bool: return true
	router.set_targets([dialog])
	_state(runtime, 1, "episode-1", false, false)
	t.is_false(dialog.visible, "popup hidden while recording")
	_state(runtime, 2, "episode-1", true, false)
	t.is_true(dialog.visible, "popup opens automatically without a menu click")
	t.is_true((buttons[0] as Button).disabled, "arm window disables results")
	_state(runtime, 3, "episode-1", true, true)
	await tree.process_frame
	var ack := ""
	for index in range(3):
		_click(tracker, controller, router, dialog, (buttons[index] as Button).get_rect())
		t.eq(events.size(), index + 1, "one ray click emits one immediate choice")
		if events.size() <= index:
			break
		ack = str(events[index]["value"])
		var choice: Dictionary = JSON.parse_string(ack)
		t.eq(choice["request_id"], "episode-1", "choice retains episode identity")
		t.eq(choice["choice"], ["success", "failure", "discarded"][index], "button chooses its declared result")
		t.is_true((buttons[0] as Button).disabled, "buttons disable locally before host response")
		_click(tracker, controller, router, dialog, (buttons[0] as Button).get_rect())
		t.eq(events.size(), index + 1, "duplicate clicks while submitting emit nothing")
		_state(runtime, 4 + index, "episode-1", true, true, ack, "Retry after disk error")
		t.is_true(dialog.visible, "error keeps result window open")
		t.is_false((buttons[0] as Button).disabled, "acknowledged error permits retry")
		t.eq((dialog.get("_message") as Label).text, "Retry after disk error", "host error appears in popup")

	var before := events.size()
	_press(tracker, controller, router, dialog, (buttons[0] as Button).get_rect())
	_state(runtime, 10, "episode-2", true, true)
	router.call("_on_controller_button_released", &"trigger_click", controller)
	t.eq(events.size(), before, "held release cannot apply a result to replacement episode")
	runtime.set_suspended(true)
	t.is_false(dialog.visible, "session suspension hides popup and cancels pointers")
	runtime.set_suspended(false)
	_state(runtime, 11, "episode-2", false, false)
	t.is_false(dialog.visible, "committed result closes popup")
	runtime.clear()
	origin.queue_free()
	XRServer.remove_tracker(tracker)
	await tree.process_frame


func _definition() -> Dictionary:
	return {"schema": BlueprintContract.BLUEPRINT_SCHEMA, "blueprint_id": ID, "revision": 1,
		"components": [{"id": "result", "type": "choice_dialog", "anchor": "head",
			"transform": {"position": [0, -0.08, -0.7]},
			"properties": {"title": "Recording stopped", "action": "result.resolve",
				"choices": ["success", "failure", "discarded"],
				"button_labels": ["Success + save", "Failure + save", "Discard + delete"]},
			"bindings": {"visible": "visible", "request_id": "request", "available": "ready",
				"acknowledged_request": "ack", "message": "message", "text": "detail"}}]}


func _state(runtime: Node, sequence: int, request: String, visible: bool, ready: bool, ack: String = "", message: String = "") -> void:
	runtime.call("apply_state", {"schema": BlueprintContract.STATE_SCHEMA, "blueprint_id": ID,
		"blueprint_revision": 1, "sequence": sequence, "timestamp_ns": sequence,
		"values": {"request": request, "visible": visible, "ready": ready, "ack": ack,
			"message": message, "detail": "Pick cup\n00:12"}})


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
