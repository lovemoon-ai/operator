extends RefCounted
## Run on a headset with CAMERA/RECORD_AUDIO revoked to exercise real dialogs.
## Answer each system prompt (Allow or Deny); the suite must finish in one launch.
const CASE_ID := "device.permissions.first_install"
const TIMEOUT_MS := 120000


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var stage := Node3D.new()
	var origin := XROrigin3D.new()
	var camera := XRCamera3D.new()
	stage.add_child(origin)
	origin.add_child(camera)
	tree.root.add_child(stage)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0, 0, 0, 0)
	stage.add_child(world)
	var start_xr: XRToolsStartXR = load("res://scenes/operator_start_xr.tscn").instantiate()
	start_xr.enable_passthrough = true
	stage.add_child(start_xr)

	var runtime := PackedStringArray(["android.permission.CAMERA", "android.permission.RECORD_AUDIO"])
	var expected := runtime.duplicate()
	var results: Array = []
	var callback := func(permission: String, granted: bool) -> void:
		if expected.has(permission):
			results.append({"permission": permission, "granted": granted})
			print("OPERATOR_PERMISSION_RESULT permission=%s granted=%s" % [permission, granted])
	SystemPermissions.permission_result.connect(callback)
	# Submit duplicates too, as capture readiness is polled every frame.
	SystemPermissions.request_runtime(runtime)
	SystemPermissions.request_runtime(runtime)
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while results.size() < expected.size() and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	t.eq(results.size(), expected.size(), "all permission decisions arrive without restarting")
	for index in range(mini(results.size(), expected.size())):
		t.eq(results[index]["permission"], expected[index], "permission decisions preserve request order")
	# A repeated idle-time request must not reopen denied permissions.
	SystemPermissions.request_runtime(runtime)
	await tree.create_timer(1.0).timeout
	t.eq(results.size(), expected.size(), "readiness polling cannot duplicate permission dialogs")
	t.is_true(tree.root.use_xr, "XR renders while permission setup runs")
	t.is_true(tree.root.transparent_bg, "permission setup keeps the VST background transparent")
	var xr := XRServer.find_interface("OpenXR")
	t.eq(xr.environment_blend_mode, XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND,
		"permission setup keeps alpha-blend passthrough")
	SystemPermissions.permission_result.disconnect(callback)
	stage.queue_free()
	await tree.process_frame
