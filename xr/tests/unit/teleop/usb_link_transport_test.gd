extends RefCounted
## Wired (USB) media policy in HostSession and the persisted link settings:
## telemetry is TCP 63903 whatever the control port, video is the descriptor's
## TCP port on loopback only (never UDP, never discovery, never the manual
## override), and WiFi keeps its discovery-driven and strict-UDP behaviour.
## Settings round-trip through a scratch file, never the user's config.

const CASE_ID := "teleop.usb_link_transport"
const HostSessionScript = preload("res://scripts/session/host_session.gd")
const SettingsUI = preload("res://scripts/ui/teleop_settings_panel.gd")
const SCRATCH_PATH := "user://usb_link_transport_test.cfg"
const ProductUiOptions = preload("res://scripts/app/launcher/product_ui_options.gd")


class FakeVideoHandler:
	extends Node
	var connects: Array[Dictionary] = []
	var connected := false
	var host_name := ""
	var port_number := 0

	func connect_to_video_stream(host: String, port: int) -> void:
		connects.append({"host": host, "port": port})
		connected = true
		host_name = host
		port_number = port

	func disconnect_from_robot() -> void:
		connected = false

	func is_connected_to_robot() -> bool:
		return connected

	func get_host() -> String:
		return host_name

	func get_port() -> int:
		return port_number

	func get_total_received_bytes() -> int:
		return 0

	func set_codec(_codec: String) -> void:
		pass


class FakeCtrl:
	extends Node
	var host_name := "127.0.0.1"
	var port_number := 63901

	func is_connected_to_robot() -> bool:
		return true

	func get_host() -> String:
		return host_name

	func get_port() -> int:
		return port_number


class Probe:
	extends RefCounted
	var override_calls := 0
	var unavailable: Array[String] = []

	func override(_reconnecting: bool) -> bool:
		override_calls += 1
		return true

	func lookup(_ip: String, _pose_port: int) -> Dictionary:
		return {"telemetry_port": 64003, "video_port": 12999}

	func on_unavailable(reason: String) -> void:
		unavailable.append(reason)


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_test_usb_telemetry_port(t)
	_test_usb_video(t)
	_test_wifi_unchanged(t)
	_test_settings_persistence(t)
	_test_link_resolution(t)


func _session(probe: Probe) -> Array:
	var session = HostSessionScript.new()
	var tcp := FakeVideoHandler.new()
	var udp := FakeVideoHandler.new()
	var ctrl := FakeCtrl.new()
	session.tcp_handler = ctrl
	session.video_tcp_handler = tcp
	session.video_udp_handler = udp
	session.endpoint_lookup = probe.lookup
	session.video_override = probe.override
	session.video_unavailable.connect(probe.on_unavailable)
	return [session, tcp, udp, ctrl]


func _free(parts: Array) -> void:
	for part in parts:
		(part as Node).free()


func _test_usb_telemetry_port(t: OperatorTestAssertions) -> void:
	var probe := Probe.new()
	var parts := _session(probe)
	var session = parts[0]
	session.usb_link = true
	t.eq(session.telemetry_port_for("127.0.0.1", 63901), 63903, "USB telemetry is 63903 on the default port")
	t.eq(session.telemetry_port_for("127.0.0.1", 7001), 63903,
		"a custom USB control port does not move telemetry (no pose_port + 2)")
	session.prepare_endpoint("127.0.0.1", 7001)
	t.eq(session.active_telemetry_port, 63903, "the prepared USB endpoint uses telemetry 63903")
	session.active_telemetry_port = 63903
	session.on_endpoint_discovered("127.0.0.1", 63901, 64003)
	t.eq(session.active_telemetry_port, 63903, "a discovery announcement cannot retarget USB telemetry")
	_free(parts)


func _test_usb_video(t: OperatorTestAssertions) -> void:
	var probe := Probe.new()
	var parts := _session(probe)
	var session = parts[0]
	var tcp: FakeVideoHandler = parts[1]
	var udp: FakeVideoHandler = parts[2]
	session.usb_link = true

	session._last_video_feed = {"port": 63904, "transport": "tcp", "codec": "hevc"}
	session.connect_video("127.0.0.1", 63901)
	t.eq(probe.override_calls, 0, "USB never consults the manual video override")
	t.eq(tcp.connects.size(), 1, "USB video connects once over TCP")
	t.eq(tcp.connects[0] if not tcp.connects.is_empty() else {}, {"host": "127.0.0.1", "port": 63904},
		"USB video uses the descriptor TCP port on loopback")
	t.eq(udp.connects.size(), 0, "USB video never starts UDP")
	t.eq(session.active_video_transport, "tcp", "USB video transport is TCP")
	session.connect_video("127.0.0.1", 63901, true)
	t.eq(tcp.connects.size(), 1, "an already-connected USB stream is not churned")

	session._last_video_feed = {"port": 63904, "udp_port": 63905, "transport": "auto"}
	tcp.connected = false
	session.connect_video("127.0.0.1", 63901)
	t.eq(udp.connects.size(), 0, "an auto feed still stays off UDP over USB")
	t.eq(tcp.connects.size(), 2, "an auto feed connects its TCP port over USB")

	tcp.connected = false
	session._last_video_feed = {"port": 0, "udp_port": 63905, "transport": "udp"}
	session.connect_video("127.0.0.1", 63901)
	t.eq(tcp.connects.size(), 2, "a UDP-only feed is not guessed onto a TCP port")
	t.eq(udp.connects.size(), 0, "a UDP-only feed does not start UDP over USB")
	t.eq(probe.unavailable.size(), 1, "a feed without a TCP port is reported unavailable")

	session._last_video_feed = {"port": 63904, "udp_port": 63905, "transport": "udp"}
	session.connect_video("127.0.0.1", 63901)
	t.eq(udp.connects.size(), 0, "a strict UDP feed is unavailable over USB, not sent over UDP")
	t.eq(probe.unavailable.size(), 2, "a strict UDP feed is reported unavailable")

	session._last_video_feed = {}
	session.connect_video("127.0.0.1", 63901)
	t.eq(tcp.connects.size(), 2, "no descriptor feed means no video and no discovery fallback port")
	t.eq(probe.unavailable.size(), 3, "a missing feed is reported unavailable")
	t.eq(HostSessionScript.usb_video_tcp_port({"port": 70000}), 0, "out-of-range TCP ports are rejected")
	_free(parts)


func _test_wifi_unchanged(t: OperatorTestAssertions) -> void:
	var probe := Probe.new()
	var parts := _session(probe)
	var session = parts[0]
	t.eq(session.telemetry_port_for("192.168.1.5", 63901), 64003,
		"WiFi telemetry still follows discovery")
	session.endpoint_lookup = Callable()
	t.eq(session.telemetry_port_for("192.168.1.5", 7001), 7003,
		"WiFi telemetry still derives pose_port + 2 without discovery")
	session.connect_video("192.168.1.5", 63901)
	t.eq(probe.override_calls, 1, "WiFi keeps honouring the manual video override")
	var udp_feed := {"port": 12345, "udp_port": 12346, "transport": "udp"}
	t.eq(HostSessionScript.select_video_transport(udp_feed, "127.0.0.1"), "udp",
		"explicit WiFi UDP stays strict (unchanged)")
	t.eq(HostSessionScript.select_video_transport(udp_feed, "192.168.1.5"), "udp",
		"explicit WiFi UDP on a LAN host stays UDP")
	_free(parts)


func _write(values: Dictionary) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_PATH))
	var cfg := ConfigFile.new()
	for key in values:
		cfg.set_value(SettingsUI.SECTION, str(key), values[key])
	cfg.save(SCRATCH_PATH)


func _test_settings_persistence(t: OperatorTestAssertions) -> void:
	# Pin the build's default link: this case is about the file, not the preset.
	ProductUiOptions.overrides = {ProductUiOptions.TAG_DEFAULT_LINK_USB: false}
	t.is_true(SettingsUI.LINK_OPTION_KEYS.has("link"),
		"the link is a Connect-only key (Confirm/display saves never change it)")
	t.is_true(SettingsUI.LINK_OPTION_KEYS.has("usb_port"), "the USB control port is a Connect-only key")

	# A config written before the link choice existed keeps WiFi.
	_write({"target_scope": "outside", "ip": "127.0.0.1", "port": 63901})
	var legacy := SettingsUI.load_settings_from(SCRATCH_PATH)
	t.is_true(bool(legacy.get("loaded", false)), "a legacy confirmed link is loaded")
	t.eq(legacy.get("link"), "wifi", "a legacy config defaults to WiFi, even with a loopback address")
	t.eq(legacy.get("protocol"), "operator", "a legacy config keeps the Operator protocol")
	t.eq(legacy.get("usb_port"), 63901, "a legacy config gets the default USB control port")
	t.is_false(SettingsUI.is_usb_link(legacy), "a loopback WiFi address is never inferred to be USB")

	# Fresh install: no file at all.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_PATH))
	var fresh := SettingsUI.load_settings_from(SCRATCH_PATH)
	t.is_false(bool(fresh.get("loaded", true)), "a fresh install has no confirmed link")
	t.eq(fresh.get("link"), "wifi", "a fresh install defaults to WiFi")

	# Round trip through the real writer, as Connect does.
	var connect_options := {
		"target_scope": "outside",
		"link": "usb",
		"protocol": "xrobot_toolkit_v1",
		"ip": "192.168.1.50",
		"port": 63901,
		"usb_port": 7001,
	}
	BaseSettingsPanel.save_settings_to_config(
		SCRATCH_PATH, SettingsUI.SECTION, SettingsUI._default_options(), connect_options)
	var saved := SettingsUI.load_settings_from(SCRATCH_PATH)
	t.is_true(bool(saved.get("loaded", false)), "a Connect-saved USB link is a confirmed link")
	t.eq(saved.get("link"), "usb", "the USB link survives a restart")
	t.eq(saved.get("usb_port"), 7001, "the custom USB control port survives a restart")
	t.eq(saved.get("ip"), "192.168.1.50", "the WiFi address is preserved while USB is selected")
	t.eq(saved.get("port"), 63901, "the WiFi port is preserved while USB is selected")

	_write({"ip": "10.0.0.2", "link": " USB ", "usb_port": 70000})
	var damaged := SettingsUI.load_settings_from(SCRATCH_PATH)
	t.eq(damaged.get("link"), "usb", "the link value is normalized")
	t.eq(damaged.get("usb_port"), 63901, "an out-of-range USB port falls back to 63901")
	_write({"ip": "10.0.0.2", "link": "ethernet"})
	t.eq(SettingsUI.load_settings_from(SCRATCH_PATH).get("link"), "wifi",
		"an unknown link value falls back to WiFi")
	ProductUiOptions.overrides = {ProductUiOptions.TAG_DEFAULT_LINK_USB: true}
	_write({"target_scope": "outside", "ip": "192.168.1.50", "port": 63901})
	t.eq(SettingsUI.load_settings_from(SCRATCH_PATH).get("link"), "usb",
		"a build whose default link is USB applies it to configs without a link")
	ProductUiOptions.overrides = {}
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_PATH))


func _test_link_resolution(t: OperatorTestAssertions) -> void:
	var usb := SettingsUI.resolve_link_options({
		"target_scope": "outside",
		"link": "usb",
		"protocol": "xrobot_toolkit_v1",
		"ip": "192.168.1.50",
		"port": 63901,
		"usb_port": 7001,
	})
	t.eq(usb.get("ip"), "127.0.0.1", "USB connects to loopback")
	t.eq(usb.get("port"), 7001, "USB connects to its own control port")
	t.eq(usb.get("protocol"), "operator", "USB always uses the Operator protocol (PICO XRT default included)")
	var wifi := SettingsUI.resolve_link_options({
		"target_scope": "outside",
		"link": "wifi",
		"protocol": "xrobot_toolkit_v1",
		"ip": "192.168.1.50",
		"port": 63901,
		"usb_port": 7001,
	})
	t.eq(wifi.get("ip"), "192.168.1.50", "WiFi keeps its address")
	t.eq(wifi.get("protocol"), "xrobot_toolkit_v1", "WiFi keeps its protocol choice")
	var inside := SettingsUI.resolve_link_options({
		"target_scope": "inside", "link": "usb", "ip": "192.168.1.50", "port": 63901,
	})
	t.is_false(SettingsUI.is_usb_link(inside), "Inside Robot never uses the USB link")
	t.eq(inside.get("ip"), "192.168.1.50", "Inside options are not rewritten")
