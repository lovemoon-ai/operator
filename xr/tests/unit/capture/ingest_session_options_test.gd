extends RefCounted
## IngestSession.session_options: an ingest server's capture_request shapes an
## ingest-only capture, but never leaks into the user's recording options or
## into a capture that also records locally (Output = both / local).

const CASE_ID := "capture.ingest_session_options"

const REQUEST := {
	"algorithm": "vggt",
	"selected_streams": ["rgb.hevc", "depth.u16", "controller_pose.json"],
	"limits": {"rgb_max_hz": 10, "rgb_bitrate_bps": 2000000, "rgb_eye": "left"},
}


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_check_ingest_only(t)
	_check_both_keeps_recording_settings(t)
	_check_recording_options_untouched(t)
	_check_replans_live_input_source(t)
	_check_limits_reset_per_request(t)
	_check_no_request(t)


static func _recording_options() -> Dictionary:
	return {
		"stereo_rgb": true,
		"record_depth": false,
		"record_head_pose": true,
		"record_controller_pose": true,
		"record_hand_data": true,
		"record_body_tracking": true,
		"record_motion_trackers": true,
		"record_audio": true,
		"rgb_fps": 60,
		"rgb_bitrate": 20000000,
	}


func _check_ingest_only(t: OperatorTestAssertions) -> void:
	var ingest := IngestSession.new()
	ingest.apply_request(REQUEST, "controllers")
	var options := ingest.session_options(_recording_options(), true, "controllers")
	t.eq(int(options.get("rgb_fps")), 10, "ingest-only honors rgb_max_hz")
	t.eq(int(options.get("rgb_bitrate")), 2000000, "ingest-only honors rgb_bitrate_bps")
	t.is_false(bool(options.get("record_audio")), "ingest-only drops audio")
	t.is_false(bool(options.get("record_body_tracking")), "ingest-only drops body tracking")
	t.is_false(bool(options.get("record_motion_trackers")), "ingest-only drops motion trackers")
	t.is_true(bool(options.get("record_depth")), "requested depth is captured")
	t.is_false(bool(options.get("record_head_pose")), "unrequested head pose is dropped")
	t.is_false(bool(options.get("stereo_rgb")), "rgb_eye=left captures mono")
	t.is_true(bool(options.get("record_controller_pose")), "the requested live input source is on")
	t.is_false(bool(options.get("record_hand_data")), "the input source not in use is off")


func _check_both_keeps_recording_settings(t: OperatorTestAssertions) -> void:
	var ingest := IngestSession.new()
	ingest.apply_request(REQUEST, "controllers")
	t.eq(ingest.session_options(_recording_options(), false, "controllers"), _recording_options(),
		"a capture that also records locally keeps the recording settings")


func _check_recording_options_untouched(t: OperatorTestAssertions) -> void:
	var ingest := IngestSession.new()
	ingest.apply_request(REQUEST, "controllers")
	var recording := _recording_options()
	ingest.session_options(recording, true, "controllers")
	t.eq(recording, _recording_options(), "session_options never mutates the recording options")


func _check_replans_live_input_source(t: OperatorTestAssertions) -> void:
	# Request arrives while holding controllers; the user then switches to hands.
	var ingest := IngestSession.new()
	ingest.apply_request({"selected_streams": ["rgb.hevc", "hand_joints.json"]}, "controllers")
	var options := ingest.session_options(_recording_options(), true, "hands")
	t.is_true(bool(options.get("record_hand_data")), "re-planning against the live source keeps hands")
	t.is_false(bool(options.get("record_controller_pose")), "unrequested controllers stay off")


func _check_limits_reset_per_request(t: OperatorTestAssertions) -> void:
	var ingest := IngestSession.new()
	ingest.apply_request(REQUEST, "controllers")
	ingest.apply_request({"selected_streams": ["rgb.hevc"]}, "controllers")
	var options := ingest.session_options(_recording_options(), true, "controllers")
	t.eq(int(options.get("rgb_bitrate")), StreamPlanner.DEFAULT_RGB_BITRATE,
		"limits from a previous request do not leak into the next")
	t.is_true(bool(options.get("stereo_rgb")), "an omitted rgb_eye restores stereo")


func _check_no_request(t: OperatorTestAssertions) -> void:
	var ingest := IngestSession.new()
	t.eq(ingest.session_options(_recording_options(), true, "controllers"), _recording_options(),
		"without a capture_request the recording options pass through")
