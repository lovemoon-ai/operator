extends "res://scripts/ui/hand_unlock_button.gd"
## One panel, two input presenters. Robot declarations never instantiate this.
## Both presenters show the same layout (see system_menu_layout.gd): at most
## one pinned danger row, a sorted two-column grid of robot rows (paged beyond
## six), then a compact strip of system buttons under a divider.
signal item_activated(item: Dictionary)
const Layout := preload("res://scripts/ui/system_menu_layout.gd")
const MENU_ACTION := &"menu_button"
const HEIGHT_ABOVE_CONTROLLER_M := 0.24
const EDITOR_VIEWPORT_SIZE := Vector2i(540, 488)
## Hands mode: physical sizes in system_menu_layout.gd hold at this width.
const HANDS_WIDTH_M := 0.20
const CONTROLLER_WIDTH_M := 0.27
const SYSTEM_ROW_LIMIT := Layout.SYSTEM_SLOTS
const NORMAL_COLOR := Color(0.16, 0.18, 0.22, 0.96)
const PRIMARY_COLOR := Color(0.10, 0.36, 0.80, 0.98)
const DANGER_COLOR := Color(0.74, 0.08, 0.08, 0.98)
const SYSTEM_COLOR := Color(0.12, 0.14, 0.18, 0.94)
const NAV_COLOR := Color(0.14, 0.16, 0.20, 0.94)
const BORDER_COLOR := Color(0.42, 0.46, 0.52, 0.90)
const DANGER_BORDER_COLOR := Color(1.0, 0.86, 0.86, 1.0)
const ACK_COLORS := {
	"pending": Color(0.55, 0.75, 1.0, 0.85),
	"accepted": Color(0.25, 0.90, 0.40, 1.0),
	"rejected": Color(1.0, 0.27, 0.22, 1.0),
	"deferred": Color(1.0, 0.72, 0.18, 1.0),
	"no_response": Color(0.58, 0.60, 0.64, 1.0),
}
const ACK_TEXT_KEYS := {
	"pending": "UI_MENU_ACK_PENDING",
	"accepted": "UI_MENU_ACK_ACCEPTED",
	"rejected": "UI_MENU_ACK_REJECTED",
	"deferred": "UI_MENU_ACK_DEFERRED",
	"no_response": "UI_MENU_ACK_NO_RESPONSE",
}
const SHAKE_MS := 360
const SHAKE_PX := 9.0
const STYLE_CACHE_LIMIT := 256
var _groups := {"system": [], "robot": []}
var _danger: Dictionary = {}
var _grid: Array = []
var _shape: Dictionary = {}
var _rows: Dictionary = {}
## Slot -> "row identity@rect" of what the slot currently shows.
var _slot_ids: Dictionary = {}
## Relayout lockout per slot, see Layout.apply_relayout.
var _locks: Dictionary = {}
## Row identity -> ack feedback track, see Layout.ack_state.
var _ack_tracks: Dictionary = {}
## Row identity -> msec of a press the owning runtime refused.
var _local_rejects: Dictionary = {}
var _style_cache: Dictionary = {}
var _page := 0
var _detail_label: Label
var _detail_text := ""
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
## Pin the row the wearer pressed; release must never adopt a newer intent/value.
var _ray_pressed_row: Dictionary = {}
## Non-empty while a Blueprint text_input row is being edited.
var _editor_row: Dictionary = {}
var _editor_field: LineEdit
var _editor_keyboard: VirtualKeyboardBar
var _editor_controls: Dictionary = {}
var _trigger_held := false
var _arm_strength := 0.0
var _right_capture := false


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
	if groups != _groups:
		_groups = groups.duplicate(true)
		var arranged: Dictionary = Layout.arrange(_groups["robot"] as Array)
		_danger = arranged["danger"]
		_grid = arranged["grid"]
		_page = Layout.clamp_page(_grid.size(), _page)
		_sync_acks()
		if not _editor_row.is_empty():
			# Preserve the draft while state changes; withdrawal closes it.
			_sync_editor_row()
		if _editor_row.is_empty():
			var next_shape := Layout.shape((_groups["system"] as Array).size(), not _danger.is_empty(), _grid.size())
			if next_shape != _shape and is_inside_tree():
				_build_slots()
			else:
				_assign_rows()
	_detail_text = detail
	if _detail_label != null:
		_detail_label.text = detail


func _build_slots() -> void:
	_shape = Layout.shape((_groups["system"] as Array).size(), not _danger.is_empty(), _grid.size())
	var geometry: Dictionary = Layout.geometry(_shape)
	_title.get_parent().free()
	_buttons.clear()
	_glows.clear()
	_flashes.clear()
	_action_rects.clear()
	# Robot rows can arrive while the menu is open; resizing through the
	# rebinding path keeps the panel from being drawn into its old swapchain.
	set_viewport_size(geometry["size"] as Vector2i)
	var root := Control.new()
	_viewport.add_child(root)
	_title = _label(root, tr("UI_CONTROLLER_SESSION_MENU"), geometry["title"] as Rect2, 22)
	var divider_rect: Rect2 = geometry["divider"]
	if divider_rect.has_area():
		var divider := ColorRect.new()
		divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
		divider.color = Color(0.72, 0.76, 0.82, 0.45)
		divider.position = divider_rect.position
		divider.size = divider_rect.size
		root.add_child(divider)
	var heading := _label(root, tr("UI_MENU_SYSTEM"), geometry["system_heading"] as Rect2, 15)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	heading.add_theme_color_override("font_color", Color(0.72, 0.76, 0.82, 0.95))
	var slots: Dictionary = geometry["slots"]
	for slot_v: Variant in slots:
		_add_action_button(root, StringName(slot_v), slots[slot_v] as Rect2)
	_detail_label = _label(root, _detail_text, geometry["detail"] as Rect2, 16)
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for action_v: Variant in _buttons:
		var action := StringName(action_v)
		var button: Button = _buttons[action]
		button.add_theme_font_size_override("font_size", _font_size(action))
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.clip_text = true
	if _flashes.has(Layout.DANGER_SLOT):
		(_flashes[Layout.DANGER_SLOT] as Panel).add_theme_stylebox_override("panel", _flash_style_for(true))
	_assign_rows()
	_update_size()


func _font_size(action: StringName) -> int:
	if action == Layout.DANGER_SLOT:
		return 26
	if action == Layout.PREVIOUS_SLOT or action == Layout.NEXT_SLOT:
		return 22
	if str(action).begins_with("system_"):
		return 15
	return 19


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
	var previous_ids := _slot_ids
	_rows.clear()
	var system: Array = _groups["system"]
	for index in range(mini(Layout.SYSTEM_SLOTS, system.size())):
		_rows[StringName("system_%d" % index)] = system[index]
	if not _danger.is_empty():
		_rows[Layout.DANGER_SLOT] = _danger
	var page_slice := Layout.page_slice(_grid.size(), _page)
	for index in range(page_slice[1]):
		_rows[StringName("robot_%d" % index)] = _grid[page_slice[0] + index]
	var next_ids := {}
	for slot_v: Variant in _rows:
		if _action_rects.has(slot_v):
			next_ids[slot_v] = "%s@%s" % [Layout.row_identity(_rows[slot_v] as Dictionary), str(_action_rects[slot_v])]
	if bool(_shape.get("paged", false)):
		for slot in [Layout.PREVIOUS_SLOT, Layout.NEXT_SLOT]:
			next_ids[slot] = "%s@%s" % [str(slot), str(_action_rects.get(slot, Rect2()))]
	_slot_ids = next_ids
	if _pointer_pressed and not _action_available(_ray_pressed_action):
		clear_pointer()
	# Visibility, order or count changed: the button under the finger or ray
	# may now be a different one. Cancel the press (unless it is on the pinned
	# danger row, which never moves) and lock moved slots.
	if Layout.apply_relayout(previous_ids, next_ids, Time.get_ticks_msec(), _locks):
		var danger_press := (_touch_pressed and _pressed_action == Layout.DANGER_SLOT) \
			or _ray_pressed_action == Layout.DANGER_SLOT
		var danger_kept := str(previous_ids.get(Layout.DANGER_SLOT, "")) == str(next_ids.get(Layout.DANGER_SLOT, ""))
		if not (danger_press and danger_kept):
			cancel_interaction()
	_refresh()


## Advance every row's acknowledgement track as soon as the composed rows
## change, so a press made just before the menu closes is still timed from
## its emission. Rows that disappear (disconnect, replacement, hiding) drop
## their pending acknowledgement.
func _sync_acks() -> void:
	var now := Time.get_ticks_msec()
	var live := {}
	for owner in ["system", "robot"]:
		for row_v: Variant in _groups[owner] as Array:
			var row := row_v as Dictionary
			var identity := Layout.row_identity(row)
			live[identity] = true
			var track: Dictionary = _ack_tracks.get(identity, {})
			Layout.ack_state(track, row, now)
			_ack_tracks[identity] = track
	for identity_v: Variant in _ack_tracks.keys():
		if not live.has(identity_v):
			_ack_tracks.erase(identity_v)
	for identity_v: Variant in _local_rejects.keys():
		if not live.has(identity_v):
			_local_rejects.erase(identity_v)


func _update_size() -> void:
	var width := HANDS_WIDTH_M if _mode == "hands" else CONTROLLER_WIDTH_M
	if not _editor_row.is_empty():
		# Keep the established text-editor key sizes independent of grid density.
		width = 0.27 if _mode == "hands" else 0.405
	quad_size = Vector2(width, width * float(_viewport_size.y) / float(_viewport_size.x))
	# The panel top stays where a full layout's top would be, so the pinned
	# danger row does not move when rows below it appear or disappear.
	var top := 0.5 * width * Layout.full_height_ratio()
	var next_offset := Transform3D(Basis.IDENTITY, Vector3(0.0, top - 0.5 * quad_size.y, 0.0))
	if _has_smoothed_transform:
		# Resizing changes the quad immediately. Apply the matching anchor
		# correction immediately too, before smoothing the next tracking pose.
		transform = transform * _blueprint_anchor_offset.affine_inverse() * next_offset
	_blueprint_anchor_offset = next_offset


func update_presentation(mode: String, enabled: bool, palm: Dictionary, head_local: Transform3D,
		tip: Variant, delta: float) -> void:
	if mode != _mode or enabled != _enabled:
		close_menu()
		_mode = mode
		_enabled = enabled
		_update_size()
	_right_capture = false
	if not enabled:
		close_menu()
		return
	if mode == "hands":
		_sync_editor_rects()
		set_feedback_input_mode("hands")
		_note_hand_retreat(tip)
		update_palm_menu(palm, head_local, tip, false, true, true, delta)
		_right_capture = _tip_in_reach(tip)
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
	if not _trigger_held:
		Layout.note_retreat(_locks)
	if not _menu_open:
		visible = false
		_has_smoothed_transform = false
		return
	var target := face_head_transform(
		_anchor_controller.global_position + Vector3.UP * HEIGHT_ABOVE_CONTROLLER_M, _head.global_transform
	) * _blueprint_anchor_offset
	var parent := get_parent() as Node3D
	_update_smoothed_transform(parent.global_transform.affine_inverse() * target if parent != null else target, delta)
	visible = true
	_flash_remaining = maxf(0.0, _flash_remaining - delta)
	_refresh_pointer_feedback()
	_right_capture = is_interaction_target_visible() \
		and (_pointer_position != NO_POINTER or _pointer_pressed)


## A relayout lock also waits for the fingertip to leave the press zone.
func _note_hand_retreat(tip: Variant) -> void:
	if not visible or not tip is Vector3 or not position_is_safe(tip as Vector3):
		Layout.note_retreat(_locks)
		return
	var local_tip := transform.affine_inverse() * (tip as Vector3)
	if not position_is_safe(local_tip) or absf(local_tip.z) >= RELEASE_DISTANCE_M:
		Layout.note_retreat(_locks)


func _tip_in_reach(tip: Variant) -> bool:
	if not is_visible_in_tree() or not tip is Vector3 or not position_is_safe(tip as Vector3):
		return false
	var local_tip := transform.affine_inverse() * (tip as Vector3)
	return position_is_safe(local_tip) \
		and absf(local_tip.x) <= quad_size.x * 0.5 \
		and absf(local_tip.y) <= quad_size.y * 0.5 \
		and absf(local_tip.z) <= ARM_MAX_DISTANCE_M


## Which hand the menu currently occupies (source of xr_state ui_capture).
## Left: palm menu visible / controller menu open. Right: index fingertip
## within arm distance over the panel, or the right ray on the panel.
func capture_state() -> Dictionary:
	var left := false
	if _enabled and _mode == "hands":
		left = is_visible_in_tree()
	elif _enabled and _mode == "controllers":
		left = _menu_open and is_visible_in_tree()
	return {"left": left, "right": left and _right_capture}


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
	_right_capture = false


func cancel_interaction() -> void:
	clear_pointer()
	cancel_touch()
	_clear_trigger_feedback()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		close_menu()


func _slot_shown(action: StringName) -> bool:
	if not _editor_row.is_empty():
		return _action_rects.has(action)
	if action == Layout.PREVIOUS_SLOT or action == Layout.NEXT_SLOT:
		return bool(_shape.get("paged", false))
	return _rows.has(action)


func _action_available(action: StringName) -> bool:
	if not _editor_row.is_empty():
		return _editor_action_available(action)
	if action == Layout.PREVIOUS_SLOT:
		return _page > 0
	if action == Layout.NEXT_SLOT:
		return _page + 1 < Layout.page_count(_grid.size())
	return bool((_rows.get(action, {}) as Dictionary).get("available", false))


func _action_status_text(action: StringName) -> String:
	return _slot_text(action, _feedback(action, Time.get_ticks_msec()))


func _slot_text(action: StringName, feedback: Dictionary) -> String:
	if action == &"edit_cancel":
		return tr("UI_CANCEL")
	if action == &"edit_submit":
		return str(_editor_row.get("submit_text", ""))
	if action == Layout.PREVIOUS_SLOT:
		return "<"
	if action == Layout.NEXT_SLOT:
		return "%d / %d  >" % [_page + 1, Layout.page_count(_grid.size())]
	var row: Dictionary = _rows.get(action, {})
	var lines: PackedStringArray = []
	var title := str(row.get("title", ""))
	if not title.is_empty():
		lines.append(title)
	lines.append(str(row.get("text", "")) if bool(row.get("available", false)) else str(row.get("unavailable_text", "")))
	var state := str(feedback.get("state", ""))
	if not state.is_empty():
		lines.append(("✓ " if state == "accepted" else "") + str(feedback.get("text", "")))
	elif not str(row.get("subtitle", "")).is_empty():
		lines.append(str(row.get("subtitle", "")))
	return "\n".join(lines)


## Current feedback of a slot: {} or {"state", "text", "since"}. A local
## refusal (stale token or intent) wins over the robot's acknowledgement.
func _feedback(action: StringName, now: int) -> Dictionary:
	var row: Dictionary = _rows.get(action, {})
	if row.is_empty():
		return {}
	var identity := Layout.row_identity(row)
	var rejected_at := int(_local_rejects.get(identity, -1))
	if rejected_at >= 0 and now - rejected_at < Layout.ACK_REJECTED_MS:
		return {"state": "rejected", "text": tr("UI_MENU_PRESS_STALE"), "since": rejected_at}
	var track: Dictionary = _ack_tracks.get(identity, {})
	_ack_tracks[identity] = track
	var state := Layout.ack_state(track, row, now)
	var fresh := bool(track.get("fresh", false))
	track["fresh"] = false
	if state.is_empty():
		return {}
	if fresh and state == "rejected" and is_visible_in_tree():
		_play_feedback("error", 0.0, self)
	var text := str(track.get("text", "")) if state in ["accepted", "rejected", "deferred"] else ""
	if text.is_empty():
		text = tr(str(ACK_TEXT_KEYS[state]))
	var since := int(track.get("result_ms", track.get("sent_ms", now)))
	return {"state": state, "text": text, "since": since}


## The owning runtime refused a press (stale token, changed intent or value).
func reject_press(token: Dictionary) -> void:
	for row_v: Variant in _rows.values():
		var row := row_v as Dictionary
		if row.get("token", {}) == token:
			_local_rejects[Layout.row_identity(row)] = Time.get_ticks_msec()
			break
	_play_feedback("error", 0.0, self)
	_refresh()


func _slot_color(action: StringName, row: Dictionary) -> Color:
	if action == Layout.PREVIOUS_SLOT or action == Layout.NEXT_SLOT:
		return NAV_COLOR
	if str(action).begins_with("system_"):
		return SYSTEM_COLOR
	match str(row.get("kind", "")):
		"action":
			match str(row.get("style", "normal")):
				"danger":
					return DANGER_COLOR
				"primary":
					return PRIMARY_COLOR
			return NORMAL_COLOR
		"select", "text":
			return NORMAL_COLOR
	return UNLOCKED_COLOR if bool(row.get("value", false)) else LOCKED_COLOR


func _refresh(phase: String = "idle", active_action: StringName = ACTION_TOGGLE_LOCK) -> void:
	if not _editor_row.is_empty():
		for action in [&"edit_cancel", &"edit_submit"]:
			var button := _buttons[action] as Button
			button.text = _action_status_text(action)
			button.disabled = not _action_available(action)
		_refresh_editor_feedback(phase, active_action)
		return
	# Slots are preallocated so the composition viewport does not churn as
	# robot state changes; a slot without a row is hidden, never drawn empty.
	var now := Time.get_ticks_msec()
	for action_v: Variant in _buttons:
		var action := StringName(action_v)
		var button := _buttons[action] as Button
		var glow := _glows[action] as Panel
		var flash := _flashes[action] as Panel
		var rect: Rect2 = _action_rects[action]
		var shown := _slot_shown(action)
		button.visible = shown
		if not shown:
			glow.visible = false
			flash.visible = false
			continue
		var row: Dictionary = _rows.get(action, {})
		var available := _action_available(action)
		var feedback := _feedback(action, now)
		var state := str(feedback.get("state", ""))
		button.text = _slot_text(action, feedback)
		button.disabled = not available
		var action_phase := phase if active_action == action else "idle"
		var approached := action_phase == "arm" and available
		var pressed := (action_phase == "press" or action_phase == "triggered") and available
		var danger := Layout.is_danger(row)
		var background := _slot_color(action, row)
		if approached:
			background = background.lightened(0.06 + 0.16 * _arm_strength)
		elif pressed:
			background = background.lightened(0.08)
		var border := DANGER_BORDER_COLOR if danger else BORDER_COLOR
		var border_width := 6 if danger else 3
		if bool(row.get("highlight", false)):
			# Quantized breathing accent: emphasised state such as "recording".
			var pulse := roundf((0.5 + 0.5 * sin(float(now) * 0.006)) * 8.0) / 8.0
			border = COL_ACCENT.lerp(Color.WHITE, 0.3 * pulse)
			border.a = 0.55 + 0.45 * pulse
			border_width = maxi(border_width, 5)
		if not state.is_empty():
			border = ACK_COLORS[state]
			border_width = 2 if state == "pending" else maxi(border_width, 5)
		button.add_theme_stylebox_override("normal", _cached_style(background, border, border_width))
		button.add_theme_stylebox_override("disabled", _cached_style(
			UNAVAILABLE_COLOR, ACK_COLORS[state] if not state.is_empty() else BORDER_COLOR, 5 if danger else 3
		))
		var offset := Vector2.ZERO
		if state == "rejected":
			var age := now - int(feedback.get("since", now))
			if age >= 0 and age < SHAKE_MS:
				offset.x = sin(float(age) * 0.07) * SHAKE_PX * (1.0 - float(age) / float(SHAKE_MS))
		button.position = rect.position + offset
		button.scale = visual_scale_for_phase(action_phase)
		if pressed:
			button.position += BUTTON_PRESSED_OFFSET
		glow.visible = approached or pressed
		if glow.visible:
			glow.add_theme_stylebox_override("panel", _cached_glow(pressed))
			# Proximity feedback: the glow strengthens as the fingertip nears.
			glow.modulate.a = 1.0 if pressed else 0.35 + 0.65 * _arm_strength
		flash.visible = action == _flash_action and _flash_remaining > 0.0
		if flash.visible:
			flash.modulate.a = clampf(_flash_remaining / TRIGGER_FLASH_SEC, 0.0, 1.0)


func _cached_style(background: Color, border: Color, width: int) -> StyleBoxFlat:
	var key := "%s|%s|%d" % [background.to_html(), border.to_html(), width]
	var cached: Variant = _style_cache.get(key, null)
	if cached is StyleBoxFlat:
		return cached as StyleBoxFlat
	if _style_cache.size() >= STYLE_CACHE_LIMIT:
		_style_cache.clear()
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(14)
	_style_cache[key] = style
	return style


func _cached_glow(pressed: bool) -> StyleBoxFlat:
	var key := "glow|%s" % str(pressed)
	var cached: Variant = _style_cache.get(key, null)
	if cached is StyleBoxFlat:
		return cached as StyleBoxFlat
	var style := _glow_style(Color(1.0, 0.72, 0.24, 0.95) if pressed else Color(0.35, 1.0, 0.48, 0.88))
	_style_cache[key] = style
	return style


## White press flash (180 ms, TRIGGER_FLASH_SEC); the danger row's is stronger.
func _flash_style() -> StyleBoxFlat:
	return _flash_style_for(false)


func _flash_style_for(strong: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 1.0, 1.0, 0.45 if strong else 0.22)
	style.border_color = Color(1.0, 1.0, 1.0, 1.0)
	style.set_border_width_all(10 if strong else 6)
	style.set_corner_radius_all(18)
	return style


func _trigger_action(action: StringName) -> void:
	_activate_action(action, {})


func _activate_action(action: StringName, pressed_row: Dictionary) -> void:
	if not _enabled or not is_visible_in_tree() or not _action_available(action):
		return
	if not _editor_row.is_empty():
		_trigger_editor_action(action)
		return
	_flash_remaining = TRIGGER_FLASH_SEC
	_flash_action = action
	if action == Layout.PREVIOUS_SLOT or action == Layout.NEXT_SLOT:
		_play_feedback("click", 0.0, self)
		_page = Layout.clamp_page(_grid.size(), _page + (-1 if action == Layout.PREVIOUS_SLOT else 1))
		_assign_rows()
	elif _rows.has(action):
		var row: Dictionary = pressed_row if not pressed_row.is_empty() else _rows[action] as Dictionary
		if row.get("kind") == "text":
			_open_editor(row)
		else:
			_play_feedback("confirm" if Layout.is_danger(row) else "click", 0.0, self)
			item_activated.emit(row.duplicate(true))


func _touch_state(local_tip: Vector3) -> Dictionary:
	_arm_strength = 0.0
	var pixel := Vector2((local_tip.x / quad_size.x + 0.5) * _viewport_size.x,
		(0.5 - local_tip.y / quad_size.y) * _viewport_size.y)
	var depth := absf(local_tip.z)
	var now := Time.get_ticks_msec()
	for action_v: Variant in _action_rects:
		var action := StringName(action_v)
		var rect: Rect2 = _action_rects[action]
		if not rect.has_point(pixel) or not _slot_shown(action) or not _action_available(action):
			continue
		if not Layout.slot_pressable(_locks, action, now):
			return {"action": &"", "phase": "idle"}
		if depth <= PRESS_DISTANCE_M:
			return {"action": action, "phase": "press"}
		if depth <= ARM_MAX_DISTANCE_M:
			_arm_strength = clampf(
				1.0 - (depth - PRESS_DISTANCE_M) / (ARM_MAX_DISTANCE_M - PRESS_DISTANCE_M), 0.0, 1.0
			)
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
			if rect.has_point(_pointer_position) and _slot_shown(StringName(action)):
				return StringName(action)
	return &""


func set_pointer_pressed(pressed: bool) -> void:
	_trigger_held = pressed
	if not pressed:
		# A trigger release is the ray's "retreat" for relayout locks.
		Layout.note_retreat(_locks)
	if pressed == _pointer_pressed:
		return
	var action := _action_at_pointer()
	var eligible := action != &"" and _action_available(action) and is_interaction_target_visible() \
		and _accepts_pointer() and Layout.slot_pressable(_locks, action, Time.get_ticks_msec())
	var activate := _pointer_pressed and not pressed and eligible and action == _ray_pressed_action
	var pressed_row := _ray_pressed_row
	_pointer_pressed = pressed and eligible
	_ray_pressed_action = action if _pointer_pressed else &""
	_ray_pressed_row = (_rows.get(action, {}) as Dictionary).duplicate(true) if _pointer_pressed else {}
	if activate:
		_activate_action(action, pressed_row)
	_refresh_pointer_feedback()


func clear_pointer() -> void:
	_pointer_pressed = false
	_ray_pressed_action = &""
	_ray_pressed_row = {}
	super.clear_pointer()
	_refresh_pointer_feedback()


func _refresh_pointer_feedback() -> void:
	_arm_strength = 1.0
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
	_page = Layout.clamp_page(_grid.size(), _page)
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
