extends RefCounted
## IngestSession.session_options: an ingest server's capture_request shapes the
## capture that feeds its push, but its limits never leak into the user's
## recording options or into a local recording.

const CASE_ID := "capture.ingest_session_options"

const INGEST := EgoCaptureComposition.OUTPUT_INGEST
const BOTH := EgoCaptureComposition.OUTPUT_BOTH
const LOCAL := EgoCaptureComposition.OUTPUT_LOCAL

const REQUEST := {
	"algorithm": "vggt",
	"selected_streams": ["rgb.hevc", "depth.u16", "controller_pose.json"],
	"limits": {"rgb_max_hz": 10, "rgb_bitrate_bps": 2000000, "rgb_eye": "left"},
}


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_check_ingest_only(t)
	_check_both_adds_requested_streams(t)
	_check_both_skips_unused_input_source(t)
	_check_local_ignores_request(t)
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


static func _session(request: Dictionary = REQUEST, mode: String = "controllers") -> IngestSession:
	var ingest := IngestSession.new()
	ingest.apply_request(request, mode)
	return ingest


func _check_ingest_only(t: OperatorTestAssertions) -> void:
	var options := _session().session_options(_recording_options(), INGEST, "controllers")
	t.eq(int(options.get("rgb_fps")), 10, "ingest honors rgb_max_hz")
	t.eq(int(options.get("rgb_bitrate")), 2000000, "ingest honors rgb_bitrate_bps")
	t.is_false(bool(options.get("record_audio")), "ingest drops audio")
	t.is_false(bool(options.get("record_body_tracking")), "ingest drops body tracking")
	t.is_false(bool(options.get("record_motion_trackers")), "ingest drops motion trackers")
	t.is_true(bool(options.get("record_depth")), "requested depth is captured")
	t.is_false(bool(options.get("record_head_pose")), "unrequested head pose is dropped")
	t.is_false(bool(options.get("stereo_rgb")), "rgb_eye=left captures mono")
	t.is_true(bool(options.get("record_controller_pose")), "the requested live input source is on")
	t.is_false(bool(options.get("record_hand_data")), "the input source not in use is off")


func _check_both_adds_requested_streams(t: OperatorTestAssertions) -> void:
	# Panel has depth off; the algorithm needs depth.
	var options := _session().session_options(_recording_options(), BOTH, "controllers")
	t.is_true(bool(options.get("record_depth")), "Output = both still captures requested depth for the push")
	t.is_true(bool(options.get("record_controller_pose")), "requested controllers stay on")
	t.eq(int(options.get("rgb_bitrate")), 20000000, "Output = both keeps the panel bitrate")
	t.eq(int(options.get("rgb_fps")), 60, "Output = both keeps the panel fps")
	t.is_true(bool(options.get("stereo_rgb")), "Output = both keeps the panel rgb shape")
	t.is_true(bool(options.get("record_audio")), "Output = both keeps panel audio")
	t.is_true(bool(options.get("record_body_tracking")), "Output = both keeps panel body tracking")
	t.is_true(bool(options.get("record_motion_trackers")), "Output = both keeps panel motion trackers")
	t.is_true(bool(options.get("record_head_pose")), "Output = both never turns a panel stream off")
	t.is_true(bool(options.get("record_hand_data")), "Output = both keeps the panel hand setting")


func _check_both_skips_unused_input_source(t: OperatorTestAssertions) -> void:
	var recording := _recording_options()
	recording["record_hand_data"] = false
	var ingest := _session({"selected_streams": ["rgb.hevc", "hand_joints.json"]})
	var options := ingest.session_options(recording, BOTH, "controllers")
	t.is_false(bool(options.get("record_hand_data")), "a requested source not in use is not turned on")
	options = ingest.session_options(recording, BOTH, "hands")
	t.is_true(bool(options.get("record_hand_data")), "a requested live source is turned on")


func _check_local_ignores_request(t: OperatorTestAssertions) -> void:
	t.eq(_session().session_options(_recording_options(), LOCAL, "controllers"), _recording_options(),
		"Output = local ignores a stored request")


func _check_recording_options_untouched(t: OperatorTestAssertions) -> void:
	var ingest := _session()
	var recording := _recording_options()
	ingest.session_options(recording, INGEST, "controllers")
	ingest.session_options(recording, BOTH, "controllers")
	t.eq(recording, _recording_options(), "session_options never mutates the recording options")


func _check_replans_live_input_source(t: OperatorTestAssertions) -> void:
	# Request arrives while holding controllers; the user then switches to hands.
	var ingest := _session({"selected_streams": ["rgb.hevc", "hand_joints.json"]}, "controllers")
	var options := ingest.session_options(_recording_options(), INGEST, "hands")
	t.is_true(bool(options.get("record_hand_data")), "re-planning against the live source keeps hands")
	t.is_false(bool(options.get("record_controller_pose")), "unrequested controllers stay off")


func _check_limits_reset_per_request(t: OperatorTestAssertions) -> void:
	var ingest := _session()
	ingest.apply_request({"selected_streams": ["rgb.hevc"]}, "controllers")
	var options := ingest.session_options(_recording_options(), INGEST, "controllers")
	t.eq(int(options.get("rgb_bitrate")), StreamPlanner.DEFAULT_RGB_BITRATE,
		"limits from a previous request do not leak into the next")
	t.is_true(bool(options.get("stereo_rgb")), "an omitted rgb_eye restores stereo")


func _check_no_request(t: OperatorTestAssertions) -> void:
	var ingest := IngestSession.new()
	for output in [INGEST, BOTH]:
		t.eq(ingest.session_options(_recording_options(), output, "controllers"), _recording_options(),
			"without a capture_request the recording options pass through (%s)" % output)
