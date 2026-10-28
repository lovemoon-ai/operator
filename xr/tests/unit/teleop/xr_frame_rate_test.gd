extends RefCounted
const CASE_ID := "teleop.xr_frame_rate"
const Policy := preload("res://scripts/xr/xr_frame_rate_policy.gd")


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	t.eq(Policy.normalize(50), 72, "invalid preference falls back to 72")
	for rate: int in Policy.RATES:
		t.eq(Policy.normalize(rate), rate, "valid preference survives normalization")
	t.is_true(Policy.supports(72, [60.0, 72.0, 90.0]), "PICO 72 offered")
	t.is_true(Policy.supports(90, [60.0, 72.0, 90.0]), "PICO 90 offered")
	t.is_false(Policy.supports(120, [60.0, 72.0, 90.0]), "PICO 120 disabled")
	t.is_true(Policy.supports(120, [72, 80, 90, 120]), "runtime offering 120 enables it")
	t.is_false(Policy.supports(80, [80.0]), "80 is not a UI choice")
	t.is_false(Policy.supports(72, []), "missing extension never invents capability")
	t.is_false(Policy.supports(72, ["72", 71.0]), "invalid capability values rejected")
	for hz: int in Policy.RATES:
		var previous := -1
		var sends := 0
		for frame: int in range(hz):
			if Policy.is_new_frame(frame, previous):
				sends += 1
				previous = frame
			t.is_false(Policy.is_new_frame(frame, previous), "same frame cannot send twice")
		t.eq(sends, hz, "every distinct render frame sends; SDK hint cannot gate it")
	var sender := XrStateSender.new()
	for sdk_hint: int in [1, 30, 72, 90, 120, 144]:
		sender.configure({"rate_hz": sdk_hint, "streams": ["head"], "body_rate_hz": 30})
		t.is_true(sender._tracking_sampler._tracking_every_frame,
			"SDK rate hint cannot restore independent tracking throttles")
	sender.free()
	var path := "user://xr_frame_rate_unit_test.cfg"
	DirAccess.remove_absolute(path)
	t.eq(Policy.load_rate(path), 72, "fresh install defaults to 72")
	var config := ConfigFile.new()
	config.set_value("settings", "ip", "example.invalid")
	config.set_value("settings", "show_vr_pose", true)
	t.eq(config.save(path), OK, "test preferences saved")
	for rate: int in Policy.RATES:
		t.eq(Policy.save_rate(rate, path), OK, "frame rate persisted")
		t.eq(Policy.load_rate(path), rate, "new ConfigFile reads persisted frame rate")
	t.eq(config.load(path), OK, "settings file reloads")
	t.eq(config.get_value("settings", "ip"), "example.invalid", "endpoint preserved")
	t.eq(config.get_value("settings", "show_vr_pose"), true, "other preference preserved")
	config.set_value("settings", Policy.KEY, 50)
	t.eq(config.save(path), OK, "old invalid preference saved")
	t.eq(Policy.load_rate(path), 72, "invalid saved rate defaults to 72")
	DirAccess.remove_absolute(path)
