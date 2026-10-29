extends "res://scripts/ui/composition_viewport_ui.gd"
## Host-driven immediate choices. Visibility is authoritative host state.
signal action_triggered(action: StringName, value: Variant)

const LayerOrder := preload("res://scripts/ui/composition_layer_order.gd")
const VIEWPORT_SIZE := Vector2i(680, 440)
const COLORS := [Color("#20a565"), Color("#b87714"), Color("#c63838")]
var _title: Label
var _text: Label
var _message: Label
var _buttons: Array[Button] = []
var _choices: Array = []
var _labels: Array = []
var _request_id := ""
var _pending := ""
var _pending_since := 0
var _available := false
var _active := false
var _host_message := ""
var _timeout_s := 10.0
var _attempt := 0


func _init() -> void:
	var viewport := _setup_viewport_layer(
		"ChoiceDialogViewport", VIEWPORT_SIZE, Vector2(VIEWPORT_SIZE) * 0.0008,
		LayerOrder.SYSTEM_MENU - 1, 18.0
	)
	interaction_priority = LayerOrder.SYSTEM_MENU_INTERACTION_PRIORITY - 1
	var root := Panel.new()
	root.size = Vector2(VIEWPORT_SIZE)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.08, 0.97)
	style.border_color = Color("#ffd60a")
	style.set_border_width_all(3)
	style.set_corner_radius_all(18)
	root.add_theme_stylebox_override("panel", style)
	viewport.add_child(root)
	_title = _label(root, Rect2(24, 20, 632, 56), 32)
	_text = _label(root, Rect2(24, 84, 632, 130), 23)
	_message = _label(root, Rect2(24, 220, 632, 74), 21)
	_message.add_theme_color_override("font_color", Color("#ffd60a"))
	for index in range(3):
		var button := Button.new()
		button.position = Vector2(24 + index * 216, 320)
		button.size = Vector2(200, 88)
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 22)
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			var button_style := StyleBoxFlat.new()
			button_style.bg_color = COLORS[index].darkened(0.6) if state == "disabled" else COLORS[index]
			button_style.set_corner_radius_all(12)
			button.add_theme_stylebox_override(state, button_style)
		button.pressed.connect(_choose.bind(index))
		root.add_child(button)
		_buttons.append(button)
	_cursor.move_to_front()
	visible = false


func _label(root: Control, rect: Rect2, size_px: int) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = rect.position
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size_px)
	root.add_child(label)
	return label


func configure(properties: Dictionary) -> void:
	_title.text = str(properties.get("title", "Choose a result"))
	_choices = (properties.get("choices", []) as Array).duplicate()
	_labels = (properties.get("button_labels", []) as Array).duplicate()
	_timeout_s = float(properties.get("ack_timeout_s", 10.0))
	_refresh()


func set_bound_state(request_id: String, text: String, available: bool, acknowledged: String, message: String, active: bool) -> void:
	if request_id != _request_id or available != _available or active != _active:
		clear_pointer()
	if request_id != _request_id or not active:
		_pending = ""
	if not _pending.is_empty() and acknowledged == _pending:
		_pending = ""
	_request_id = request_id
	_available = available
	_active = active
	_host_message = message
	_text.text = text
	_refresh()


func _process(_delta: float) -> void:
	if not visible and _active:
		clear_pointer()
	if not _pending.is_empty() and Time.get_ticks_msec() - _pending_since >= int(_timeout_s * 1000):
		_pending = ""
		_host_message = "No response. Please retry."
		_refresh()


func _refresh() -> void:
	_message.text = "Submitting..." if not _pending.is_empty() else _host_message
	for index in range(_buttons.size()):
		var valid := index < _choices.size() and index < _labels.size()
		_buttons[index].visible = valid
		if valid:
			_buttons[index].text = str(_labels[index])
		_buttons[index].disabled = not valid or not _active or not _available or _request_id.is_empty() or not _pending.is_empty()


func _choose(index: int) -> void:
	if not _active or not visible or not _available or not _pending.is_empty() or _request_id.is_empty() or index >= _choices.size():
		return
	_attempt += 1
	_pending = JSON.stringify({"request_id": _request_id, "choice": str(_choices[index]),
		"attempt": "%s:%s" % [Time.get_ticks_usec(), _attempt]})
	_pending_since = Time.get_ticks_msec()
	_refresh()
	_play_feedback("click", 0.0, self)
	action_triggered.emit(&"action", _pending)
