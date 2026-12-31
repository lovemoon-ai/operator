extends RefCounted
## Teleop wiring of the wired (USB) link: a saved USB link launches straight
## into an Operator connection (no discovery window, no confirmation, even
## with show_on_launch and a PICO XRoboToolkit default), LAN discovery and old
## launch timers cannot touch it, automatic retries never re-arm the tracking
## safety latch, operator Disconnect pauses and Connect resumes, and switching
## link/port cancels the previous attempt.

const CASE_ID := "teleop.usb_link_controller"
const TeleopControllerScript = preload("res://scripts/app/modes/teleop_controller.gd")
const UsbLinkSessionScript = preload("res://scripts/session/usb_link_session.gd")


class FakeRobotSink:
	extends RobotControlSink
	var sending := false

	func configure_for_device(_descriptor: Dictionary) -> void:
		pass

	func set_sending(enabled: bool) -> void:
		sending = enabled

	func is_sending() -> bool:
		return sending


class FakeXrSender:
	extends XrStateSender
	var sending := false
	var rearms := 0

	func configure(_stream_config: Dictionary) -> void:
		pass

	func set_sending(enabled: bool) -> void:
		sending = enabled

	func is_sending() -> bool:
		return sending

	func rearm_tracking() -> void:
		rearms += 1


class FakeTcpHandler:
	extends Node
	var connected := false
	var state := 0  # TcpHandler.State.DISCONNECTED
	var disconnect_calls := 0

	func is_connected_to_robot() -> bool:
		return connected

	func get_state() -> int:
		return state

	func disconnect_from_robot() -> void:
		disconnect_calls += 1
		connected = false
		state = 0

	func get_host() -> String:
		return "127.0.0.1"

	func get_port() -> int:
		return 63901

	func get_total_received_bytes() -> int:
		return 0

	func get_total_sent_bytes() -> int:
		return 0


class FakeVideoHandler:
	extends Node

	func disconnect_from_robot() -> void:
		pass

	func is_connected_to_robot() -> bool:
		return false


class FakeCommandSender:
	extends CommandSender


class FakeOutsideTarget:
	extends Node
	var starts: Array = []
	var target_ready := false
	var failures := 0

	func start(options: Dictionary) -> void:
		starts.append(options.duplicate(true))

	func stop() -> void:
		target_ready = false

	func is_ready() -> bool:
		return target_ready

	func is_stopped() -> bool:
		return not target_ready

	func mark_transport_connected() -> void:
		pass

	func mark_transport_disconnected(_reason := "") -> void:
		target_ready = false

	func mark_connection_failed(_reason: String) -> void:
		failures += 1


class FakeXrtTarget:
	extends Node
	var starts: Array = []
	var control_enabled := false

	func start(options: Dictionary) -> void:
		starts.append(options.duplicate(true))

	func stop() -> void:
		pass

	func is_ready() -> bool:
		return false

	func set_control_enabled(enabled: bool) -> void:
		control_enabled = enabled


class FakeBlueprint:
	extends BlueprintRuntime

	func clear() -> void:
		pass

	func user_visibility_options() -> Array:
		return []


var _owned: Array = []


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_test_launch_bypasses_discovery(t)
	_test_retry_keeps_safety_latch(t)
	_test_discovery_cannot_preempt(t)
	_test_disconnect_and_resume(t)
	_test_switch_cancels_previous(t)
	_test_gives_up_to_settings(t)


func _make() -> Dictionary:
	var controller = TeleopControllerScript.new()
	var fx := {
		"controller": controller,
		"sink": FakeRobotSink.new(),
		"xr": FakeXrSender.new(),
		"tcp": FakeTcpHandler.new(),
		"command": FakeCommandSender.new(),
		"outside": FakeOutsideTarget.new(),
		"xrt": FakeXrtTarget.new(),
		"blueprint": FakeBlueprint.new(),
		"session": HostSession.new(),
		"usb": UsbLinkSessionScript.new(),
		"video_tcp": FakeVideoHandler.new(),
		"video_udp": FakeVideoHandler.new(),
		"discovery": HostDiscovery.new(),
	}
	var session: HostSession = fx["session"]
	session.tcp_handler = fx["tcp"]
	session.video_tcp_handler = fx["video_tcp"]
	session.video_udp_handler = fx["video_udp"]
	controller._robot_control_sink = fx["sink"]
	controller._xr_state_sender = fx["xr"]
	controller._tcp_handler = fx["tcp"]
	controller._command_sender = fx["command"]
	controller._outside_target = fx["outside"]
	controller._xrt_target = fx["xrt"]
	controller._blueprint_runtime = fx["blueprint"]
	controller._host_session = session
	controller._host_discovery = fx["discovery"]
	controller._usb_link = fx["usb"]
	var usb: Node = fx["usb"]
	usb.connect("attempt_requested", controller._on_usb_attempt_requested)
	usb.connect("drop_requested", controller._on_usb_drop_requested)
	usb.connect("status_changed", controller._on_usb_status_changed)
	usb.connect("gave_up", controller._on_usb_gave_up)
	(fx["discovery"] as HostDiscovery).endpoint_found.connect(session.on_endpoint_discovered)
	return fx


func _dispose(fx: Dictionary) -> void:
	for key in fx:
		var value: Variant = fx[key]
		if value is Node and is_instance_valid(value):
			(value as Node).free()


func _usb_starts(fx: Dictionary) -> Array:
	var out: Array = []
	for start_v in (fx["outside"] as FakeOutsideTarget).starts:
		var start: Dictionary = start_v
		if str(start.get("host", "")) == "127.0.0.1":
			out.append(start)
	return out


static func _usb_options(port := 63901) -> Dictionary:
	return {
		"loaded": true,
		"target_scope": "outside",
		"link": "usb",
		# A fresh PICO install defaults to XRoboToolkit; USB must still be Operator.
		"protocol": "xrobot_toolkit_v1",
		"ip": "192.168.1.50",
		"port": 63901,
		"usb_port": port,
		"show_on_launch": true,
	}


func _test_launch_bypasses_discovery(t: OperatorTestAssertions) -> void:
	var fx := _make()
	var controller = fx["controller"]
	var discovery: HostDiscovery = fx["discovery"]
	# Several WiFi services are broadcasting, including an XRoboToolkit one.
	discovery._on_robot_found("robot-a", "192.168.1.60", 63901, 12345, 63903, "robot_arm", "")
	discovery._on_robot_found("robot-b", "192.168.1.61", 63901, 12345, 63903, "robot_arm", "")
	discovery._on_xrt_host_found("192.168.1.62", 63901, 0)
	controller._begin_launch_window_with(_usb_options(7001))
	t.is_false(controller._launch_window_active, "a saved USB link opens no discovery window")
	t.is_false(controller._settings_menu_open, "a saved USB link does not stop on Settings (show_on_launch)")
	var starts := _usb_starts(fx)
	t.eq(starts.size(), 1, "launch makes exactly one immediate USB attempt")
	t.eq(int((starts[0] as Dictionary).get("port", 0)) if not starts.is_empty() else 0, 7001,
		"launch uses the saved USB control port")
	t.eq((fx["xrt"] as FakeXrtTarget).starts.size(), 0, "USB never starts the XRoboToolkit target")
	t.eq(controller._active_target, fx["outside"], "USB uses the Operator outside target")
	t.eq(str(controller._applied_options.get("protocol")), "operator", "the applied protocol is Operator")
	t.is_true((fx["session"] as HostSession).usb_link, "the host session runs the USB media policy")
	t.eq((fx["session"] as HostSession).active_telemetry_port, 63903,
		"telemetry is 63903 with a custom control port")
	t.eq((fx["xr"] as FakeXrSender).rearms, 1, "the initial launch attempt re-arms tracking once")
	_dispose(fx)


func _test_retry_keeps_safety_latch(t: OperatorTestAssertions) -> void:
	var fx := _make()
	var controller = fx["controller"]
	var usb: Node = fx["usb"]
	var xr: FakeXrSender = fx["xr"]
	var sink: FakeRobotSink = fx["sink"]
	var outside: FakeOutsideTarget = fx["outside"]
	controller._on_settings_applied(_usb_options())
	t.eq(xr.rearms, 1, "explicit Connect re-arms tracking")
	t.eq(_usb_starts(fx).size(), 1, "Connect attempts immediately")

	controller._active_target = outside
	controller._on_target_fault("connection_failed", "Connection error", outside)
	controller._on_connection_failed("Connection error")
	t.is_false(controller._settings_menu_open, "a refused USB attempt does not pop Settings")
	t.eq(int(usb.get("state")), UsbLinkSessionScript.State.WAITING, "a refused attempt waits to retry")
	t.is_false(controller._usb_status_text.is_empty(),
		"the local USB retry status is populated without video or a robot")
	usb.call("tick", 1.1)
	t.eq(_usb_starts(fx).size(), 2, "the retry reconnects without a manual Connect")

	# Socket opens (adb accepts), the robot side closes it: not connected.
	(fx["tcp"] as FakeTcpHandler).connected = true
	controller._on_connected()
	t.is_false(controller._link_active, "an open socket is not reported as an active link")
	(fx["tcp"] as FakeTcpHandler).connected = false
	controller._on_disconnected()
	usb.call("tick", 2.1)
	t.eq(_usb_starts(fx).size(), 3, "the 2 s retry follows")

	# Handshake completes; then the cable is pulled.
	(fx["tcp"] as FakeTcpHandler).connected = true
	controller._on_connected()
	outside.target_ready = true
	controller._on_target_ready({}, outside)
	t.is_true(bool(usb.call("is_ready")), "descriptor acceptance marks the USB link connected")
	controller._sync_stream_senders()
	t.is_true(sink.sending, "a ready link streams under the existing gates")
	(fx["tcp"] as FakeTcpHandler).connected = false
	controller._on_device_disconnected()
	controller._on_disconnected()
	t.is_false(sink.sending, "a dropped link stops sending immediately")
	t.is_false(xr.sending, "a dropped link stops XR state immediately")
	usb.call("tick", 1.1)
	t.eq(_usb_starts(fx).size(), 4, "after a successful session the redial starts at 1 s")
	t.is_false(sink.sending, "a retry attempt does not enable sending")
	t.eq(xr.rearms, 1, "automatic retries never re-arm the tracking safety latch")
	_dispose(fx)


func _test_discovery_cannot_preempt(t: OperatorTestAssertions) -> void:
	var fx := _make()
	var controller = fx["controller"]
	var discovery: HostDiscovery = fx["discovery"]
	var session: HostSession = fx["session"]
	# A WiFi discovery window was running when the operator chose USB.
	controller._launch_window_active = true
	controller._launch_window_token = 7
	controller._on_settings_applied(_usb_options())
	var before := _usb_starts(fx).size()
	controller._finalize_launch(7)
	t.eq(_usb_starts(fx).size(), before, "a stale launch-window timer is a no-op")
	t.is_false(controller._settings_menu_open, "a stale launch-window timer opens no confirmation")
	# A saved-looking WiFi endpoint appears and disappears.
	discovery._on_robot_found("robot-a", "127.0.0.1", 63901, 12345, 64003, "robot_arm", "")
	t.eq(session.active_telemetry_port, 63903, "a discovery announcement cannot retarget USB telemetry")
	discovery._on_robot_lost("robot-a", "127.0.0.1", 63901)
	t.eq(controller._active_target, fx["outside"], "discovery changes keep the USB target")
	t.eq((fx["outside"] as FakeOutsideTarget).starts.size(), before, "discovery triggers no connection")
	_dispose(fx)


func _test_disconnect_and_resume(t: OperatorTestAssertions) -> void:
	var fx := _make()
	var controller = fx["controller"]
	var usb: Node = fx["usb"]
	controller._on_settings_applied(_usb_options())
	controller._on_connection_failed("Connection error")
	controller._on_settings_disconnect_requested()
	t.eq(int(usb.get("state")), UsbLinkSessionScript.State.STOPPED, "Disconnect stops the USB intent")
	t.is_true(controller._usb_status_text.ends_with(controller.tr("UI_USB_STATE_DISCONNECTED")),
		"the local status reads Disconnected")
	var before := _usb_starts(fx).size()
	controller._on_connection_failed("Connection error")
	controller._on_disconnected()
	usb.call("tick", 30.0)
	t.eq(_usb_starts(fx).size(), before, "no retries after Disconnect, even from late socket events")
	controller._on_settings_applied(_usb_options())
	t.eq(_usb_starts(fx).size(), before + 1, "Connect resumes with an immediate attempt")
	_dispose(fx)


func _test_switch_cancels_previous(t: OperatorTestAssertions) -> void:
	var fx := _make()
	var controller = fx["controller"]
	var usb: Node = fx["usb"]
	var session: HostSession = fx["session"]
	controller._on_settings_applied(_usb_options(7001))
	controller._on_connection_failed("Connection error")
	controller._on_settings_applied(_usb_options(7002))
	var starts := _usb_starts(fx)
	t.eq(int((starts[-1] as Dictionary).get("port", 0)), 7002, "a port change connects the new port")
	usb.call("tick", 1.5)
	t.eq(_usb_starts(fx).size(), starts.size(), "the old port's retry timer is cancelled")

	controller._on_connection_failed("Connection error")
	var wifi := _usb_options()
	wifi["link"] = "wifi"
	wifi["protocol"] = "operator"
	controller._on_settings_applied(wifi)
	t.eq(int(usb.get("state")), UsbLinkSessionScript.State.IDLE, "switching to WiFi drops the USB intent")
	t.is_false(session.usb_link, "WiFi does not run the USB media policy")
	var outside: FakeOutsideTarget = fx["outside"]
	t.eq(str((outside.starts[-1] as Dictionary).get("host")), "192.168.1.50",
		"WiFi connects to its preserved address, not 127.0.0.1")
	var usb_count := _usb_starts(fx).size()
	controller._on_connection_failed("Connection error")
	usb.call("tick", 30.0)
	t.eq(_usb_starts(fx).size(), usb_count, "a late WiFi failure never revives the USB intent")
	t.eq(controller._usb_status_text, "", "WiFi shows no USB status")
	_dispose(fx)


## Relaunch with a saved USB link but no cable: after three failed attempts
## the operator is back on Settings instead of an endless retry.
func _test_gives_up_to_settings(t: OperatorTestAssertions) -> void:
	var fx := _make()
	var controller = fx["controller"]
	var usb: Node = fx["usb"]
	var panel := Node3D.new()
	controller._settings_panel = panel
	controller._begin_launch_window_with(_usb_options())
	t.is_false(controller._settings_menu_open, "launch starts the saved USB link without Settings")
	controller._on_connection_failed("Connection error")
	usb.call("tick", 1.1)
	controller._on_connection_failed("Connection error")
	usb.call("tick", 2.1)
	t.is_false(controller._settings_menu_open, "two failed attempts keep retrying")
	controller._on_connection_failed("Connection error")
	t.is_true(controller._settings_menu_open, "the third failed attempt opens Settings")
	t.is_true(panel.visible, "the settings page is shown")
	t.eq(int(usb.get("state")), UsbLinkSessionScript.State.STOPPED, "the USB intent is stopped")
	var before := _usb_starts(fx).size()
	usb.call("tick", 30.0)
	t.eq(_usb_starts(fx).size(), before, "no further attempts after giving up")
	panel.free()
	_dispose(fx)
