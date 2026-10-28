extends Node
## App-wide preference, applied after session startup and retained across modes.
const Policy := preload("res://scripts/xr/xr_frame_rate_policy.gd")
signal changed

var selected_hz: int = Policy.DEFAULT_RATE
var effective_hz: float = 0.0
var available_rates: Array = []
var status_key := "UI_XR_RATE_WAITING"
var _interface: OpenXRInterface
var _started := false
var _requested := false
var _poll_seconds := 0.0
var _last_report := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	selected_hz = Policy.load_rate()
	_bind_interface()


func _bind_interface() -> void:
	if _interface != null:
		return
	_interface = XRServer.find_interface("OpenXR") as OpenXRInterface
	if _interface == null:
		return
	_interface.session_begun.connect(_on_session_begun)
	_interface.session_stopping.connect(_on_session_stopping)
	_interface.refresh_rate_changed.connect(_on_refresh_rate_changed)


func _process(delta: float) -> void:
	_poll_seconds += delta
	if _poll_seconds < 1.0:
		return
	_poll_seconds = 0.0
	_bind_interface()
	if _interface == null or not _interface.is_initialized():
		return
	# Autoload can bind after session_begun was emitted.
	var session_state: int = _interface.get_session_state()
	if not _started and session_state >= OpenXRInterface.SESSION_STATE_READY \
			and session_state <= OpenXRInterface.SESSION_STATE_FOCUSED:
		_started = true
	if not _started:
		return
	_read_runtime()
	if not _requested:
		_apply_selected()


func choose(rate: int) -> Error:
	if not Policy.supports(rate, available_rates):
		return ERR_UNAVAILABLE
	var saved: Error = Policy.save_rate(rate)
	if saved != OK:
		push_error("[XRFrameRate] preference save failed: %s" % error_string(saved))
		return saved
	selected_hz = Policy.normalize(rate)
	_apply_selected()
	return OK


func _on_session_begun() -> void:
	_started = true
	_requested = false
	call_deferred("_apply_selected")


func _on_session_stopping() -> void:
	_started = false
	_requested = false
	available_rates = []
	effective_hz = 0.0
	_report()


func _on_refresh_rate_changed(_rate: float) -> void:
	_read_runtime()


func _apply_selected() -> void:
	if _interface == null or not _started:
		return
	available_rates = _interface.get_available_display_refresh_rates()
	_requested = true
	if Policy.supports(selected_hz, available_rates):
		print("[XRFrameRate] request=%d Hz available=%s (XR_FB_display_refresh_rate)" % [
			selected_hz, str(available_rates)])
		_interface.display_refresh_rate = float(selected_hz)
	_read_runtime()


func _read_runtime() -> void:
	if _interface == null or not _started:
		return
	available_rates = _interface.get_available_display_refresh_rates()
	effective_hz = _interface.display_refresh_rate
	_report()


func _report() -> void:
	if not _started:
		status_key = "UI_XR_RATE_WAITING"
	elif available_rates.is_empty() or effective_hz <= 0.0:
		status_key = "UI_XR_RATE_UNAVAILABLE"
	elif not Policy.supports(selected_hz, available_rates):
		status_key = "UI_XR_RATE_UNSUPPORTED"
	elif absf(effective_hz - float(selected_hz)) >= 0.1:
		status_key = "UI_XR_RATE_MISMATCH"
	else:
		status_key = "UI_XR_RATE_APPLIED"
	var report := "%d/%.1f/%s/%s" % [
		selected_hz, effective_hz, str(available_rates), status_key]
	if report == _last_report:
		return
	_last_report = report
	print("[XRFrameRate] selected=%d Hz effective=%.1f Hz available=%s status=%s; xr_state sends once per render frame" % [
		selected_hz, effective_hz, str(available_rates), status_key])
	changed.emit()
