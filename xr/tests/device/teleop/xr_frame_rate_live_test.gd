extends RefCounted
## Actual OpenXR + configuration buttons + diagnostic SDK transport on-device.
const TeleopScene := preload("res://scenes/teleop_main.tscn")
const Policy := preload("res://scripts/xr/xr_frame_rate_policy.gd")
const OUTPUT := "/sdcard/Android/data/com.lovemoon.operator/files/test_results"
const RECEIPT := OUTPUT + "/xr_frame_rate_restart.json"


func run(ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var restart: bool = ctx["case"].case_id == "teleop.xr_frame_rate_restart"
	var previous_rate: int = Policy.load_rate()
	var expected := 72
	if restart:
		var marker: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECEIPT))
		if not t.is_true(marker is Dictionary, "prior live test saved restart evidence"):
			return
		expected = int(marker.get("selected_hz", 72))
		t.eq(previous_rate, expected, "new process loads prior UI selection")
	var teleop: Node = TeleopScene.instantiate()
	var host: String = str(teleop.call("_teleop_arg", "--operator-teleop-host", ""))
	var port: String = str(teleop.call("_teleop_arg", "--operator-teleop-port", ""))
	if not t.is_true(host == "127.0.0.1" and port == "34821",
			"explicit diagnostics-only localhost peer required"):
		teleop.free()
		return
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(teleop)
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	var deadline := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline and (
			XRFrameRate.available_rates.is_empty() or not bool(teleop.get("_xr_started"))
			or xr == null or xr.get_session_state() != OpenXRInterface.SESSION_STATE_FOCUSED):
		await tree.process_frame
	if not t.is_true(xr != null and xr.get_session_state() == OpenXRInterface.SESSION_STATE_FOCUSED,
			"headset must remain focused; complete system setup before cadence testing"):
		await _cleanup(teleop, tree)
		return
	if not t.is_true(not XRFrameRate.available_rates.is_empty(),
			"live OpenXR enumerates display refresh rates"):
		await _cleanup(teleop, tree)
		return
	var panel: TeleopSettingsPanel = teleop.get("_settings_panel")
	var buttons: Dictionary = panel.get("_xr_rate_buttons")
	t.log_line("LIVE available=%s selected=%d effective=%.1f" % [
		str(XRFrameRate.available_rates), XRFrameRate.selected_hz, XRFrameRate.effective_hz])
	for rate: int in Policy.RATES:
		var button: Button = buttons[rate]
		var supported: bool = Policy.supports(rate, XRFrameRate.available_rates)
		t.eq(button.disabled, not supported, "%d disabled state matches live capability" % rate)
		if not supported:
			var hints: Dictionary = panel.get("_xr_rate_hints")
			t.eq((hints[rate] as Label).text, panel.tr("UI_XR_RATE_DEVICE_UNSUPPORTED"),
				"unsupported mode has the product hint")
	if restart:
		t.eq(XRFrameRate.selected_hz, expected, "autoload retained the persisted selection")
		t.almost_eq(XRFrameRate.effective_hz, float(expected), 0.1,
			"restart reapplies the persisted display refresh rate")
		await _cleanup(teleop, tree)
		return
	var sender: XrStateSender = teleop.get("_xr_state_sender")
	var tcp: TcpHandler = teleop.get("_tcp_handler")
	deadline = Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline and (
			not tcp.is_connected_to_robot() or not bool(teleop.get("_sdk_mode"))):
		await tree.process_frame
	if not t.is_true(tcp.is_connected_to_robot() and bool(teleop.get("_sdk_mode")),
			"real diagnostic SDK descriptor accepted before counting frames"):
		await _cleanup(teleop, tree)
		return
	t.log_line("LIVE sender=%s suspended=%s paused=%s unfocused=%s tracking=%s" % [
		str(sender.is_sending()), str(teleop.get("_teleop_suspended")),
		str(teleop.get("_app_paused")), str(teleop.get("_app_unfocused")),
		str(sender.tracking_report())])
	var last_rate := previous_rate
	for rate: int in [72, 90]:
		if (buttons[rate] as Button).disabled:
			t.log_line("NOT TESTED %d Hz: current OpenXR session does not offer this mode" % rate)
			continue
		panel.select_group("display")
		panel.visible = true
		# Same pressed signal and save/apply handler as a headset pointer click.
		(buttons[rate] as Button).emit_signal("pressed")
		last_rate = rate
		deadline = Time.get_ticks_msec() + 5000
		while Time.get_ticks_msec() < deadline and absf(XRFrameRate.effective_hz - rate) > 0.1:
			await tree.process_frame
		t.eq(Policy.load_rate(), rate, "UI selection persists to the real ConfigFile")
		t.eq(XRFrameRate.selected_hz, rate, "UI choice owns the selected rate")
		t.almost_eq(XRFrameRate.effective_hz, float(rate), 0.1, "runtime applied the UI rate")
		await tree.create_timer(1.0).timeout
		var viewport: SubViewport = panel.get("_viewport")
		var picture: Image = viewport.get_texture().get_image()
		DirAccess.make_dir_recursive_absolute(OUTPUT)
		if picture != null and not picture.is_empty():
			t.eq(picture.save_png(OUTPUT + "/xr_frame_rate_%d.png" % rate), OK,
				"actual settings viewport screenshot saved")
		var sent := [0]
		var count := func(_id: int, _timestamp: int) -> void: sent[0] += 1
		sender.frame_sent.connect(count)
		panel.visible = false
		var begin_us := Time.get_ticks_usec()
		var begin_frame := Engine.get_process_frames()
		print("[XRFrameRateAcceptance] BEGIN rate=%d ticks_ns=%d" % [rate, begin_us * 1000])
		await tree.create_timer(30.0).timeout
		var end_us := Time.get_ticks_usec()
		var frames := Engine.get_process_frames() - begin_frame
		t.is_true(xr.get_session_state() == OpenXRInterface.SESSION_STATE_FOCUSED,
			"XR still focused at end of capture")
		t.is_true(absf(float(end_us - begin_us) / 1_000_000.0 - 30.0) < 1.0,
			"capture duration excludes system-pause interruptions")
		sender.frame_sent.disconnect(count)
		print("[XRFrameRateAcceptance] END rate=%d ticks_ns=%d render_frames=%d queued=%d" % [
			rate, end_us * 1000, frames, int(sent[0])])
		t.is_true(abs(int(sent[0]) - frames) <= 1,
			"connected xr_state queues exactly once per render frame",
			{"render_frames": frames, "queued": sent[0], "duration_us": end_us - begin_us})
	var receipt := FileAccess.open(RECEIPT, FileAccess.WRITE)
	if t.is_true(receipt != null, "restart receipt created"):
		receipt.store_string(JSON.stringify({"selected_hz": last_rate, "original_hz": previous_rate}))
		receipt.close()
	await _cleanup(teleop, tree)


func _cleanup(teleop: Node, tree: SceneTree) -> void:
	teleop.call("_stop_active_target")
	var discovery: Node = teleop.get("_host_discovery")
	discovery.call("stop_scan")
	var session: HostSession = teleop.get("_host_session")
	session.disconnect_all()
	teleop.queue_free()
	await tree.process_frame
	await tree.process_frame
