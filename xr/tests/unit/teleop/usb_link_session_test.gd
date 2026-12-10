extends RefCounted
## Wired (USB) control-link owner: immediate first attempt, 1 -> 2 s
## back-off, give-up after 3 consecutive failed attempts, readiness (not socket open) resets
## it, no concurrent attempts or duplicate timers, operator Disconnect pauses
## and Connect resumes, superseded events are ignored.

const CASE_ID := "teleop.usb_link_session"
const UsbLinkSessionScript = preload("res://scripts/session/usb_link_session.gd")


class Recorder:
	extends RefCounted
	var attempts: Array[Dictionary] = []
	var drops: Array[String] = []
	var gave_up: Array[String] = []
	## Optional synchronous failure injected from inside the connect call, like
	## TcpHandler's "Failed to initiate connection".
	var fail_synchronously := false
	var session: Node

	func on_attempt(port: int, attempt: int) -> void:
		attempts.append({"port": port, "attempt": attempt})
		if fail_synchronously:
			session.call("on_transport_failed", "Failed to initiate connection: error 1")

	func on_drop(reason: String) -> void:
		drops.append(reason)

	func on_gave_up(reason: String) -> void:
		gave_up.append(reason)


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_test_first_attempt_and_backoff(t)
	_test_socket_open_is_not_ready(t)
	_test_ready_resets_backoff(t)
	_test_no_duplicate_timers_or_concurrency(t)
	_test_timeouts(t)
	_test_user_disconnect_and_resume(t)
	_test_restart_cancels_previous_intent(t)
	_test_synchronous_refusal(t)
	_test_invalid_port(t)


func _make() -> Array:
	var session: Node = UsbLinkSessionScript.new()
	var recorder := Recorder.new()
	recorder.session = session
	session.connect("attempt_requested", recorder.on_attempt)
	session.connect("drop_requested", recorder.on_drop)
	session.connect("gave_up", recorder.on_gave_up)
	return [session, recorder]


func _test_first_attempt_and_backoff(t: OperatorTestAssertions) -> void:
	var pair := _make()
	var session: Node = pair[0]
	var rec: Recorder = pair[1]
	t.is_false(bool(session.call("has_intent")), "a new owner has no intent")
	t.is_true(bool(session.call("start", 63901)), "a valid control port starts the intent")
	t.eq(rec.attempts.size(), 1, "the first attempt is immediate (no wait, no discovery)")
	t.eq(int(rec.attempts[0]["port"]), 63901, "the attempt targets the configured control port")
	t.eq(int(session.get("state")), UsbLinkSessionScript.State.CONNECTING, "first attempt is connecting")

	var expected_delays := [1.0, 2.0]
	for i in expected_delays.size():
		session.call("on_transport_failed", "Connection error")
		var delay: float = expected_delays[i]
		t.almost_eq(float(session.call("retry_remaining")), delay, 0.001,
			"failure %d waits %.0f s" % [i + 1, delay])
		var before := rec.attempts.size()
		session.call("tick", delay - 0.05)
		t.eq(rec.attempts.size(), before, "no attempt before the %.0f s back-off elapses" % delay)
		session.call("tick", 0.1)
		t.eq(rec.attempts.size(), before + 1, "exactly one attempt after the %.0f s back-off" % delay)
	t.eq(rec.gave_up.size(), 0, "two failed attempts keep retrying")
	session.call("on_transport_failed", "Connection error")
	t.eq(rec.gave_up, ["Connection error"] as Array[String], "the third failed attempt gives up once")
	t.eq(int(session.get("state")), UsbLinkSessionScript.State.STOPPED, "giving up stops the intent")
	t.eq(float(session.call("retry_remaining")), -1.0, "giving up leaves no pending retry")
	session.call("tick", 60.0)
	t.eq(rec.attempts.size(), 3, "no attempts after giving up")
	session.call("start", 63901)
	t.eq(rec.attempts.size(), 4, "Connect resumes with an immediate attempt")
	session.call("on_transport_failed", "Connection error")
	t.eq(rec.gave_up.size(), 1, "Connect starts a fresh failure count")
	session.free()


func _test_socket_open_is_not_ready(t: OperatorTestAssertions) -> void:
	var pair := _make()
	var session: Node = pair[0]
	session.call("start", 63901)
	session.call("on_transport_failed", "Connection error")
	session.call("tick", 1.1)
	# adb accepts the loopback socket even when nothing listens on the robot.
	session.call("on_transport_connected")
	t.eq(int(session.get("state")), UsbLinkSessionScript.State.HANDSHAKING,
		"an open socket is handshaking, not connected")
	t.is_false(bool(session.call("is_ready")), "an open socket is not reported ready")
	session.call("on_transport_failed", "robot-service disconnected")
	t.almost_eq(float(session.call("retry_remaining")), 2.0, 0.001,
		"an open-then-closed socket does not reset the back-off")
	session.free()


func _test_ready_resets_backoff(t: OperatorTestAssertions) -> void:
	var pair := _make()
	var session: Node = pair[0]
	var rec: Recorder = pair[1]
	session.call("start", 63901)
	for i in 2:
		session.call("on_transport_failed", "Connection error")
		session.call("tick", 3.1)
	session.call("on_transport_connected")
	session.call("mark_ready")
	t.is_true(bool(session.call("is_ready")), "descriptor acceptance makes the link ready")
	t.eq(String(session.get("last_failure")), "", "ready clears the last failure")
	var before := rec.attempts.size()
	session.call("tick", 30.0)
	t.eq(rec.attempts.size(), before, "a ready link makes no attempts")
	session.call("on_transport_failed", "robot-service disconnected")
	t.almost_eq(float(session.call("retry_remaining")), 1.0, 0.001,
		"an unexpected drop after success starts again at 1 s")
	session.call("tick", 1.1)
	t.eq(rec.attempts.size(), before + 1, "the dropped link is redialed automatically")
	session.free()


func _test_no_duplicate_timers_or_concurrency(t: OperatorTestAssertions) -> void:
	var pair := _make()
	var session: Node = pair[0]
	var rec: Recorder = pair[1]
	session.call("start", 63901)
	session.call("tick", 5.0)
	t.eq(rec.attempts.size(), 1, "no second attempt while one is in flight")
	session.call("on_transport_failed", "Connection error")
	# Late duplicates of the same failure (e.g. connection_failed followed by
	# disconnected) must not stack timers or advance the back-off.
	session.call("on_transport_failed", "Connection error")
	session.call("on_transport_failed", "robot-service disconnected")
	t.almost_eq(float(session.call("retry_remaining")), 1.0, 0.001,
		"duplicate failure events keep a single 1 s timer")
	session.call("tick", 1.1)
	t.eq(rec.attempts.size(), 2, "one timer produced one attempt")
	session.call("on_transport_connected")
	session.call("on_transport_connected")
	t.eq(int(session.get("state")), UsbLinkSessionScript.State.HANDSHAKING,
		"duplicate socket-open events are idempotent")
	session.free()


func _test_timeouts(t: OperatorTestAssertions) -> void:
	var pair := _make()
	var session: Node = pair[0]
	var rec: Recorder = pair[1]
	session.call("start", 63901)
	session.call("on_transport_connected")
	session.call("tick", UsbLinkSessionScript.HANDSHAKE_TIMEOUT_SEC - 0.1)
	t.eq(rec.drops.size(), 0, "the handshake gets the full single-attempt budget")
	session.call("tick", 0.2)
	t.eq(rec.drops.size(), 1, "a socket without a handshake is dropped once")
	t.eq(int(session.get("state")), UsbLinkSessionScript.State.WAITING,
		"a handshake timeout schedules a retry")
	# The drop's own disconnect event arrives while waiting and is ignored.
	session.call("on_transport_failed", "robot-service disconnected")
	t.almost_eq(float(session.call("retry_remaining")), 1.0, 0.001,
		"the teardown's disconnect does not stack another timer")
	session.call("tick", 1.1)
	t.eq(rec.attempts.size(), 2, "the next attempt follows the handshake timeout")
	session.call("tick", UsbLinkSessionScript.CONNECT_WATCHDOG_SEC + 0.1)
	t.eq(rec.drops.size(), 2, "a connect that never reports back is abandoned by the watchdog")
	session.call("tick", 2.1)
	t.eq(rec.attempts.size(), 3, "and retried")
	session.free()


func _test_user_disconnect_and_resume(t: OperatorTestAssertions) -> void:
	var pair := _make()
	var session: Node = pair[0]
	var rec: Recorder = pair[1]
	session.call("start", 63901)
	session.call("on_transport_failed", "Connection error")
	session.call("stop", true)
	t.eq(int(session.get("state")), UsbLinkSessionScript.State.STOPPED, "Disconnect stops the intent")
	t.is_false(bool(session.call("has_intent")), "a stopped link has no intent")
	t.eq(float(session.call("retry_remaining")), -1.0, "Disconnect cancels the pending retry")
	session.call("tick", 60.0)
	session.call("on_transport_failed", "robot-service disconnected")
	session.call("tick", 60.0)
	t.eq(rec.attempts.size(), 1, "no retries after an operator Disconnect")
	session.call("start", 63901)
	t.eq(rec.attempts.size(), 2, "Connect resumes with an immediate attempt")
	session.call("on_transport_failed", "Connection error")
	t.almost_eq(float(session.call("retry_remaining")), 1.0, 0.001,
		"a resumed intent starts its back-off from 1 s")
	session.call("stop", false)
	t.eq(int(session.get("state")), UsbLinkSessionScript.State.IDLE,
		"switching away leaves the owner idle")
	session.free()


func _test_restart_cancels_previous_intent(t: OperatorTestAssertions) -> void:
	var pair := _make()
	var session: Node = pair[0]
	var rec: Recorder = pair[1]
	session.call("start", 63901)
	session.call("on_transport_failed", "Connection error")
	var generation := int(session.get("generation"))
	session.call("start", 7002)
	t.ne(int(session.get("generation")), generation, "a new intent has a new generation")
	t.eq(rec.attempts.size(), 2, "a port change attempts immediately")
	t.eq(int(rec.attempts[-1]["port"]), 7002, "the new attempt uses the new port")
	session.call("tick", 1.5)
	t.eq(rec.attempts.size(), 2, "the previous intent's retry timer was cancelled")
	session.free()


func _test_synchronous_refusal(t: OperatorTestAssertions) -> void:
	var pair := _make()
	var session: Node = pair[0]
	var rec: Recorder = pair[1]
	rec.fail_synchronously = true
	session.call("start", 63901)
	t.eq(rec.attempts.size(), 1, "an immediately refused attempt is not repeated in the same call")
	t.eq(int(session.get("state")), UsbLinkSessionScript.State.WAITING,
		"an immediate refusal schedules a retry")
	session.call("tick", 1.1)
	t.eq(rec.attempts.size(), 2, "an immediate refusal is retried after 1 s")
	session.call("tick", 2.1)
	t.eq(rec.attempts.size(), 3, "then after 2 s")
	session.free()


func _test_invalid_port(t: OperatorTestAssertions) -> void:
	var pair := _make()
	var session: Node = pair[0]
	var rec: Recorder = pair[1]
	t.is_false(bool(session.call("start", 0)), "port 0 is rejected")
	t.is_false(bool(session.call("start", 65536)), "port 65536 is rejected")
	t.is_true(bool(session.call("start", 65535)), "port 65535 is accepted")
	t.is_true(bool(session.call("start", 1)), "port 1 is accepted")
	t.eq(rec.attempts.size(), 2, "only valid ports produce attempts")
	session.free()
