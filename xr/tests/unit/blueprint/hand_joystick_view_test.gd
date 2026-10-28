extends RefCounted
## Blueprint `hand_joystick`: array validation, override resolution and the
## freshness / space-invalidation visibility rules.

const CASE_ID := "blueprint.hand_joystick"
const JoystickScript := preload("res://scripts/blueprint/hand_joystick_view.gd")
const T0 := 5_000_000


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_check_arrays(t)
	_check_resolve(t)
	_check_freshness(t)
	_check_configure(t)


func _check_arrays(t: OperatorTestAssertions) -> void:
	t.eq(JoystickScript.Logic.vector([1, 2.5, -3], 3), Vector3(1, 2.5, -3), "finite origin is accepted")
	t.eq(JoystickScript.Logic.vector([100000, 0, 0], 3), Vector3(100000, 0, 0), "magnitude 100000 is accepted")
	t.eq(JoystickScript.Logic.vector([100001, 0, 0], 3), null, "magnitude above 100000 is rejected")
	t.eq(JoystickScript.Logic.vector([NAN, 0, 0], 3), null, "NaN is rejected")
	t.eq(JoystickScript.Logic.vector([INF, 0, 0], 3), null, "infinity is rejected")
	t.eq(JoystickScript.Logic.vector([0, 0], 3), null, "wrong length is rejected")
	t.eq(JoystickScript.Logic.vector(["0", 0, 0], 3), null, "non-number is rejected")
	t.eq(JoystickScript.Logic.vector(null, 3), null, "missing array is rejected")
	t.eq(JoystickScript.Logic.vector([0.5, -0.25], 2), Vector3(0.5, -0.25, 0), "axes parse as two numbers")
	t.eq(JoystickScript.Logic.rotation([0, 0, 0, 0]), null, "zero quaternion is rejected")
	t.eq(JoystickScript.Logic.rotation([0, 0, 0, 1e-7]), null, "squared norm below 1e-12 is rejected")
	var q: Variant = JoystickScript.Logic.rotation([0, 0, 0, 2])
	t.is_true(q is Quaternion and (q as Quaternion).is_equal_approx(Quaternion.IDENTITY), "quaternion is normalized")
	t.eq(JoystickScript.Logic.rotation([0, 0, 1]), null, "quaternion needs four numbers")
	t.eq(JoystickScript.Logic.arrow_color(0.0), JoystickScript.COOL, "zero magnitude is cool")
	t.eq(JoystickScript.Logic.arrow_color(1.0), JoystickScript.WARM, "full magnitude is warm")


func _values(overrides: Dictionary = {}) -> Dictionary:
	var values := {
		"active": true,
		"origin": [0.1, 1.0, -0.3],
		"frame": [0, 0, 0, 1],
		"axes": [0.5, 2.0],
		"sample": 1,
	}
	values.merge(overrides, true)
	return values


func _check_resolve(t: OperatorTestAssertions) -> void:
	var properties := {"dead_zone_m": 0.02, "saturation_m": 0.1}
	var state: Dictionary = JoystickScript.Logic.resolve(_values(), properties)
	t.is_false(state.is_empty(), "valid joystick values resolve")
	t.eq(state["axes"], Vector2(0.5, 1.0), "axes are clamped to -1..1")
	t.is_true(bool(state["saturated"]), "|axes| >= 1 highlights the saturation ring")
	t.eq(state["displacement"], null, "displacement is optional")
	t.almost_eq(float(state["saturation_m"]), 0.1, 0.0001, "saturation defaults to the property")
	state = JoystickScript.Logic.resolve(_values({"saturation_m": 0.2, "dead_zone_m": 0.05}), properties)
	t.almost_eq(float(state["saturation_m"]), 0.2, 0.0001, "bound saturation_m overrides the property")
	t.almost_eq(float(state["dead_zone_m"]), 0.05, 0.0001, "bound dead_zone_m overrides the property")
	state = JoystickScript.Logic.resolve(_values({"saturation_m": 5.0}), properties)
	t.almost_eq(float(state["saturation_m"]), 0.1, 0.0001, "out-of-range override falls back")
	state = JoystickScript.Logic.resolve(_values({"saturation_m": 0.03, "dead_zone_m": 0.08}), properties)
	t.almost_eq(float(state["dead_zone_m"]), 0.03, 0.0001, "dead zone never exceeds saturation")
	state = JoystickScript.Logic.resolve(_values({"displacement": [0.02, 0, -0.05]}), properties)
	t.eq(state["displacement"], Vector3(0.02, 0, -0.05), "displacement parses")
	t.is_true(
		(JoystickScript.Logic.resolve(_values({"displacement": [NAN, 0, 0]}), properties) as Dictionary).is_empty(),
		"invalid displacement hides",
	)
	t.is_true(
		(JoystickScript.Logic.resolve(_values({"frame": [0, 0, 0, 0]}), properties) as Dictionary).is_empty(),
		"degenerate frame hides",
	)
	t.is_true(
		(JoystickScript.Logic.resolve(_values({"origin": [0, 1e6, 0]}), properties) as Dictionary).is_empty(),
		"out-of-range origin hides",
	)
	var missing_axes := _values()
	missing_axes.erase("axes")
	t.is_true((JoystickScript.Logic.resolve(missing_axes, properties) as Dictionary).is_empty(), "missing axes hides")


func _check_freshness(t: OperatorTestAssertions) -> void:
	var logic: RefCounted = JoystickScript.Logic.new()
	t.is_false(bool(logic.call("fresh", T0, 300.0)), "no sample yet is not fresh")
	t.is_false(bool(logic.call("observe_sample", -1, T0)), "negative token is ignored")
	t.is_true(bool(logic.call("observe_sample", 1, T0)), "first token is a change")
	t.is_true(bool(logic.call("fresh", T0 + 300_000, 300.0)), "fresh within stale_after_ms")
	t.is_false(bool(logic.call("fresh", T0 + 300_001, 300.0)), "stale after stale_after_ms")
	t.is_false(bool(logic.call("observe_sample", 1, T0 + 400_000)), "same token is not a change")
	t.is_false(bool(logic.call("fresh", T0 + 400_000, 300.0)), "same token does not refresh")
	t.is_true(bool(logic.call("observe_sample", 2, T0 + 400_000)), "new token refreshes")
	logic.call("invalidate_space")
	t.is_false(bool(logic.call("fresh", T0 + 400_000, 300.0)), "space change hides immediately")
	logic.call("observe_sample", 2, T0 + 410_000)
	t.is_false(bool(logic.call("fresh", T0 + 410_000, 300.0)), "a token from before the change stays hidden")
	logic.call("observe_sample", 3, T0 + 420_000)
	t.is_true(bool(logic.call("fresh", T0 + 420_000, 300.0)), "a token newer than the change shows again")


func _check_configure(t: OperatorTestAssertions) -> void:
	var properties := BlueprintContract.resolved_properties(
		{"type": "hand_joystick", "properties": {"side": "left"}}
	)
	var view: Node3D = JoystickScript.new()
	t.is_true(bool(view.call("configure", properties, null)), "left planar joystick configures")
	view.call("update_state", _values(), true)
	t.is_false(bool(view.call("is_showing")), "a joystick outside the scene tree never shows")
	view.free()
	var bad: Node3D = JoystickScript.new()
	t.is_false(
		bool(bad.call("configure", {"side": "middle", "mode": "planar"}, null)),
		"unknown side is rejected",
	)
	bad.free()
