extends "res://scripts/ui/composition_viewport_ui.gd"
## World-space dialog for a Blueprint `menu_select` row: choose one option,
## then Confirm or Cancel. The options are an in-panel paged list of buttons,
## not an OptionButton: its PopupMenu is a separate window that never reaches
## a composition-layer SubViewport (see teleop_settings_panel.gd), so in the
## headset the list would never appear. Rays and hand pinch rays reach the
## buttons through the shared interaction router like any other panel.
signal confirmed(choice: String)
signal cancelled

const LayerOrder := preload("res://scripts/ui/composition_layer_order.gd")
const HandUnlockButtonScript := preload("res://scripts/ui/hand_unlock_button.gd")
const VIEWPORT_SIZE := Vector2i(480, 520)
const METRES_PER_PIXEL := 0.00075
const PAGE_SIZE := 5
const DISTANCE_M := 0.6
const BELOW_EYES_M := 0.12
const SELECTED_COLOR := Color(0.10, 0.42, 0.85, 0.98)
const OPTION_COLOR := Color(0.16, 0.18, 0.22, 0.96)

var _title: Label
var _option_buttons: Array[Button] = []
var _previous: Button
var _next: Button
var _page_label: Label
var _confirm: Button
var _cancel: Button
var _token: Dictionary = {}
var _options: Array[String] = []
## null means no selection; an empty string is a valid option.
var _selected: Variant = null
var _page := 0


func _init() -> void:
	var viewport := _setup_viewport_layer(
		"MenuSelectDialogViewport", VIEWPORT_SIZE,
		Vector2(VIEWPORT_SIZE) * METRES_PER_PIXEL, LayerOrder.SYSTEM_MENU, 18.0
	)
	# Opened from the system menu, so it shares the menu's top layer and wins
	# the ray over every content panel it overlaps.
	interaction_priority = LayerOrder.SYSTEM_MENU_INTERACTION_PRIORITY
	_build(viewport)
	visible = false


func _build(viewport: SubViewport) -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(root)
	var background := Panel.new()
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.size = Vector2(VIEWPORT_SIZE)
	background.add_theme_stylebox_override("panel", _style(Color(0.05, 0.06, 0.08, 0.94), 18))
	root.add_child(background)
	_title = Label.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.position = Vector2(20, 10)
	_title.size = Vector2(440, 46)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.clip_text = true
	_title.add_theme_font_size_override("font_size", 26)
	root.add_child(_title)
	for index in range(PAGE_SIZE):
		var option := _button(root, Rect2(20, 64 + index * 62, 440, 54))
		option.toggle_mode = true
		option.pressed.connect(_on_option_pressed.bind(index))
		_option_buttons.append(option)
	_previous = _button(root, Rect2(20, 380, 120, 48))
	_previous.text = "<"
	_previous.pressed.connect(_on_page_pressed.bind(-1))
	_next = _button(root, Rect2(340, 380, 120, 48))
	_next.text = ">"
	_next.pressed.connect(_on_page_pressed.bind(1))
	_page_label = Label.new()
	_page_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_label.position = Vector2(150, 380)
	_page_label.size = Vector2(180, 48)
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_page_label.add_theme_font_size_override("font_size", 20)
	root.add_child(_page_label)
	_cancel = _button(root, Rect2(20, 446, 212, 58))
	_cancel.pressed.connect(_on_cancel_pressed)
	_confirm = _button(root, Rect2(248, 446, 212, 58))
	_confirm.pressed.connect(_on_confirm_pressed)
	# The cursor was created first; keep it drawn above the controls.
	_cursor.move_to_front()


func _button(root: Control, rect: Rect2) -> Button:
	var button := Button.new()
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = Control.FOCUS_NONE
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	root.add_child(button)
	return button


func _style(color: Color, radius: int = 10) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	return style


## Show `row` (a menu_entries() select row) in front of `head` (global).
func open(row: Dictionary, head: Transform3D) -> void:
	clear_pointer()
	_token = (row.get("token", {}) as Dictionary).duplicate()
	_options = _row_options(row)
	_apply_labels(row)
	_selected = reconcile_selection(_options, null, str(row.get("value", "")))
	_page = floori(float(maxi(0, _options.find(_selected))) / PAGE_SIZE)
	_refresh()
	var forward := -head.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	var anchor := head.origin + forward.normalized() * DISTANCE_M + Vector3.DOWN * BELOW_EYES_M
	var target := HandUnlockButtonScript.face_head_transform(anchor, head)
	if is_inside_tree() and HandUnlockButtonScript.transform_is_safe(target):
		global_transform = target
	clear_pointer()
	visible = true


## Options/text updates while open; the selection survives if still offered.
func update_row(row: Dictionary) -> void:
	if not is_open():
		return
	var next_options := _row_options(row)
	var next_selected: Variant = reconcile_selection(next_options, _selected, str(row.get("value", "")))
	var next_page := clampi(_page, 0, page_count(next_options.size()) - 1)
	# Cancel the old press before changing its option or confirmed value. A
	# release must never activate content that changed while the pointer held it.
	if next_options != _options or next_selected != _selected or next_page != _page:
		clear_pointer()
	_options = next_options
	_selected = next_selected
	_page = next_page
	_apply_labels(row)
	_refresh()


func close() -> void:
	clear_pointer()
	_token = {}
	visible = false


func is_open() -> bool:
	return not _token.is_empty()


func token() -> Dictionary:
	return _token


func selected() -> Variant:
	return _selected


static func _row_options(row: Dictionary) -> Array[String]:
	var options: Array[String] = []
	for option_v: Variant in row.get("options", []) as Array:
		options.append(str(option_v))
	return options


func _apply_labels(row: Dictionary) -> void:
	_title.text = str(row.get("dialog_title", row.get("title", "")))
	_confirm.text = str(row.get("confirm_text", "Confirm"))
	_cancel.text = str(row.get("cancel_text", "Cancel"))


## Keep `selected` when still offered, else fall back to the current value
## when offered, else null (Confirm stays disabled until a choice is made).
static func reconcile_selection(options: Array[String], selected_value: Variant, current: String) -> Variant:
	if selected_value != null and selected_value in options:
		return selected_value
	return current if current in options else null


static func page_count(option_count: int) -> int:
	return maxi(1, ceili(float(option_count) / PAGE_SIZE))


func _refresh() -> void:
	for index in range(PAGE_SIZE):
		var button := _option_buttons[index]
		var option_index := _page * PAGE_SIZE + index
		button.visible = option_index < _options.size()
		if not button.visible:
			continue
		var option := _options[option_index]
		button.text = option
		button.set_pressed_no_signal(option == _selected)
		var color := SELECTED_COLOR if option == _selected else OPTION_COLOR
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			button.add_theme_stylebox_override(state, _style(color.lightened(0.12) if state.begins_with("hover") else color))
	var pages := page_count(_options.size())
	_previous.visible = pages > 1
	_next.visible = pages > 1
	_page_label.visible = pages > 1
	_previous.disabled = _page <= 0
	_next.disabled = _page >= pages - 1
	_page_label.text = "%d / %d" % [_page + 1, pages]
	_confirm.disabled = _selected == null


func _on_option_pressed(index: int) -> void:
	var option_index := _page * PAGE_SIZE + index
	if option_index < _options.size():
		_selected = _options[option_index]
	_play_feedback("click", 0.0, self)
	_refresh()


func _on_page_pressed(step: int) -> void:
	_page = clampi(_page + step, 0, page_count(_options.size()) - 1)
	_play_feedback("click", 0.0, self)
	_refresh()


func _on_confirm_pressed() -> void:
	if not is_open() or _selected == null or _selected not in _options:
		return
	_play_feedback("click", 0.0, self)
	confirmed.emit(str(_selected))


func _on_cancel_pressed() -> void:
	_play_feedback("click", 0.0, self)
	cancelled.emit()


func is_interaction_target_visible() -> bool:
	return is_open() and is_inside_tree() and visible


func captures_teleop_input() -> bool:
	return true


func captures_teleop_scroll() -> bool:
	return false


func _notification(what: int) -> void:
	if (what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED) and is_open():
		cancelled.emit()
