extends Node
## Session layer: the single owner of the wired (USB) Operator control-link
## intent. The headset reaches the robot through `adb reverse` on loopback, so
## the link has no discovery and nobody else re-dials it: this node decides
## when the next control connection attempt happens.
##
## Rules (hdeploy b77bc318 / requirement 2122d465):
##   - one intent at a time; `start()` attempts immediately;
##   - a failed / timed-out / dropped attempt waits 1 s, then 2 s, then 3 s
##     (cap); after MAX_FAILED_ATTEMPTS consecutive failed attempts the intent
##     stops (STOPPED) and `gave_up` sends the operator back to Settings;
##   - never two attempts in flight and never two pending retry timers;
##   - only protocol readiness (`mark_ready`) resets the back-off and the
##     failed-attempt count, an open
##     socket alone does not (adb accepts the loopback socket even when nothing
##     listens on the robot side);
##   - `stop()` (user Disconnect, switching link/scope/protocol/port, exit)
##     drops the intent, the pending retry and the in-flight attempt, so a
##     late event from the old socket cannot restart or overwrite anything.
##
## The node never touches sockets itself. The owner (Teleop mode) wires
## `attempt_requested` to its connect path and `drop_requested` to its
## teardown, and forwards transport events through the `on_*` methods. Time
## advances only through `tick()` (driven by `_process`), so a test can step
## it deterministically.

## Fired when the owner must open a new control connection (127.0.0.1:port).
## `attempt` counts attempts since the last `start()` (1 = first).
signal attempt_requested(port: int, attempt: int)
## Fired when the owner must tear the half-open control socket down (handshake
## timeout). Transport events emitted synchronously by that teardown are
## ignored because the state already left the attempt.
signal drop_requested(reason: String)
signal status_changed(state: int, detail: String)
## Fired once the intent stopped after MAX_FAILED_ATTEMPTS failed attempts.
signal gave_up(reason: String)

enum State {
	IDLE,        ## No USB intent (WiFi/Inside/XRT, or never started).
	CONNECTING,  ## TCP connect in flight (TcpHandler owns the connect timeout).
	HANDSHAKING, ## Socket open, waiting for the Operator DeviceDescriptor.
	READY,       ## Operator protocol ready (DeviceDescriptor accepted).
	WAITING,     ## Back-off before the next attempt.
	STOPPED,     ## The operator pressed Disconnect; no retries until Connect.
}

const HOST := "127.0.0.1"
const DEFAULT_CONTROL_PORT := 63901
## Telemetry is fixed for the wired link, independent of the control port.
const TELEMETRY_PORT := 63903
const RETRY_DELAYS_SEC: Array[float] = [1.0, 2.0, 3.0]
## Consecutive failed attempts (since start() or readiness) before giving up.
const MAX_FAILED_ATTEMPTS := 3
## Same budget as one TcpHandler connect attempt. A socket that opened but
## never produced a DeviceDescriptor within it is dropped and retried.
const HANDSHAKE_TIMEOUT_SEC := 10.0
## Watchdog for the connect phase only. TcpHandler normally reports its own
## 10 s timeout first; this just guarantees an attempt can never hang.
const CONNECT_WATCHDOG_SEC := 12.0

var state: State = State.IDLE
var port := DEFAULT_CONTROL_PORT
## Increments on every start()/stop(); lets callers detect a superseded intent.
var generation := 0
var attempts := 0
var last_failure := ""
var _retry_index := 0
var _failed_attempts := 0
var _retry_remaining := -1.0
var _handshake_remaining := -1.0
var _connect_remaining := -1.0


static func is_valid_port(value: int) -> bool:
	return value > 0 and value <= 65535


## True while the link wants to be up (connecting, handshaking, ready or
## waiting to retry). False when idle or stopped by the operator.
func has_intent() -> bool:
	return state != State.IDLE and state != State.STOPPED


func is_ready() -> bool:
	return state == State.READY


func is_attempt_in_flight() -> bool:
	return state == State.CONNECTING or state == State.HANDSHAKING


## Seconds until the next retry, or -1 when no retry is pending.
func retry_remaining() -> float:
	return _retry_remaining if state == State.WAITING else -1.0


## Explicit Connect (or the launch auto-connect of a saved USB link). Cancels
## anything pending for a previous intent and attempts immediately.
func start(control_port: int) -> bool:
	if not is_valid_port(control_port):
		return false
	_cancel_timers()
	generation += 1
	port = control_port
	attempts = 0
	_retry_index = 0
	_failed_attempts = 0
	last_failure = ""
	_attempt()
	return true


## Drops the intent. `user_requested` distinguishes an operator Disconnect
## (STOPPED: shown as "Disconnected") from a mode switch/exit (IDLE).
func stop(user_requested := false) -> void:
	_cancel_timers()
	generation += 1
	_retry_index = 0
	var next := State.STOPPED if user_requested else State.IDLE
	if state == next:
		return
	_set_state(next, "")


## The control socket opened. Not protocol-ready yet.
func on_transport_connected() -> void:
	if state != State.CONNECTING:
		return
	_connect_remaining = -1.0
	_handshake_remaining = HANDSHAKE_TIMEOUT_SEC
	_set_state(State.HANDSHAKING, "")


## The Operator handshake completed (DeviceDescriptor accepted).
func mark_ready() -> void:
	if state != State.CONNECTING and state != State.HANDSHAKING:
		return
	_handshake_remaining = -1.0
	_connect_remaining = -1.0
	_retry_index = 0
	_failed_attempts = 0
	last_failure = ""
	_set_state(State.READY, "")


## Connect failure, refusal, timeout or an established link going away.
## Ignored unless an attempt or a ready link is current: events emitted while
## waiting, idle or stopped belong to a socket this owner already gave up.
func on_transport_failed(reason: String) -> void:
	if state != State.CONNECTING and state != State.HANDSHAKING and state != State.READY:
		return
	_schedule_retry(reason)


func tick(delta: float) -> void:
	var step := maxf(delta, 0.0)
	match state:
		State.CONNECTING:
			_connect_remaining -= step
			if _connect_remaining <= 0.0:
				_schedule_retry("Connection timed out")
				drop_requested.emit("Connection timed out")
		State.HANDSHAKING:
			_handshake_remaining -= step
			if _handshake_remaining <= 0.0:
				_schedule_retry("handshake timed out")
				drop_requested.emit("handshake timed out")
		State.WAITING:
			_retry_remaining -= step
			if _retry_remaining <= 0.0:
				_attempt()


func _process(delta: float) -> void:
	tick(delta)


func _attempt() -> void:
	_retry_remaining = -1.0
	_handshake_remaining = -1.0
	_connect_remaining = CONNECT_WATCHDOG_SEC
	attempts += 1
	_set_state(State.CONNECTING, "")
	# A synchronous failure inside the owner's connect call lands in
	# on_transport_failed() and schedules the next retry by itself.
	attempt_requested.emit(port, attempts)


func _schedule_retry(reason: String) -> void:
	_handshake_remaining = -1.0
	_connect_remaining = -1.0
	last_failure = reason
	# A ready link going away is not a failed attempt; its redials are.
	if state != State.READY:
		_failed_attempts += 1
		if _failed_attempts >= MAX_FAILED_ATTEMPTS:
			generation += 1
			_retry_index = 0
			_retry_remaining = -1.0
			_set_state(State.STOPPED, reason)
			gave_up.emit(reason)
			return
	var delay := RETRY_DELAYS_SEC[mini(_retry_index, RETRY_DELAYS_SEC.size() - 1)]
	_retry_index = mini(_retry_index + 1, RETRY_DELAYS_SEC.size() - 1)
	_retry_remaining = delay
	_set_state(State.WAITING, reason)


func _cancel_timers() -> void:
	_retry_remaining = -1.0
	_handshake_remaining = -1.0
	_connect_remaining = -1.0


func _set_state(next: State, detail: String) -> void:
	state = next
	status_changed.emit(state, detail)
