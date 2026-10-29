extends "res://scripts/ui/hand_unlock_button.gd"
## One panel, two input presenters. Robot declarations never instantiate this.
signal item_activated(item: Dictionary)
const MENU_ACTION := &"menu_button"
const HEIGHT_ABOVE_CONTROLLER_M := 0.24
const PAGE_SIZE := 2
const SYSTEM_ROW_LIMIT := 4
const SLOT_VIEWPORT_WIDTH := 360
## Bare-hand fingertip touches land less precisely than a controller ray, so
## the palm presenter makes every menu button taller. Only buttons grow: title,
## headings, detail text and the gaps between rows keep their size, so the
## panel gains no blank space. Width and font size are unchanged; the touch
## rects follow the layout. The panel grows downward only (see
## `_palm_anchor_offset`), so it never covers more of the hand.
const HANDS_ROW_HEIGHT_SCALE := 1.2
## text_input editor: wider so keyboard keys stay finger-sized.
const EDITOR_VIEWPORT_SIZE := Vector2i(540, 488)
var _groups := {"system": [], "robot": []}
var _rows: Dictionary = {}
var _page := 0
var _detail_label: Label
var _anchor_controller: XRController3D
var _pointer_tracker: StringName
var _head: XRCamera3D
var _mode := "head"
var _enabled := false
var _menu_open := false
var _toggle_initialized := false
var _toggle_down := false
var _source: Array = []
var _ray_pressed_action := &""
var _layout_row_scale := 1.0
## Pixels the hand-mode button scale added to the slot layout's height.
var _layout_extra_height_px := 0
## Non-empty while a Blueprint text_input row is being edited.
var _editor_row: Dictionary = {}
var _editor_field: LineEdit
var _editor_keyboard: VirtualKeyboardBar
var _editor_controls: Dictionary = {}


func _ready() -> void:
	add_to_group(TARGET_GROUP)
	# Always above video/status panels (see composition_layer_order.gd), and
	# first in ray routing so the panel the user sees on top gets the hit.
	sort_order = LayerOrder.SYSTEM_MENU
	interaction_priority = LayerOrder.SYSTEM_MENU_INTERACTION_PRIORITY
	_build_slots()
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			cancel_interaction())


func configure_controller(left: XRController3D, right_tracker: StringName, head: XRCamera3D) -> void:
	_anchor_controller = left
	_pointer_tracker = right_tracker
	_head = head
	close_menu()


func set_content(groups: Dictionary, detail: String) -> void:
	if groups != _groups and not _editor_row.is_empty():
		# Host state keeps flowing while the wearer types; keep the draft and
		# leave only when the edited row is withdrawn or disabled.
		_groups = groups.duplicate(true)
		_sync_editor_row()
	elif groups != _groups:
		cancel_interaction()
		var old_system_rows := mini(SYSTEM_ROW_LIMIT, _groups["system"].size())
		var new_system_rows := mini(SYSTEM_ROW_LIMIT, groups["system"].size())
		var needs_layout: bool = (
			old_system_rows != new_system_rows
			or _groups["robot"].is_empty() != groups["robot"].is_empty()
		)
		_groups = groups.duplicate(true)
		_page = mini(_page, maxi(0, ceili(float(_groups["robot"].size()) / PAGE_SIZE) - 1))
		if needs_layout and is_inside_tree():
			_build_slots()
		_assign_rows()
	if _detail_label != null:
		_detail_label.text = detail


func _build_slots() -> void:
	# Shared visual vocabulary with the former palm menu; fixed system rows
	# and paged robot rows avoid a panel that grows beyond the user's reach.
	_title.get_parent().free()
	_buttons.clear()
	_glows.clear()
	_flashes.clear()
	_action_rects.clear()
	_layout_row_scale = layout_row_scale(_mode)
	var expanded: bool = not _groups["robot"].is_empty()
	var system_rows := mini(SYSTEM_ROW_LIMIT, _groups["system"].size())
	var layout := menu_layout(system_rows, expanded, _layout_row_scale)
	var base_height: int = menu_layout(system_rows, expanded, 1.0)["height"]
	_layout_extra_height_px = int(layout["height"]) - base_height
	# Robot rows can arrive while the menu is open; resizing through the
	# rebinding path keeps the panel from being drawn into its old swapchain.
	set_viewport_size(Vector2i(SLOT_VIEWPORT_WIDTH, int(layout["height"])))
	var root := Control.new()
	_viewport.add_child(root)
	_title = _label(root, tr("UI_CONTROLLER_SESSION_MENU"), layout["title"], 25)
	var buttons: Dictionary = layout["buttons"]
	for action_v: Variant in buttons:
		_add_action_button(root, StringName(action_v), buttons[action_v])
	if expanded:
		_label(root, tr("UI_MENU_ROBOT_ACTIONS"), layout["robot_heading"], 18)
	_detail_label = _label(root, "", layout["detail"], 17)
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for button_v in _buttons.values():
		var button: Button = button_v
		button.add_theme_font_size_override("font_size", 22)
		button.clip_text = true
	_assign_rows()
	_update_size()


static func layout_row_scale(mode: String) -> float:
	return HANDS_ROW_HEIGHT_SCALE if mode == "hands" else 1.0


## Slot panel layout in viewport pixels. Rows stack top to bottom; only button
## heights are multiplied by `button_scale`, every other element and gap is
## fixed. With `button_scale` 1.0 this is the original controller layout.
static func menu_layout(system_rows: int, expanded: bool, button_scale: float) -> Dictionary:
	var buttons := {}
	var y := 48.0
	for index in range(system_rows):
		var system_h := roundf(64.0 * button_scale)
		buttons[StringName("system_%d" % index)] = Rect2(18, y, 324, system_h)
		y += system_h + 10.0
	y -= 10.0
	var layout := {"title": Rect2(18, 8, 324, 34), "buttons": buttons}
	var detail_y: float
	var height: float
	if expanded:
		layout["robot_heading"] = Rect2(18, y + 4.0, 324, 26)
		y += 34.0
		var robot_h := roundf(70.0 * button_scale)
		buttons[&"robot_0"] = Rect2(18, y, 324, robot_h)
		y += robot_h + 10.0
		buttons[&"robot_1"] = Rect2(18, y, 324, robot_h)
		y += robot_h + 10.0
		var page_h := roundf(44.0 * button_scale)
		buttons[&"previous"] = Rect2(18, y, 156, page_h)
		buttons[&"next"] = Rect2(186, y, 156, page_h)
		detail_y = y + page_h + 6.0
		height = detail_y + 70.0
	else:
		detail_y = y + 10.0
		height = detail_y + 84.0
	layout["detail"] = Rect2(18, detail_y, 324, 74)
	layout["height"] = roundi(height)
	return layout


## Keep the panel's top edge where the unscaled panel had it: the quad is
## centred on the palm anchor, so shift it down by half the added height.
func _palm_anchor_offset() -> Transform3D:
	if _layout_extra_height_px == 0 or _viewport_size.x <= 0:
		return Transform3D.IDENTITY
	var metres_per_px := quad_size.x / float(_viewport_size.x)
	return Transform3D(Basis.IDENTITY, Vector3(0.0, -0.5 * _layout_extra_height_px * metres_per_px, 0.0))


func _label(root: Node, text_value: String, rect: Rect2, font_size: int) -> Label:
	var label := Label.new()
	label.text = text_value
	label.position = rect.position
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(label)
	return label


func _assign_rows() -> void:
	_rows.clear()
	for index in range(mini(SYSTEM_ROW_LIMIT, _groups["system"].size())):
		_rows[StringName("system_%d" % index)] = _groups["system"][index]
	for index in range(PAGE_SIZE):
		var remote_index := _page * PAGE_SIZE + index
		if remote_index < _groups["robot"].size():
			_rows[StringName("robot_%d" % index)] = _groups["robot"][remote_index]
	_refresh()


func _update_size() -> void:
	var width := (0.18 if _mode == "hands" else 0.27) * float(_viewport_size.x) / SLOT_VIEWPORT_WIDTH
	quad_size = Vector2(width, width * float(_viewport_size.y) / float(_viewport_size.x))


func update_presentation(mode: String, enabled: bool, palm: Dictionary, head_local: Transform3D,
		tip: Variant, delta: float) -> void:
	if mode != _mode or enabled != _enabled:
		close_menu()
		_mode = mode
		_enabled = enabled
		if layout_row_scale(_mode) != _layout_row_scale and is_inside_tree():
			_build_slots()
		_update_size()
	if not enabled:
		close_menu()
		return
	if mode == "hands":
		_sync_editor_rects()
		set_feedback_input_mode("hands")
		update_palm_menu(palm, head_local, tip, false, true, true, delta)
		return
	if mode != "controllers" or not _anchor_ready():
		close_menu()
		return
	_sync_editor_rects()
	var source: Array = []
	for name_v in [_anchor_controller.tracker, _pointer_tracker]:
		var tracker := XRServer.get_tracker(name_v)
		source.append(tracker.get_instance_id() if tracker != null else 0)
	if source != _source:
		close_menu()
		_source = source
	var down := _anchor_controller.is_button_pressed(MENU_ACTION)
	if _toggle_initialized and down and not _toggle_down:
		_menu_open = not _menu_open
		cancel_interaction()
	_toggle_initialized = true
	_toggle_down = down
	if not _menu_open:
		visible = false
		_has_smoothed_transform = false
		return
	var target := face_head_transform(_anchor_controller.global_position + Vector3.UP * HEIGHT_ABOVE_CONTROLLER_M, _head.global_transform)
	var parent := get_parent() as Node3D
	_update_smoothed_transform(parent.global_transform.affine_inverse() * target if parent != null else target, delta)
	visible = true
	_flash_remaining = maxf(0.0, _flash_remaining - delta)
	_refresh_pointer_feedback()


func _anchor_ready() -> bool:
	if not is_instance_valid(_anchor_controller) or not is_instance_valid(_head):
		return false
	if not transform_is_safe(_anchor_controller.global_transform) or not transform_is_safe(_head.global_transform):
		return false
	var interaction := get_node_or_null("/root/OperatorInteraction")
	return interaction != null and bool(interaction.call("is_controller_source_active", _anchor_controller))


func close_menu() -> void:
	_close_editor()
	_menu_open = false
	_toggle_initialized = false
	_toggle_down = false
	_visibility_state.reset()
	_has_smoothed_transform = false
	cancel_interaction()
	visible = false


func cancel_interaction() -> void:
	clear_pointer()
	cancel_touch()
	_clear_trigger_feedback()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		close_menu()


func _action_available(action: StringName) -> bool:
	if not _editor_row.is_empty():
		return _editor_action_available(action)
	if action == &"previous":
		return _page > 0
	if action == &"next":
		return (_page + 1) * PAGE_SIZE < _groups["robot"].size()
	return bool((_rows.get(action, {}) as Dictionary).get("available", false))


func _action_status_text(action: StringName) -> String:
	if action == &"edit_cancel":
		return tr("UI_CANCEL")
	if action == &"edit_submit":
		return str(_editor_row.get("submit_text", ""))
	if action == &"previous":
		return "<"
	if action == &"next":
		return "%d / %d  >" % [_page + 1, maxi(1, ceili(float(_groups["robot"].size()) / PAGE_SIZE))]
	var row: Dictionary = _rows.get(action, {})
	var title := str(row.get("title", ""))
	var text_value := str(row.get("text", "")) if bool(row.get("available", false)) else str(row.get("unavailable_text", ""))
	return (title + "\n" if not title.is_empty() else "") + text_value


func _refresh(phase: String = "idle", active_action: StringName = ACTION_TOGGLE_LOCK) -> void:
	super(phase, active_action)
	# Slots are preallocated so the composition viewport does not churn as
	# robot state changes. Do not render an empty disabled slot when a menu row
	# is hidden by its Blueprint (for example, recenter before a model exists).
	for action_v: Variant in _buttons:
		var action := StringName(action_v)
		if not (str(action).begins_with("system_") or str(action).begins_with("robot_")):
			continue
		var row_visible := _rows.has(action)
		(_buttons[action] as Button).visible = row_visible
		(_glows[action] as Panel).visible = row_visible and (_glows[action] as Panel).visible
		(_flashes[action] as Panel).visible = row_visible and (_flashes[action] as Panel).visible
	_refresh_editor_feedback(phase, active_action)


func _trigger_action(action: StringName) -> void:
	if not _enabled or not is_visible_in_tree() or not _action_available(action):
		return
	if not _editor_row.is_empty():
		_trigger_editor_action(action)
	elif action in [&"previous", &"next"]:
		cancel_interaction()
		_page += -1 if action == &"previous" else 1
		_assign_rows()
	elif _rows.has(action) and (_rows[action] as Dictionary).get("kind") == "text":
		_open_editor(_rows[action] as Dictionary)
	elif _rows.has(action):
		item_activated.emit((_rows[action] as Dictionary).duplicate(true))
	_play_feedback("click", 0.0, self)


func _touch_state(local_tip: Vector3) -> Dictionary:
	var pixel := Vector2((local_tip.x / quad_size.x + 0.5) * _viewport_size.x,
		(0.5 - local_tip.y / quad_size.y) * _viewport_size.y)
	for action in _action_rects:
		var rect: Rect2 = _action_rects[action]
		if rect.has_point(pixel) and _action_available(action):
			if absf(local_tip.z) <= PRESS_DISTANCE_M:
				return {"action": action, "phase": "press"}
			if absf(local_tip.z) <= ARM_MAX_DISTANCE_M:
				return {"action": action, "phase": "arm"}
	return {"action": &"", "phase": "idle"}


func _action_touch_released(action: StringName, local_tip: Vector3) -> bool:
	return absf(local_tip.z) >= RELEASE_DISTANCE_M or _touch_state(local_tip)["action"] != action


func is_interaction_target_visible() -> bool:
	return _enabled and _mode == "controllers" and _menu_open and is_visible_in_tree()


func captures_teleop_input() -> bool:
	return true


func captures_teleop_scroll() -> bool:
	return false


func _accepts_pointer() -> bool:
	if _feedback_input_mode != "controllers" or not is_instance_valid(_feedback_controller) or not _anchor_ready():
		return false
	var interaction := get_node_or_null("/root/OperatorInteraction")
	return _feedback_controller.tracker == _pointer_tracker \
		and transform_is_safe(_feedback_controller.global_transform) \
		and bool(interaction.call("is_controller_source_active", _feedback_controller))


func update_pointer_from_ray(ray_origin: Vector3, ray_direction: Vector3) -> bool:
	if not is_interaction_target_visible() or not _accepts_pointer() or not ray_origin.is_finite() \
			or not ray_direction.is_finite() or ray_direction.length_squared() < 0.000001:
		clear_pointer()
		return false
	var hit := super.update_pointer_from_ray(ray_origin, ray_direction)
	if _pointer_pressed and _action_at_pointer() != _ray_pressed_action:
		clear_pointer()
	_refresh_pointer_feedback()
	return hit


func _action_at_pointer() -> StringName:
	if _pointer_position != NO_POINTER:
		for action in _action_rects:
			var rect: Rect2 = _action_rects[action]
			if rect.has_point(_pointer_position):
				return StringName(action)
	return &""


func set_pointer_pressed(pressed: bool) -> void:
	if pressed == _pointer_pressed:
		return
	var action := _action_at_pointer()
	var eligible := action != &"" and _action_available(action) and is_interaction_target_visible() and _accepts_pointer()
	var activate := _pointer_pressed and not pressed and eligible and action == _ray_pressed_action
	_pointer_pressed = pressed and eligible
	_ray_pressed_action = action if _pointer_pressed else &""
	if activate:
		_trigger_action(action)
	_refresh_pointer_feedback()


func clear_pointer() -> void:
	_pointer_pressed = false
	_ray_pressed_action = &""
	super.clear_pointer()
	_refresh_pointer_feedback()


func _refresh_pointer_feedback() -> void:
	_refresh("press" if _pointer_pressed else "arm", _ray_pressed_action if _pointer_pressed else _action_at_pointer())


# --- Blueprint text_input editor --------------------------------------------
# A text_input row opens this editor in place of the rows: one LineEdit, the
# shared VirtualKeyboardBar, and Cancel/Submit. Keys are ordinary action rects,
# so the ray and index-touch presenters hit-test and arm them exactly like
# menu rows; activation presses the key Button directly.


func is_editing_text() -> bool:
	return not _editor_row.is_empty()


func _open_editor(row: Dictionary) -> void:
	cancel_interaction()
	_editor_row = row.duplicate(true)
	_title.get_parent().free()
	_buttons.clear()
	_glows.clear()
	_flashes.clear()
	_action_rects.clear()
	_editor_controls.clear()
	_detail_label = null
	_layout_extra_height_px = 0
	set_viewport_size(EDITOR_VIEWPORT_SIZE)
	var width := float(EDITOR_VIEWPORT_SIZE.x) - 36.0
	var root := Control.new()
	_viewport.add_child(root)
	_title = _label(root, str(row.get("title", "")), Rect2(18, 8, width, 34), 25)
	_editor_field = LineEdit.new()
	_editor_field.position = Vector2(18, 48)
	_editor_field.size = Vector2(width, 56)
	_editor_field.placeholder_text = str(row.get("placeholder", ""))
	_editor_field.max_length = int(row.get("max_length", 0))
	_editor_field.add_theme_font_size_override("font_size", 22)
	_editor_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_editor_field)
	_editor_controls[&"edit_field"] = _editor_field
	_editor_keyboard = VirtualKeyboardBar.new(true)
	_editor_keyboard.position = Vector2(18, 114)
	_editor_keyboard.size = Vector2(width, 0)
	root.add_child(_editor_keyboard)
	_editor_keyboard.attach(_editor_field)
	var keys := _editor_keyboard.keys()
	for index in range(keys.size()):
		keys[index].mouse_filter = Control.MOUSE_FILTER_IGNORE
		_editor_controls[StringName("key_%d" % index)] = keys[index]
	var button_width := (width - 12.0) * 0.5
	var button_y := float(EDITOR_VIEWPORT_SIZE.y) - 58.0
	_add_action_button(root, &"edit_cancel", Rect2(18, button_y, button_width, 50))
	_add_action_button(root, &"edit_submit", Rect2(30 + button_width, button_y, button_width, 50))
	for action in [&"edit_cancel", &"edit_submit"]:
		(_buttons[action] as Button).add_theme_font_size_override("font_size", 22)
		(_buttons[action] as Button).clip_text = true
	_editor_field.grab_focus()
	_editor_keyboard.refresh()
	_sync_editor_rects()
	_update_size()
	_refresh()


func _close_editor() -> void:
	if _editor_row.is_empty():
		return
	cancel_interaction()
	_editor_row = {}
	_editor_controls.clear()
	if is_instance_valid(_editor_keyboard):
		_editor_keyboard.reset()
	_editor_field = null
	_editor_keyboard = null
	_page = mini(_page, maxi(0, ceili(float(_groups["robot"].size()) / PAGE_SIZE) - 1))
	_build_slots()


## Follow the edited row through host updates; its token pins the source
## runtime generation, so disconnect/replacement/suspension closes the editor.
func _sync_editor_row() -> void:
	for owner in ["system", "robot"]:
		for row_v: Variant in _groups[owner]:
			var row: Dictionary = row_v
			if row.get("token") == _editor_row.get("token") and row.get("owner") == _editor_row.get("owner"):
				if bool(row.get("available", false)) and bool(row.get("visible", false)):
					_editor_row = row.duplicate(true)
					return
	_close_editor()


func _sync_editor_rects() -> void:
	# Keyboard keys are laid out by containers; read their settled rects.
	for action_v: Variant in _editor_controls:
		_action_rects[action_v] = (_editor_controls[action_v] as Control).get_global_rect()


func _editor_action_available(action: StringName) -> bool:
	if action in [&"edit_cancel", &"edit_submit", &"edit_field"]:
		return true
	var control_v: Variant = _editor_controls.get(action, null)
	return control_v is Control and (control_v as Control).is_visible_in_tree()


func _trigger_editor_action(action: StringName) -> void:
	match action:
		&"edit_cancel":
			_close_editor()
		&"edit_submit":
			var text_value := _editor_field.text
			if text_value.strip_edges().is_empty():
				return # Empty submissions never leave the headset.
			var item := _editor_row.duplicate(true)
			item["submitted_text"] = text_value
			_close_editor()
			item_activated.emit(item)
		&"edit_field":
			# Re-summon the keyboard after it was dismissed with its own key.
			_editor_field.grab_focus()
			_editor_keyboard.refresh()
		_:
			var key_v: Variant = _editor_controls.get(action, null)
			if key_v is Button:
				(key_v as Button).pressed.emit()


func _refresh_editor_feedback(phase: String, active_action: StringName) -> void:
	for action_v: Variant in _editor_controls:
		var tint := Color.WHITE
		if StringName(action_v) == active_action:
			tint = Color(1.3, 1.3, 1.1) if phase == "arm" else Color(1.0, 0.8, 0.45) \
				if phase in ["press", "triggered"] else Color.WHITE
		(_editor_controls[action_v] as Control).modulate = tint
