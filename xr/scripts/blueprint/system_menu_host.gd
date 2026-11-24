extends Node
## One system-owned menu, shared across input modes and robot sessions.
signal connection_requested(connect_requested: bool)
signal settings_requested
## The user toggled the robot video panel from the system menu
## (true = show, false = hide). Headset-local; not a Blueprint event.
signal video_visibility_requested(visible: bool)

const Runtime := preload("res://scripts/blueprint/blueprint_runtime.gd")
const SystemBlueprint := preload("res://scripts/blueprint/system_menu_blueprint.gd")
const Composer := preload("res://scripts/blueprint/menu_composer.gd")
const MenuView := preload("res://scripts/ui/system_menu_view.gd")
const SelectDialog := preload("res://scripts/ui/menu_select_dialog.gd")
const HandMapper := preload("res://scripts/input/hand_gesture_mapper.gd")
var menu: Node3D
## Opened by a robot menu_select row; closes whenever that row goes away.
var select_dialog: Node3D
var _camera: XRCamera3D
var _origin: XROrigin3D
var _tracking: Node
var _detail := ""
var runtime: BlueprintRuntime
var robot_runtime: BlueprintRuntime
var _left: XRController3D
var _right: XRController3D
var _sequence := 0
var _last_values: Dictionary = {}
var _enabled := false
var _connected := false
var _can_recenter := false
var _last_error := ""
## side -> godot_ticks_ns at which the current continuous UI capture began; 0 = inactive.
var _capture_since := {"left": 0, "right": 0}


func configure(origin: XROrigin3D, camera: XRCamera3D, left: XRController3D, right: XRController3D,
		tracking: Node, remote_runtime: BlueprintRuntime) -> void:
	_left = left
	_right = right
	_origin = origin
	_camera = camera
	_tracking = tracking
	robot_runtime = remote_runtime
	runtime = Runtime.new()
	runtime.name = "SystemControllerBlueprint"
	runtime.configure(origin, camera, left, right, tracking)
	runtime.event_emitted.connect(_on_local_action)
	origin.add_child(runtime)
	runtime.apply_blueprint(SystemBlueprint.definition())
	runtime.set_suspended(true)
	menu = MenuView.new()
	menu.name = "SystemMenu"
	origin.add_child(menu)
	menu.call("configure_controller", left, right.tracker if right != null else &"right_hand", camera)
	menu.connect("item_activated", _on_menu_item)
	select_dialog = SelectDialog.new()
	select_dialog.name = "SystemMenuSelectDialog"
	origin.add_child(select_dialog)
	select_dialog.connect("confirmed", _on_select_confirmed)
	select_dialog.connect("cancelled", _close_select_dialog)
	runtime.menu_changed.connect(_refresh_menu)
	if robot_runtime != null:
		robot_runtime.menu_changed.connect(_refresh_menu)
	_refresh_menu()


func set_error(message: String) -> void:
	_last_error = message


func update_context(connected: bool, connecting: bool, enabled: bool) -> void:
	if runtime == null:
		return
	_connected = connected
	if not connected or not enabled:
		_close_select_dialog()
	if _enabled != enabled:
		_enabled = enabled
		runtime.set_suspended(not enabled)
	var remote: Dictionary = robot_runtime.controller_status() if robot_runtime != null and connected else {}
	_can_recenter = connected and robot_runtime != null and robot_runtime.can_recenter()
	var state := indicator_state(connected, connecting, remote)
	var video_present := connected and robot_runtime != null \
		and not robot_runtime.user_overridable_component_id("video_panel").is_empty()
	var video_minimized := video_present and video_panel_minimized(robot_runtime)
	var detail := str(remote.get("message", "")) if connected else tr("UI_CONNECT_ROBOT_HINT")
	if not _last_error.is_empty():
		detail = _last_error
	elif connecting:
		detail = tr("UI_CONNECTION_PENDING")
	var detail_changed := detail != _detail
	_detail = detail
	var values := {
		"local.settings_value": false,
		"local.settings_available": enabled,
		"local.connection_active": connected or connecting,
		# Always actionable while the menu is live: it disconnects a session, or
		# while disconnected asks to connect, which the owner routes to Settings.
		"local.connection_available": enabled,
		"local.can_recenter": enabled and _can_recenter,
		"local.recenter_value": false, "local.state": state,
		"local.video_visible": not video_minimized,
		"local.video_toggle_available": enabled and video_present,
		"local.left_tracked": enabled and _tracked(_left),
		"local.right_tracked": enabled and _tracked(_right),
	}
	if values == _last_values:
		# Menu declarations notify us when their bound state changes. Re-composing
		# and deep-comparing the complete menu every render frame after a robot
		# connects is wasted GUI-thread work; only a standalone detail change
		# needs an explicit refresh here.
		if detail_changed:
			_refresh_menu()
		return
	_last_values = values.duplicate()
	_sequence += 1
	runtime.apply_state({
		"schema": BlueprintContract.STATE_SCHEMA, "blueprint_id": SystemBlueprint.ID,
		"blueprint_revision": 1, "sequence": _sequence, "timestamp_ns": Time.get_ticks_usec() * 1000,
		"values": values,
	})
	# apply_state emits menu_changed, which refreshes the composed menu once.


func _refresh_menu() -> void:
	if not is_instance_valid(menu):
		return
	var remote: Array[Dictionary] = robot_runtime.menu_entries() if _connected and robot_runtime != null else []
	var detail := _detail
	if detail.is_empty():
		# controller_menu's `detail` binding is the menu-bottom detail text.
		for row in remote:
			if bool(row.get("visible", false)) and not str(row.get("detail", "")).is_empty():
				detail = str(row["detail"])
				break
	menu.call("set_content", Composer.compose(runtime.menu_entries(), remote), detail)
	_sync_select_dialog(remote)


## Follow the row the dialog was opened from. A disconnect, suspension,
## replacement, removal, hiding or `available` turning false closes it.
func _sync_select_dialog(rows: Array[Dictionary]) -> void:
	if not is_instance_valid(select_dialog) or not bool(select_dialog.call("is_open")):
		return
	var token: Dictionary = select_dialog.call("token")
	for row in rows:
		if row["token"] == token:
			if bool(row["visible"]) and bool(row["available"]) and _enabled:
				select_dialog.call("update_row", row)
				return
			break
	_close_select_dialog()


func _close_select_dialog() -> void:
	if is_instance_valid(select_dialog) and bool(select_dialog.call("is_open")):
		select_dialog.call("close")


func _on_select_confirmed(choice: String) -> void:
	var token: Dictionary = select_dialog.call("token")
	_close_select_dialog()
	if _enabled and _connected and robot_runtime != null:
		robot_runtime.dispatch_menu_select(token, choice)


func _process(delta: float) -> void:
	if not is_instance_valid(menu):
		return
	_present(delta)
	_update_ui_capture()


## xr_state `ui_capture` source. Per side: whether the system menu (or its
## menu_select dialog) currently occupies that hand, and the godot_ticks_ns
## instant (Time.get_ticks_usec() * 1000, the BlueprintEvent.timestamp_ns
## domain) at which the current continuous capture began, 0 when inactive.
## Hands: left = palm menu visible; right = right index fingertip within arm
## distance over the panel. Controllers: left = menu open; right = right ray
## on the panel or a press held on it. An open dialog captures both sides.
func ui_capture_state() -> Dictionary:
	var left_since := int(_capture_since["left"])
	var right_since := int(_capture_since["right"])
	return {
		"left": {"active": left_since > 0, "since_ns": left_since},
		"right": {"active": right_since > 0, "since_ns": right_since},
	}


func _update_ui_capture() -> void:
	var sides: Dictionary = {"left": false, "right": false}
	if _enabled and is_instance_valid(menu):
		var menu_sides: Variant = menu.call("capture_state")
		if menu_sides is Dictionary:
			sides = menu_sides as Dictionary
	if is_instance_valid(select_dialog) and bool(select_dialog.call("is_open")):
		sides = {"left": true, "right": true}
	var now_ns := Time.get_ticks_usec() * 1000
	for side in ["left", "right"]:
		if not bool(sides.get(side, false)):
			_capture_since[side] = 0
		elif int(_capture_since[side]) == 0:
			_capture_since[side] = maxi(1, now_ns)


func _present(delta: float) -> void:
	var interaction := get_node_or_null("/root/OperatorInteraction")
	var mode := str(interaction.get("current_mode")) if interaction != null else "head"
	var enabled := _enabled and _camera != null
	if not enabled:
		_close_select_dialog()
	# Do not allow a reset chord to become a menu click through either source.
	if interaction != null and bool(interaction.call("_blueprint_input_reserved")):
		menu.call("cancel_interaction")
		if is_instance_valid(select_dialog):
			select_dialog.call("clear_pointer")
		return
	var palm: Dictionary = {}
	var tip: Variant = null
	if mode == "hands" and enabled and _tracking != null:
		var left: Array = _tracking.call("get_hand_joints", 0)
		var right: Array = _tracking.call("get_hand_joints", 1)
		palm = HandMapper.palm_menu_state(left, _camera.transform.origin, 0)
		tip = HandMapper.index_tip_position(right)
	menu.call("update_presentation", mode, enabled, palm,
		_camera.transform if _camera != null else Transform3D.IDENTITY, tip, delta)


func _on_menu_item(item: Dictionary) -> void:
	if not _enabled:
		return
	var token: Dictionary = item.get("token", {})
	if bool(item.get("select", false)):
		# Only robot Blueprints declare choose-one rows.
		if item.get("owner") == "robot" and _connected and robot_runtime != null and _camera != null:
			menu.call("close_menu")
			select_dialog.call("open", item, _camera.global_transform)
		return
	var target: BlueprintRuntime = null
	if item.get("owner") == "system":
		target = runtime
	elif item.get("owner") == "robot" and _connected and robot_runtime != null:
		target = robot_runtime
	var dispatched := false
	if target != null:
		if str(item.get("kind", "")) == "text":
			dispatched = target.submit_menu_text(token, str(item.get("submitted_text", "")))
		elif str(item.get("kind", "")) == "action":
			# The event value is the intent the row showed when it was pressed.
			dispatched = target.dispatch_menu_action(token, str(item.get("intent", "")))
		else:
			dispatched = target.dispatch_menu(token, bool(item.get("value", false)))
	if not dispatched:
		menu.call("reject_press", token)


## True while the user has hidden the Blueprint's video panel (override false).
static func video_panel_minimized(blueprint_runtime: BlueprintRuntime) -> bool:
	var component_id := blueprint_runtime.user_overridable_component_id("video_panel")
	if component_id.is_empty():
		return false
	var override_value: Variant = blueprint_runtime.user_visibility_override(component_id)
	return override_value is bool and not bool(override_value)


static func indicator_state(connected: bool, connecting: bool, remote: Dictionary) -> String:
	if connecting:
		return "busy"
	if not connected:
		return "disconnected"
	if bool(remote.get("pending", false)):
		return "busy"
	if bool(remote.get("required", false)):
		return "needs_reset"
	return "ready"


func _tracked(controller: XRController3D) -> bool:
	if not is_instance_valid(controller) or not controller.global_transform.is_finite():
		return false
	var interaction := get_node_or_null("/root/OperatorInteraction")
	return interaction != null and bool(interaction.call("is_controller_source_active", controller))


func _on_local_action(event: Dictionary) -> void:
	if not _enabled:
		return
	match str(event.get("component_id", "")):
		"settings":
			settings_requested.emit()
		"connection":
			_last_error = ""
			connection_requested.emit(bool(event.get("value", false)))
		"video_toggle":
			# A menu_item click carries the requested new value.
			video_visibility_requested.emit(bool(event.get("value", true)))
		"recenter":
			if _can_recenter and not robot_runtime.recenter_robot(2.0):
				_last_error = tr("UI_RECENTER_ROBOT_FAILED")


func _exit_tree() -> void:
	if is_instance_valid(menu):
		menu.queue_free()
	if is_instance_valid(select_dialog):
		select_dialog.queue_free()
	if is_instance_valid(runtime):
		runtime.queue_free()
