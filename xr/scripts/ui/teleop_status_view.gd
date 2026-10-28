class_name TeleopStatusView
extends Node3D
## Session-owned, read-only host status. Video supplies placement only:
## neither state updates nor this node's lifetime depend on its decoder.

const StatusBarScript = preload("res://scripts/ui/video_status_bar.gd")
const PerformancePanelScript = preload("res://scripts/ui/video_performance_panel.gd")
const COMPACT_DISTANCE := 2.0
const COMPACT_TOP := -0.68
const COMPACT_GAP := 0.018

var _camera: XRCamera3D
var _video_view: Node3D
var _status_bar: VideoStatusBar
var _performance_panel: VideoPerformancePanel
var _presentation_enabled := false
var _show_system_performance := false
var _status_state := ""
var _status_text := ""
var _performance_text := ""
var _local_notice := ""
## Headset-local link state (wired USB: waiting/connecting/retrying/connected).
## Shown whenever the host publishes no status of its own, so it needs neither
## a connected robot, a Blueprint nor a decoded video frame.
var _link_notice := ""


func _init() -> void:
	_status_bar = StatusBarScript.new()
	_status_bar.name = "VideoStatusBar"
	add_child(_status_bar)
	_performance_panel = PerformancePanelScript.new()
	_performance_panel.name = "SystemPerformancePanel"
	add_child(_performance_panel)
	visible = false


func configure(camera: XRCamera3D, video_view: Node3D) -> void:
	_camera = camera
	_video_view = video_view


func set_presentation_enabled(enabled: bool) -> void:
	_presentation_enabled = enabled
	_refresh_presentation()


func set_show_system_performance_info(enabled: bool) -> void:
	_show_system_performance = enabled
	_refresh_presentation()


## A resolved Blueprint snapshot replaces all optional values, including
## missing/null bindings. Hidden/suspended video keeps dispatching snapshots.
func apply_host_properties(properties: Dictionary) -> void:
	if properties.is_empty():
		invalidate(tr("UI_UNKNOWN"))
		return
	var state := _text(properties.get("status_state"))
	var message := _text(properties.get("status_text"))
	var performance := _text(properties.get("system_performance_text"))
	var changed := state != _status_state or message != _status_text or not _local_notice.is_empty()
	_status_state = state
	_status_text = message
	_performance_text = performance
	_local_notice = ""
	if changed:
		_apply_status_bar()
	_performance_panel.set_performance_text(
		tr("UI_SYSTEM_PERFORMANCE_TITLE") + "\n" + performance if not performance.is_empty() else ""
	)
	_refresh_presentation()


## Preserve only a local validity notice after losing the source. Never keep
## the last recording state or FPS. Repeated lifecycle clears are idempotent.
func invalidate(message: String) -> void:
	var had_data := not _status_state.is_empty() or not _status_text.is_empty() \
		or not _performance_text.is_empty() or not _local_notice.is_empty()
	_status_state = ""
	_status_text = ""
	_performance_text = ""
	_local_notice = message if had_data else ""
	_apply_status_bar()
	_performance_panel.set_performance_text("")
	_refresh_presentation()


## Used when leaving the host scope entirely (Inside/XRT/Teleop exit).
func clear() -> void:
	_status_state = ""
	_status_text = ""
	_performance_text = ""
	_local_notice = ""
	_link_notice = ""
	_status_bar.set_status("", "")
	_performance_panel.set_performance_text("")
	_refresh_presentation()


## Local link state; empty clears it. Host status, when present, wins.
func set_link_notice(text: String) -> void:
	if text == _link_notice:
		return
	_link_notice = text
	_apply_status_bar()
	_refresh_presentation()


func get_link_notice() -> String:
	return _link_notice


func _apply_status_bar() -> void:
	if not _status_state.is_empty() or not _status_text.is_empty():
		_status_bar.set_status(_status_state, _status_text)
	elif not _local_notice.is_empty():
		_status_bar.set_status("", _local_notice)
	else:
		_status_bar.set_status("", _link_notice)


func _process(_delta: float) -> void:
	_refresh_presentation()


func _refresh_presentation() -> void:
	var has_status := not _status_state.is_empty() or not _status_text.is_empty() \
		or not _local_notice.is_empty() or not _link_notice.is_empty()
	var has_performance := _show_system_performance and not _performance_text.is_empty()
	visible = _presentation_enabled and (has_status or has_performance)
	_status_bar.visible = visible and has_status
	_performance_panel.visible = visible and has_performance
	if not visible or not is_inside_tree() or not is_instance_valid(_camera):
		return
	var layout: Dictionary = {}
	if is_instance_valid(_video_view) and _video_view.has_method("get_status_layout"):
		var layout_value: Variant = _video_view.call("get_status_layout")
		if layout_value is Dictionary:
			layout = layout_value
	var attached := bool(layout.get("visible", false))
	_status_bar.set_compact_layout(not attached)
	_performance_panel.set_compact_layout(not attached)
	if attached:
		_status_bar.global_transform = layout["status_transform"]
		_performance_panel.global_transform = layout["performance_transform"]
	else:
		var top := COMPACT_TOP
		if has_status:
			_status_bar.global_transform = _compact_transform(top, _status_bar.quad_size.y)
			top -= _status_bar.quad_size.y + COMPACT_GAP
		if has_performance:
			_performance_panel.global_transform = _compact_transform(top, _performance_panel.quad_size.y)


func _compact_transform(top: float, height: float) -> Transform3D:
	return _camera.global_transform * Transform3D(
		Basis.IDENTITY, Vector3(0.0, top - height * 0.5, -COMPACT_DISTANCE)
	)


static func _text(value: Variant) -> String:
	return (value as String).strip_edges() if value is String else ""
