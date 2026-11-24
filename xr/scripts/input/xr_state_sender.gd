class_name XrStateSender
extends Node
## The host session's `xr_state` channel: one XrStateFrame per render sample.
##
## XrTrackingSource samples into its StreamBinding and XrStateSink encodes the
## tick; this channel owns stream cadence, the tracking interlock and transport
## delivery on the ctrl connection.

const SCHEMA_VERSION := 1
const DEFAULT_RATE_HZ := 72 # Legacy SDK hint; never controls cadence.
const FrameRatePolicy := preload("res://scripts/xr/xr_frame_rate_policy.gd")

signal frame_sent(frame_id: int, timestamp_ns: int)
signal tracking_blocked(report: Dictionary)

var tracking_provider: TrackingProvider
## Returns SystemMenuHost.ui_capture_state(): {"left"|"right": {"active": bool,
## "since_ns": int}}. Invalid or malformed means both hands idle.
var ui_capture_provider: Callable = Callable()
var tcp_handler: TcpHandler
var _sending := false
var _last_process_frame := -1
var _tracking_sampler: XrTrackingSource
var _tracking_interlocked := false
var _has_published_tracking := false


func configure(stream_config: Dictionary) -> void:
	var rate_hz: int = int(stream_config.get("rate_hz", DEFAULT_RATE_HZ))
	var sampler := _ensure_sampler()
	var sample_config := stream_config.duplicate()
	sample_config["tracking_every_frame"] = true
	sampler.configure(sample_config)
	if not sampler.has_tracker_demand():
		# A new head/controller/hand-only request is not governed by an old
		# body-session latch. Changing to another body request does NOT re-arm.
		rearm_tracking()
	var requested_streams: Dictionary = {}
	for stream in stream_config.get("streams", []):
		requested_streams[str(stream)] = true
	print("[XrStateSender] configured schema=%d sdk_rate_hint=%d (ignored; UI display rate, per render frame) streams=%s" % [
		int(stream_config.get("schema_version", SCHEMA_VERSION)),
		rate_hz,
		str(requested_streams.keys()),
	])


func set_sending(enabled: bool) -> void:
	if _sending == enabled:
		return
	_sending = enabled
	_last_process_frame = -1
	if enabled:
		_ensure_sampler().activate()
	elif _tracking_sampler != null:
		_tracking_sampler.reset()
		if not _tracking_interlocked:
			_tracking_sampler.shutdown()


func rearm_tracking() -> void:
	_tracking_interlocked = false
	_has_published_tracking = false


func is_tracking_interlocked() -> bool:
	return _tracking_interlocked


func tracking_report() -> Dictionary:
	if _tracking_sampler == null:
		return {"needed": false, "allowed": true, "phase": "off"}
	var report := _tracking_sampler.tracking_report()
	report["rearm_required"] = _tracking_interlocked
	return report


func shutdown() -> void:
	_sending = false
	if _tracking_sampler != null:
		_tracking_sampler.shutdown()


func _exit_tree() -> void:
	shutdown()


func is_sending() -> bool:
	return _sending


func _process(_delta: float) -> void:
	if _observe_input_mode():
		return # Never send a new-mode frame on the old calibration confirmation.
	if not _sending or tracking_provider == null or tcp_handler == null:
		return
	if not tcp_handler.is_connected_to_robot():
		return
	var process_frame: int = Engine.get_process_frames()
	if not FrameRatePolicy.is_new_frame(process_frame, _last_process_frame):
		return
	_last_process_frame = process_frame

	var sampler := _ensure_sampler()
	sampler.tracking_provider = tracking_provider
	if not sampler.is_tracking_ready():
		_on_tracking_invalidated(sampler.tracking_status())
		return
	if _tracking_interlocked:
		return
	var snapshot := sampler.sample_frame()
	if snapshot.is_empty():
		return
	if not sampler.snapshot_tracking_ready(snapshot):
		_on_tracking_invalidated({"phase": "waiting_body"})
		return
	var frame := XrStateSink.frame_v1(snapshot)
	frame["ui_capture"] = ui_capture_snapshot()
	if _send_frame(frame) == OK:
		_has_published_tracking = true
		frame_sent.emit(int(frame.get("frame_id", 0)), int(frame.get("timestamp_ns", 0)))


func _observe_input_mode() -> bool:
	if tracking_provider == null or _tracking_sampler == null or not _tracking_sampler.has_tracker_demand():
		return false
	var sessions: TrackingSessionService = TrackingSessionService.shared()
	if sessions == null:
		return false
	var controller := false
	var physical_profile := false
	var optical := false
	for hand in [0, 1]:
		controller = controller or tracking_provider.is_controller_mode_active(hand)
		var profile: String = tracking_provider.get_active_controller_profile(hand)
		physical_profile = physical_profile or (not profile.is_empty() and not profile.contains("hand_interaction"))
		optical = optical or tracking_provider.is_optical_hand_tracking_active(hand)
	var mode: String = "controllers" if controller else ("hands" if optical and not physical_profile else "")
	if sessions.observe_input_mode(mode, Time.get_ticks_usec()):
		_on_tracking_invalidated({"phase": "input_mode_changed"})

	return sessions.input_mode_pending()


## Always-present `ui_capture` field (capability xr_state_ui_capture_v1).
## since_ns is godot_ticks_ns, the XrStateFrame.timestamp_ns domain.
func ui_capture_snapshot() -> Dictionary:
	var state: Variant = null
	if ui_capture_provider.is_valid():
		state = ui_capture_provider.call()
	return normalize_ui_capture(state)


static func normalize_ui_capture(state: Variant) -> Dictionary:
	var result := {}
	for side in ["left", "right"]:
		var active := false
		var since_ns := 0
		if state is Dictionary:
			var entry_v: Variant = (state as Dictionary).get(side, null)
			if entry_v is Dictionary:
				var active_v: Variant = (entry_v as Dictionary).get("active", false)
				var since_v: Variant = (entry_v as Dictionary).get("since_ns", 0)
				var since_valid := since_v is int \
					or (since_v is float and is_finite(float(since_v)) and float(since_v) == floorf(float(since_v)))
				if active_v is bool and bool(active_v) and since_valid and int(since_v) >= 0:
					active = true
					since_ns = int(since_v)
		result[side] = {"active": active, "since_ns": since_ns}
	return result


func _send_frame(frame: Dictionary) -> Error:
	var payload := JSON.stringify(frame).to_utf8_buffer()
	return tcp_handler.send_latest_command("XrStateFrame", payload)


func _ensure_sampler() -> XrTrackingSource:
	if _tracking_sampler == null:
		_tracking_sampler = XrTrackingSource.new()
		_tracking_sampler.tracking_invalidated.connect(_on_tracking_invalidated)
	_tracking_sampler.tracking_provider = tracking_provider
	return _tracking_sampler


func _on_tracking_invalidated(report: Dictionary) -> void:
	if not _sending or _tracking_interlocked:
		return
	if not _has_published_tracking and report.get("phase") in ["waiting_body", "motion_setup"]:
		return # Already-calibrated startup may still be waiting for its first frame.
	_tracking_interlocked = true
	if _tracking_sampler != null:
		_tracking_sampler.reset()
	# No robot-independent neutral command exists in XrStateFrame v1. Closing
	# transport gives the host an explicit loss instead of stale valid poses.
	call_deferred("_disconnect_for_tracking", report)


func _disconnect_for_tracking(report: Dictionary) -> void:
	if not _tracking_interlocked:
		return
	if tcp_handler != null:
		tcp_handler.disconnect_from_robot()
	tracking_blocked.emit(report)

