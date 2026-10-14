extends RefCounted
## Real SDK host -> session -> Blueprint -> Teleop status on the headset.
## Run cicd/status_live_host.py with ports 34801/34811 (forward both via adb),
## then request this case with the first port in operator.teleop.host/port.
const CASE_ID := "teleop.status_live_host"
const TeleopScene = preload("res://scenes/teleop_main.tscn")
const ScreenshotTest = preload("res://tests/device/teleop/status_without_video_test.gd")


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var teleop := TeleopScene.instantiate()
	# Android GodotApp maps allowlisted intent extras to --operator-teleop-*
	# arguments. Use the production parser before attaching/starting the scene.
	var host: String = str(teleop.call("_teleop_arg", "--operator-teleop-host", ""))
	var port: String = str(teleop.call("_teleop_arg", "--operator-teleop-port", ""))
	if not t.is_true(host == "127.0.0.1" and port == "34801",
			"live case requires the explicit local SDK peer at 127.0.0.1:34801"):
		teleop.free()
		return
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(teleop)
	var status: TeleopStatusView
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		status = teleop.get("_teleop_status") as TeleopStatusView
		if status != null and status._status_state == "recording" and status._performance_text.begins_with("Host loop "):
			break
		await tree.process_frame
	if not t.is_true(status != null and status._status_state == "recording", "real host supplies recording state through the production session"):
		teleop.queue_free()
		return
	var video: LiveVideoView = teleop.get("_robot_view")
	var captures := ScreenshotTest.new()
	teleop.call("_on_display_options_changed", {"show_system_performance": true})
	await tree.process_frame
	t.is_true(status._status_bar.is_visible_in_tree(), "live host recording is visible without video")
	t.is_true(status._performance_panel.is_visible_in_tree(), "live host loop performance is visible when enabled")
	t.is_true(status._performance_text.begins_with("Host loop "), "performance is measured by the actual host loop")
	t.is_false(video.visible, "a no-video host does not show a placeholder")
	t.is_false(video._receiving_video, "no video frame is required for host status")
	t.eq(video._configured_width, 0, "status does not configure a nonexistent video feed")
	t.is_true(video._video_decoder == null, "status does not start a decoder for the no-video host")
	var before := status._status_text
	await tree.create_timer(0.8).timeout
	t.is_true(status._status_text != before, "recorded real-frame count updates independently of video")
	t.log_line("LIVE recording text=%s performance=%s" % [status._status_text, status._performance_text])
	await captures._capture(status, "live_recording", tree, t)
	teleop.call("_on_settings_button_pressed")
	await tree.process_frame
	t.is_true(status._status_bar.is_visible_in_tree(), "opening Settings preserves valid host status")
	before = status._status_text
	await tree.create_timer(0.8).timeout
	t.is_true(status._status_text != before, "Settings does not stop host state updates")
	teleop.call("_on_settings_close_requested")
	teleop.call("_on_display_options_changed", {"show_system_performance": false})
	t.is_false(status._performance_panel.visible, "real display-settings route hides performance without video")
	teleop.call("_on_display_options_changed", {"show_system_performance": true})
	for expected in ["finishing", "finished", "error"]:
		deadline = Time.get_ticks_msec() + 15000
		while Time.get_ticks_msec() < deadline and status._status_state != expected:
			await tree.process_frame
		t.eq(status._status_state, expected, "real recorder lifecycle reaches %s" % expected)
		t.is_true(status._status_bar.is_visible_in_tree(), "live %s message remains visible" % expected)
		t.log_line("LIVE %s text=%s performance=%s" % [expected, status._status_text, status._performance_text])
		await captures._capture(status, "live_%s" % expected, tree, t)
	deadline = Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline and status._local_notice.is_empty():
		await tree.process_frame
	t.eq(status._status_state, "", "host Blueprint clear invalidates actual recording state")
	t.eq(status._performance_text, "", "host Blueprint clear invalidates actual host FPS")
	await captures._capture(status, "live_clear", tree, t)
	deadline = Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline and status._local_notice != status.tr("UI_DISCONNECTED"):
		await tree.process_frame
	t.eq(status._local_notice, status.tr("UI_DISCONNECTED"), "real socket disconnect replaces old data with local connection truth")
	await captures._capture(status, "live_disconnected", tree, t)
	teleop.call("_connect_to_robot", "127.0.0.1", 34811)
	deadline = Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline and (status._status_state != "recording" \
			or not status._performance_text.begins_with("Host loop ")):
		await tree.process_frame
	t.eq(status._status_state, "recording", "a different real host sends fresh recording state")
	t.is_true(status._performance_text.begins_with("Host loop "), "new host supplies its own measured rate")
	t.is_true(status._local_notice.is_empty(), "valid current-session state clears the local notice")
	t.log_line("LIVE new host text=%s performance=%s" % [status._status_text, status._performance_text])
	await captures._capture(status, "live_new_host", tree, t)
	t.eq(status.get_child_count(), 2, "Settings and host replacement do not duplicate status components")
	teleop.call("_stop_active_target")
	var discovery: Node = teleop.get("_host_discovery")
	discovery.call("stop_scan")
	var session: HostSession = teleop.get("_host_session")
	session.disconnect_all()
	teleop.queue_free()
	await tree.process_frame
	await tree.process_frame
	t.is_false(is_instance_valid(status), "Teleop scene teardown releases all status components")
	t.log_line("Live SDK/recording/network/Settings lifecycle verified; physical input and wearer layout assessment remain separate.")
