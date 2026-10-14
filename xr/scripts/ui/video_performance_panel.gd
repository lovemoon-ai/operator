extends "res://scripts/ui/composition_viewport_ui.gd"
class_name VideoPerformancePanel

const CompactLayout = preload("res://scripts/ui/compact_status_layout.gd")
const VIEWPORT_SIZE := Vector2i(1280, 180)
const PANEL_SIZE := Vector2(3.2, 0.45)
const COL_TEXT := Color(0.94, 0.96, 0.98, 1.0)

var _performance_label: Label
var _compact := false
var _style: StyleBoxFlat
var _margin: MarginContainer


func _init() -> void:
	interaction_priority = 5
	var viewport := _setup_viewport_layer(
		"VideoPerformanceViewport", VIEWPORT_SIZE, PANEL_SIZE, 3, 0.0, true
	)
	_build_content(viewport)
	visible = false


func set_performance_text(text: String) -> void:
	if _performance_label != null:
		if _performance_label.text == text:
			return
		_performance_label.text = text
		_update_layout()


func set_compact_layout(enabled: bool) -> void:
	if _compact == enabled:
		return
	_compact = enabled
	_update_layout()


func _update_layout() -> void:
	var size_px := CompactLayout.fit(_performance_label, 0, 96) if _compact else VIEWPORT_SIZE
	_performance_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if _compact else TextServer.AUTOWRAP_OFF
	for side in ["left", "right"]:
		_margin.add_theme_constant_override("margin_" + side, 24 if _compact else 18)
	# Projection surfaces copy the physical bounds during viewport resize.
	quad_size = Vector2(size_px) * (PANEL_SIZE.x / VIEWPORT_SIZE.x) * (0.6 if _compact else 1.0)
	set_viewport_size(size_px)
	_style.bg_color = Color(0.025, 0.032, 0.040, 0.94) if _compact else Color(0, 0, 0, 0.78)
	_style.border_color = Color(0.55, 0.64, 0.74, 0.25) if _compact else Color(1.0, 0.647, 0.169, 0.72)
	_style.set_border_width_all(1 if _compact else 2)
	_style.set_corner_radius_all(20 if _compact else 16)


func is_interaction_target_visible() -> bool:
	return false


func captures_teleop_input() -> bool:
	return false


func _build_content(viewport: SubViewport) -> void:
	var background := PanelContainer.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_style = _panel_style()
	background.add_theme_stylebox_override("panel", _style)
	viewport.add_child(background)

	_margin = MarginContainer.new()
	_margin.add_theme_constant_override("margin_left", 18)
	_margin.add_theme_constant_override("margin_top", 16)
	_margin.add_theme_constant_override("margin_right", 18)
	_margin.add_theme_constant_override("margin_bottom", 16)
	background.add_child(_margin)

	_performance_label = Label.new()
	_performance_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_performance_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_performance_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_performance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_performance_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_performance_label.add_theme_font_size_override("font_size", 24)
	_performance_label.add_theme_color_override("font_color", COL_TEXT)
	_margin.add_child(_performance_label)


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.78)
	style.border_color = Color(1.0, 0.647, 0.169, 0.72)
	style.set_border_width_all(2)
	style.set_corner_radius_all(16)
	return style
