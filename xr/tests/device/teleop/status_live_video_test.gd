extends RefCounted
## Actual SDK H.264 -> Android decoder -> presentation, alongside live host
## recording/performance. Requires status_live_host.py --with-video on Ubuntu.
const CASE_ID := "teleop.status_live_video"
const TeleopScene = preload("res://scenes/teleop_main.tscn")
const ScreenshotTest = preload("res://tests/device/teleop/status_without_video_test.gd")
const RunnerRoot = preload("res://scripts/test_support/runner/test_runner_root.gd")


func run(ctx: Dictionary, t: OperatorTestAssertions) -> void:
	await _run(ctx, t, false)


func run_manual(ctx: Dictionary, t: OperatorTestAssertions) -> void:
	await _run(ctx, t, true)


func _run(_ctx: Dictionary, t: OperatorTestAssertions, manual: bool) -> void:
	var host := RunnerRoot._arg_value(["--operator-teleop-host", "operator.teleop.host"])
	var port := RunnerRoot._arg_value(["--operator-teleop-port", "operator.teleop.port"])
	var protocol := RunnerRoot._arg_value(["--operator-teleop-protocol", "operator.teleop.protocol"])
	if not t.is_true(host == "127.0.0.1" and port == "34811" and protocol == "operator",
			"video case requires the explicit local SDK peer at 127.0.0.1:34811 with protocol=operator"):
		return
	var tree := Engine.get_main_loop() as SceneTree
	var teleop := TeleopScene.instantiate()
	tree.root.add_child(teleop)
	var status: TeleopStatusView
	var video: LiveVideoView
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		status = teleop.get("_teleop_status") as TeleopStatusView
		video = teleop.get("_robot_view") as LiveVideoView
		if status != null and video != null and status._status_state == "recording" \
				and video.is_receiving_video() and video._decoded_frame_count > 0 \
				and status._performance_text.begins_with("Host loop "):
			break
		await tree.process_frame
	if not t.is_true(status != null and video != null and video.is_receiving_video(),
			"actual SDK video source produces a decoded picture"):
		_cleanup(teleop)
		return
	if manual:
		teleop.call("_connect_configured_video", {
			"video_protocol": "operator_timed_h264",
			"video_ip": "127.0.0.1", "video_port": 34815, "video_sbs": false,
		}, false)
		deadline = Time.get_ticks_msec() + 15000
		while Time.get_ticks_msec() < deadline and not video.is_receiving_video():
			await tree.process_frame
		if not t.is_true(video.is_receiving_video() and video._decoded_frame_count > 0,
				"pinned manual endpoint decodes the actual H.264 stream"):
			_cleanup(teleop)
			return
	teleop.call("_on_video_visibility_requested", true)
	teleop.call("_on_display_options_changed", {"show_system_performance": true, "show_video_performance": true})
	await tree.process_frame
	await tree.process_frame
	t.is_true(video.visible, "a decoded frame and host visibility show the picture")
	t.is_true(video._decoded_frame_count > 0 and video._received_access_unit_count > 0, "real packets and decoder counters advance")
	t.eq(video._configured_width, 1280 if manual else 640, "video configuration matches the actual H.264 source dimensions")
	t.eq(status._status_state, "recording", "host recording state accompanies real video")
	t.is_true(status._performance_panel.is_visible_in_tree(), "host control performance remains separate from video diagnostics")
	var status_id := status._status_bar.get_instance_id()
	var performance_id := status._performance_panel.get_instance_id()
	var decoder_id := video._video_decoder.get_instance_id()
	var captures := ScreenshotTest.new()
	await captures._capture(status, "live_video_open", tree, t)

	for minimize in [false, true]:
		var before := status._status_text
		if minimize:
			teleop.call("_on_video_minimize_requested")
		else:
			teleop.call("_on_video_visibility_requested", false)
		await tree.create_timer(1.0).timeout
		t.is_false(video.visible, "hide/minimize keeps the actual picture hidden")
		t.is_true(status._status_bar.is_visible_in_tree(), "recording stays visible without the picture")
		t.is_true(status._status_text != before, "real recorded frame count keeps updating while video is hidden")
		t.eq(status._status_state, "recording", "hide/minimize does not stop the actual host recorder")
		t.is_true(status._status_bar.quad_size.x < 2.0, "hidden video uses the compact layout")
		await captures._capture(status, "live_video_minimized" if minimize else "live_video_hidden", tree, t)
		teleop.call("_on_video_visibility_requested", true)
		await tree.process_frame
		await tree.process_frame
		t.is_true(video.visible, "show restores the host-requested picture")
		t.eq(status._status_bar.get_instance_id(), status_id, "restore reuses the same status component")
		t.eq(status._performance_panel.get_instance_id(), performance_id, "restore reuses the same performance component")
		t.eq(video._video_decoder.get_instance_id(), decoder_id, "picture toggles do not restart the decoder")
		t.eq(status.get_child_count(), 2, "picture toggles never duplicate host status")

	await _control("pause", teleop, t)
	var before_stall := status._status_text
	var diagnostics: Label = video._performance_panel.get("_performance_label")
	deadline = Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline and diagnostics.text != video.tr("UI_VIDEO_PERFORMANCE_NO_DATA"):
		await tree.process_frame
	t.eq(diagnostics.text, video.tr("UI_VIDEO_PERFORMANCE_NO_DATA"), "actual source stall marks video diagnostics unavailable")
	# Blueprint state is published every 350 ms, independently of the video
	# diagnostics timer. Observe a real subsequent update before asserting.
	deadline = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and status._status_text == before_stall:
		await tree.process_frame
	t.is_true(status._status_text != before_stall, "host recording keeps updating during actual video loss")
	t.eq(status._status_state, "recording", "video loss does not reset recording state")
	t.is_true(status._performance_text.begins_with("Host loop "), "host loop data remains live during video loss")
	var session: HostSession = teleop.get("_host_session")
	t.is_true(session.is_connected_to_host(), "video stall preserves the independent business connection")
	if manual:
		await _verify_manual_reconnects(teleop, video, session, tree, t)
	else:
		session.video_tcp_handler.call("disconnect_from_robot")
		await tree.create_timer(0.8).timeout
	t.eq(status._status_state, "recording", "actual video socket disconnect does not invalidate business state")
	t.is_true(status._status_bar.is_visible_in_tree(), "recording remains visible across the actual video reconnect")
	await captures._capture(status, "live_video_stalled", tree, t)
	var drawn_before := video._drawn_frame_count
	await _control("resume", teleop, t)
	deadline = Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline and video._drawn_frame_count <= drawn_before:
		await tree.process_frame
	t.is_true(video._drawn_frame_count > drawn_before, "resuming the real source presents fresh decoded frames")
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and diagnostics.text == video.tr("UI_VIDEO_PERFORMANCE_NO_DATA"):
		await tree.process_frame
	t.is_false(diagnostics.text == video.tr("UI_VIDEO_PERFORMANCE_NO_DATA"), "fresh video restores current video measurements")
	t.is_false(diagnostics.text.contains("Host loop"), "video diagnostics do not reuse host control-loop data")
	t.eq(status._status_state, "recording", "resuming video does not reset recording")
	await captures._capture(status, "live_video_resumed", tree, t)
	t.log_line("LIVE_VIDEO packets=%d decoded=%d drawn=%d host=%s status=%s" % [
		video._received_access_unit_count, video._decoded_frame_count, video._drawn_frame_count,
		status._performance_text, status._status_text])
	teleop.call("_on_video_visibility_requested", true)
	_cleanup(teleop)
	await tree.process_frame
	await tree.process_frame
	t.is_false(is_instance_valid(status), "video test Teleop teardown releases all status components")
	if t.passed():
		t.log_line("Live H.264, hide/minimize/reopen, stall/socket-reconnect/resume and independent host state verified.")


func _verify_manual_reconnects(
	teleop: Node, video: LiveVideoView, session: HostSession,
	tree: SceneTree, t: OperatorTestAssertions
) -> void:
	var texture_parameter := "y_texture" if bool(video._shader_material.get_shader_parameter("use_yuv")) else "video_texture"
	var retained_texture: Variant = video._shader_material.get_shader_parameter(texture_parameter)
	var received_before := video._received_access_unit_count
	var drawn_before := video._drawn_frame_count
	t.is_true(retained_texture != null, "manual video has an actual displayed texture before loss")
	for attempt in range(3):
		# Cover both normal Blueprint presentation and the operator's preview.
		if attempt == 1:
			teleop.call("_begin_video_test", {})
		var preview_before := bool(teleop.get("_video_test_active"))
		session.video_tcp_handler.call("disconnect_from_robot")
		var stable := true
		var deadline := Time.get_ticks_msec() + 1400
		while Time.get_ticks_msec() < deadline:
			stable = stable and video.visible and video.is_receiving_video() \
				and video._configured_width == 1280 \
				and video._received_access_unit_count >= received_before \
				and video._drawn_frame_count >= drawn_before \
				and video._shader_material.get_shader_parameter(texture_parameter) == retained_texture \
				and bool(teleop.get("_video_test_active")) == preview_before
			await tree.process_frame
		t.is_true(stable, "manual retry %d keeps panel, texture, counters and preview on every frame" % attempt)
		t.is_true(bool(session.video_tcp_handler.call("is_connected_to_robot")),
			"manual retry %d establishes a real replacement TCP connection" % attempt)
		t.eq(int(session.video_tcp_handler.call("get_port")), 34815, "retry retains the pinned video port")
		if attempt == 1:
			teleop.call("_end_video_test")


func _control(action: String, owner: Node, t: OperatorTestAssertions) -> void:
	var request := HTTPRequest.new()
	request.timeout = 5.0
	owner.add_child(request)
	var code := request.request("http://127.0.0.1:34816/" + action, PackedStringArray(), HTTPClient.METHOD_POST)
	if t.eq(code, OK, "video-source control request starts"):
		var response: Array = await request.request_completed
		t.eq(response[0], HTTPRequest.RESULT_SUCCESS, "video-source control HTTP request completes")
		t.eq(response[1], 200, "owned host FFmpeg source accepts %s" % action)
	request.queue_free()


func _cleanup(teleop: Node) -> void:
	if teleop.get("_robot_control_sink") != null:
		teleop.call("_stop_active_target")
	var discovery: Node = teleop.get("_host_discovery")
	if discovery != null:
		discovery.call("stop_scan")
	var session: HostSession = teleop.get("_host_session")
	if session != null:
		session.disconnect_all()
	teleop.queue_free()
