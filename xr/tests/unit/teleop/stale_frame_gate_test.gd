extends RefCounted
## Stale-frame drop: TCP backlog after a stall is discarded, resumes on a keyframe.

const CASE_ID := "teleop.stale_frame_gate"
const StaleFrameGate = preload("res://addons/live_video/stale_frame_gate.gd")
const HostSessionScript = preload("res://scripts/session/host_session.gd")

const MS := 1_000_000
## Host clock runs 5 s ahead of the headset: send_ns_xr = send_ns - OFFSET.
const OFFSET := 5_000 * MS


class FakeView:
	extends Node
	var stale_calls: Array = []

	func set_stale_frame_drop(enabled: bool, max_age_ms: float = 150.0) -> void:
		stale_calls.append([enabled, max_age_ms])


class FakeVideoHandler:
	extends Node
	var connected := false

	func connect_to_video_stream(_host: String, _port: int) -> void:
		connected = true

	func disconnect_from_robot() -> void:
		connected = false

	func is_connected_to_robot() -> bool:
		return connected

	func get_host() -> String:
		return ""

	func get_port() -> int:
		return 0


static func _au(header: int) -> PackedByteArray:
	return PackedByteArray([0, 0, 0, 1, header, 0x88, 1, 2, 3])


## Host send stamp for a unit that is `age_ms` old when received at `rx`.
static func _send(rx: int, age_ms: int) -> int:
	return rx - age_ms * MS + OFFSET


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var idr := _au(0x65)
	var p := _au(0x41)
	var sps := _au(0x67)
	var gate := StaleFrameGate.new()
	var rx := 1_000_000 * MS

	t.is_true(gate.admit(p, _send(rx, 900), rx, OFFSET, 3, "h264"), "a disabled gate admits everything")
	gate.enabled = true
	t.is_true(gate.admit(p, _send(rx, 900), rx, OFFSET, 0, "h264"), "no clock samples: admit")
	t.is_true(gate.admit(p, 0, rx, OFFSET, 3, "h264"), "no send stamp: admit")
	t.is_true(gate.admit(p, _send(rx, 40), rx, OFFSET, 3, "h264"), "a fresh inter frame passes")

	rx += 33 * MS
	t.is_false(gate.admit(p, _send(rx, 900), rx, OFFSET, 3, "h264"), "a 900 ms old frame is dropped")
	t.is_true(gate.admit(sps, _send(rx, 900), rx, OFFSET, 3, "h264"), "stale parameter sets still pass")
	t.is_false(gate.admit(idr, _send(rx, 600), rx, OFFSET, 3, "h264"), "a stale keyframe is dropped too")
	rx += 33 * MS
	t.is_false(gate.admit(p, _send(rx, 30), rx, OFFSET, 3, "h264"),
		"a fresh inter frame after a drop waits for a keyframe")
	t.is_true(gate.is_awaiting_random_access(), "gate is waiting for a keyframe")
	t.is_true(gate.admit(idr, _send(rx, 30), rx, OFFSET, 3, "h264"), "a fresh keyframe resumes")
	t.is_true(gate.admit(p, _send(rx, 30), rx, OFFSET, 3, "h264"), "inter frames flow again")
	t.eq(gate.dropped_count, 3, "three units were dropped")
	t.eq(gate.stale_event_count, 1, "one stale episode")
	t.is_true(gate.admit(p, _send(rx, 20_000), rx, OFFSET, 3, "h264"),
		"an implausible age (bad sync) never drops")

	# HEVC keyframe detection.
	var hevc_gate := StaleFrameGate.new()
	hevc_gate.enabled = true
	t.is_false(hevc_gate.admit(_au(0x02), _send(rx, 500), rx, OFFSET, 3, "hevc"), "stale HEVC trail dropped")
	t.is_true(hevc_gate.admit(_au(0x26), _send(rx, 20), rx, OFFSET, 3, "hevc"), "fresh HEVC IDR resumes")

	# A wrong clock offset makes everything look stale: give up after 3 s.
	var bad := StaleFrameGate.new()
	bad.enabled = true
	var t0 := rx
	for i in 100:
		bad.admit(p, _send(t0 + i * 33 * MS, 400), t0 + i * 33 * MS, OFFSET, 3, "h264")
	t.is_true(bad.is_distrusted(), "persistent staleness disables the gate")
	t.is_true(bad.admit(p, _send(t0 + 4_000 * MS, 400), t0 + 4_000 * MS, OFFSET, 3, "h264"),
		"a distrusted gate admits")
	bad.reset()
	t.is_false(bad.is_distrusted(), "reset re-arms the gate")

	# HostSession enables the gate only for descriptor video from the ctrl host.
	var session = HostSessionScript.new()
	var view := FakeView.new()
	var tcp := FakeVideoHandler.new()
	var udp := FakeVideoHandler.new()
	session.video_view = view
	session.video_tcp_handler = tcp
	session.video_udp_handler = udp
	session._last_video_feed = {"port": 12345, "transport": "tcp"}
	session.connect_video("192.168.1.5", 63901)
	t.eq(view.stale_calls.back() if not view.stale_calls.is_empty() else [], [true, 150.0],
		"descriptor video enables stale-frame drop")
	session.connect_manual_video({"video_ip": "10.0.0.9", "video_port": 5000})
	t.eq(view.stale_calls.back() if not view.stale_calls.is_empty() else [], [false, 150.0],
		"a pinned endpoint on another machine disables it")
	session.release_video()
	t.eq(view.stale_calls.back() if not view.stale_calls.is_empty() else [], [false, 150.0],
		"handing the decoder to another transport disables it")
	view.free()
	tcp.free()
	udp.free()
	session.free()
