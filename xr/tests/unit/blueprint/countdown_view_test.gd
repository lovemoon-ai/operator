extends RefCounted
## Blueprint `countdown`: receipt-time extrapolation, slew, staleness and the
## outcome notice are pure Clock logic; the layer stacks above the system menu
## and is never an interaction target.

const CASE_ID := "blueprint.countdown"
const CountdownScript := preload("res://scripts/blueprint/countdown_view.gd")
const LayerOrder := preload("res://scripts/ui/composition_layer_order.gd")
const STALE_MS := 500.0
const OUTCOME_MS := 1200.0
const T0 := 10_000_000


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_check_math(t)
	_check_extrapolation_and_slew(t)
	_check_stale_and_hide(t)
	_check_invalid(t)
	_check_outcome(t)
	_check_layer(t)


func _update(clock: RefCounted, active: Variant, remaining: Variant, sample: Variant, now_us: int,
		outcome: Variant = "", outcome_text: Variant = "", total: Variant = 3000,
		outcome_ms: float = OUTCOME_MS) -> void:
	clock.call("update", active, remaining, total, sample, outcome, outcome_text, outcome_ms, STALE_MS, now_us)


func _eval(clock: RefCounted, now_us: int) -> Dictionary:
	return clock.call("evaluate", now_us, STALE_MS)


func _check_math(t: OperatorTestAssertions) -> void:
	t.eq(int(CountdownScript.CountdownMath.digit(0.0)), 0, "0 ms shows 0")
	t.eq(int(CountdownScript.CountdownMath.digit(1.0)), 1, "1 ms rounds up to 1")
	t.eq(int(CountdownScript.CountdownMath.digit(1000.0)), 1, "exactly one second shows 1")
	t.eq(int(CountdownScript.CountdownMath.digit(1001.0)), 2, "just over one second shows 2")
	t.almost_eq(float(CountdownScript.CountdownMath.pop_scale(0.0)), 1.0, 0.0001, "pop starts at scale 1")
	t.almost_eq(float(CountdownScript.CountdownMath.pop_scale(60.0)), 1.0 + CountdownScript.POP_SCALE, 0.0001, "pop peaks mid-way")
	t.almost_eq(float(CountdownScript.CountdownMath.pop_scale(120.0)), 1.0, 0.0001, "pop lasts 120 ms")
	t.is_true(bool(CountdownScript.CountdownMath.valid_sample(0)), "sample 0 is a valid token")
	t.is_true(bool(CountdownScript.CountdownMath.valid_sample(4.0)), "integral JSON float is a valid token")
	t.is_false(bool(CountdownScript.CountdownMath.valid_sample(2.5)), "fractional sample is invalid")
	t.is_false(bool(CountdownScript.CountdownMath.valid_sample(-1)), "negative sample is invalid")
	t.is_false(bool(CountdownScript.CountdownMath.valid_sample(null)), "missing sample is invalid")
	t.is_false(bool(CountdownScript.CountdownMath.valid_remaining(60001)), "remaining above 60 s is invalid")
	t.is_false(bool(CountdownScript.CountdownMath.valid_remaining(NAN)), "non-finite remaining is invalid")


func _check_extrapolation_and_slew(t: OperatorTestAssertions) -> void:
	var clock: RefCounted = CountdownScript.Clock.new()
	_update(clock, true, 3000, 1, T0)
	var state := _eval(clock, T0)
	t.eq(str(state["mode"]), "countdown", "first active sample shows immediately")
	t.almost_eq(float(state["shown_ms"]), 3000.0, 0.01, "shown starts at remaining_ms")
	t.eq(int(state["digit"]), 3, "digit is ceil(shown / 1000)")
	t.almost_eq(float(state["progress"]), 1.0, 0.0001, "progress ring is shown / total")
	state = _eval(clock, T0 + 400_000)
	t.almost_eq(float(state["shown_ms"]), 2600.0, 0.01, "shown extrapolates from local receipt time")
	# A new sample 50 ms off the displayed value slews over 200 ms.
	_update(clock, true, 2550, 2, T0 + 400_000)
	t.almost_eq(float(_eval(clock, T0 + 400_000)["shown_ms"]), 2600.0, 0.01, "small correction does not jump")
	t.almost_eq(float(_eval(clock, T0 + 500_000)["shown_ms"]), 2475.0, 0.01, "half-way through the slew")
	t.almost_eq(float(_eval(clock, T0 + 600_000)["shown_ms"]), 2350.0, 0.01, "slew converges after 200 ms")
	# A correction of 150 ms or more jumps.
	_update(clock, true, 1000, 3, T0 + 600_000)
	t.almost_eq(float(_eval(clock, T0 + 600_000)["shown_ms"]), 1000.0, 0.01, "large correction jumps")
	# Extrapolation floors at 0 and keeps showing until active=false.
	_update(clock, true, 100, 4, T0 + 700_000)
	state = _eval(clock, T0 + 1_100_000)
	t.eq(str(state["mode"]), "countdown", "0 keeps showing while active")
	t.almost_eq(float(state["shown_ms"]), 0.0, 0.0001, "shown never goes below 0")
	t.eq(int(state["digit"]), 0, "digit 0 at the deadline")
	var no_total: RefCounted = CountdownScript.Clock.new()
	_update(no_total, true, 2000, 1, T0, "", "", null)
	t.almost_eq(float(_eval(no_total, T0)["progress"]), -1.0, 0.0001, "no total_ms means no ring")


func _check_stale_and_hide(t: OperatorTestAssertions) -> void:
	var clock: RefCounted = CountdownScript.Clock.new()
	_update(clock, true, 3000, 1, T0)
	t.eq(str(_eval(clock, T0 + 500_000)["mode"]), "countdown", "still fresh at stale_after_ms")
	t.eq(str(_eval(clock, T0 + 501_000)["mode"]), "hidden", "hidden once no new sample for stale_after_ms")
	_update(clock, true, 3000, 1, T0 + 600_000)
	t.eq(str(_eval(clock, T0 + 600_000)["mode"]), "hidden", "an unchanged sample cannot revive a stale countdown")
	_update(clock, true, 2000, 2, T0 + 700_000)
	var state := _eval(clock, T0 + 700_000)
	t.eq(str(state["mode"]), "countdown", "a new sample after staleness shows again")
	t.almost_eq(float(state["shown_ms"]), 2000.0, 0.01, "re-shown countdown jumps (no slew from hidden)")
	clock.call("hide")
	t.eq(str(_eval(clock, T0 + 700_000)["mode"]), "hidden", "hide() (suspend / invisible) hides this frame")
	_update(clock, true, 2000, 2, T0 + 710_000)
	t.eq(str(_eval(clock, T0 + 710_000)["mode"]), "hidden", "resume with the same sample stays hidden")
	_update(clock, false, 2000, 3, T0 + 720_000)
	_update(clock, true, 1500, 4, T0 + 730_000)
	t.eq(str(_eval(clock, T0 + 730_000)["mode"]), "countdown", "a new active sample shows after resume")
	_update(clock, false, 1500, 5, T0 + 740_000)
	t.eq(str(_eval(clock, T0 + 740_000)["mode"]), "hidden", "active=false without outcome hides immediately")
	# Host updates may keep arriving while settings hide the countdown. Consume
	# their tokens without making them look freshly received on resume.
	var suspended: RefCounted = CountdownScript.Clock.new()
	_update(suspended, true, 3000, 1, T0)
	suspended.call("hide", 2)
	suspended.call("hide", 3)
	_update(suspended, true, 2000, 3, T0 + 2_000_000)
	t.eq(str(_eval(suspended, T0 + 2_000_000)["mode"]), "hidden",
		"resume cannot replay a sample consumed while suspended, even after its stale deadline")
	_update(suspended, true, 1900, 4, T0 + 2_010_000)
	t.eq(str(_eval(suspended, T0 + 2_010_000)["mode"]), "countdown",
		"a sample received after resume may display")
	t.almost_eq(float(_eval(suspended, T0 + 2_010_000)["shown_ms"]), 1900.0, 0.01,
		"the post-resume countdown starts from the newly published remaining time")


func _check_invalid(t: OperatorTestAssertions) -> void:
	for bad_remaining: Variant in [null, -1, 60001, NAN, "3000"]:
		var clock: RefCounted = CountdownScript.Clock.new()
		_update(clock, true, bad_remaining, 1, T0)
		t.eq(str(_eval(clock, T0)["mode"]), "hidden", "invalid remaining_ms %s hides" % str(bad_remaining))
	for bad_sample: Variant in [null, -1, 1.5, "1"]:
		var clock: RefCounted = CountdownScript.Clock.new()
		_update(clock, true, 3000, 1, T0)
		_update(clock, true, 3000, bad_sample, T0 + 10_000)
		t.eq(str(_eval(clock, T0 + 10_000)["mode"]), "hidden", "invalid sample %s hides" % str(bad_sample))
	var no_active: RefCounted = CountdownScript.Clock.new()
	_update(no_active, null, 3000, 1, T0)
	t.eq(str(_eval(no_active, T0)["mode"]), "hidden", "missing active hides")


func _check_outcome(t: OperatorTestAssertions) -> void:
	var clock: RefCounted = CountdownScript.Clock.new()
	_update(clock, true, 200, 1, T0)
	_update(clock, false, 0, 2, T0 + 100_000, "started", "")
	var state := _eval(clock, T0 + 100_000)
	t.eq(str(state["mode"]), "outcome", "outcome after a displayed countdown is shown")
	t.eq(str(state["outcome"]), "started", "outcome kind is reported for colour/default text")
	t.eq(str(state["text"]), "", "empty outcome_text falls back to the localized default")
	t.eq(str(_eval(clock, T0 + 1_200_000)["mode"]), "outcome", "outcome survives the stale timer for outcome_ms")
	t.eq(str(_eval(clock, T0 + 1_300_001)["mode"]), "hidden", "outcome ends after outcome_ms")

	var replaced: RefCounted = CountdownScript.Clock.new()
	_update(replaced, true, 1000, 1, T0)
	_update(replaced, false, 0, 2, T0 + 50_000, "cancelled", "已取消：追踪丢失")
	t.eq(str(_eval(replaced, T0 + 50_000)["text"]), "已取消：追踪丢失", "bound outcome_text is shown")
	_update(replaced, true, 3000, 3, T0 + 60_000)
	t.eq(str(_eval(replaced, T0 + 60_000)["mode"]), "countdown", "a new active countdown replaces the outcome")

	var unseen: RefCounted = CountdownScript.Clock.new()
	_update(unseen, false, 0, 7, T0, "started", "")
	t.eq(str(_eval(unseen, T0)["mode"]), "hidden", "outcome without a displayed countdown is not shown")

	var same_sample: RefCounted = CountdownScript.Clock.new()
	_update(same_sample, true, 1000, 1, T0)
	_update(same_sample, false, 0, 1, T0 + 10_000, "started", "")
	t.eq(str(_eval(same_sample, T0 + 10_000)["mode"]), "hidden", "outcome needs a new sample")

	var stale_first: RefCounted = CountdownScript.Clock.new()
	_update(stale_first, true, 1000, 1, T0)
	_update(stale_first, false, 0, 2, T0 + 600_000, "started", "")
	t.eq(str(_eval(stale_first, T0 + 600_000)["mode"]), "hidden", "outcome after a stale countdown is not shown")

	var disabled: RefCounted = CountdownScript.Clock.new()
	_update(disabled, true, 1000, 1, T0)
	_update(disabled, false, 0, 2, T0 + 10_000, "started", "", 3000, 0.0)
	t.eq(str(_eval(disabled, T0 + 10_000)["mode"]), "hidden", "outcome_ms 0 shows no notice")

	var suspended: RefCounted = CountdownScript.Clock.new()
	_update(suspended, true, 1000, 1, T0)
	_update(suspended, false, 0, 2, T0 + 10_000, "started", "")
	suspended.call("hide")
	t.eq(str(_eval(suspended, T0 + 10_000)["mode"]), "hidden", "suspend/clear drops a pending outcome")


func _check_layer(t: OperatorTestAssertions) -> void:
	t.eq(LayerOrder.COUNTDOWN, 22, "countdown layer order constant")
	t.is_true(LayerOrder.COUNTDOWN > LayerOrder.SYSTEM_INDICATOR, "countdown stacks above menu lamps")
	t.is_true(LayerOrder.COUNTDOWN > LayerOrder.SYSTEM_MENU, "countdown stacks above the system menu")
	var font_size := int(CountdownScript.Layer.digit_font_size())
	t.is_true(font_size > 240 and font_size < 320, "digits are about 6 degrees tall at 1.2 m")
	var layer: OpenXRCompositionLayer = CountdownScript.Layer.new()
	t.eq(layer.sort_order, LayerOrder.COUNTDOWN, "countdown layer uses LayerOrder.COUNTDOWN")
	t.is_false(layer.is_in_group(CompositionViewportUI.TARGET_GROUP), "countdown is never a ray target")
	t.is_false(bool(layer.call("captures_teleop_input")), "countdown never captures teleop input")
	t.is_false(bool(layer.call("is_interaction_target_visible")), "countdown never takes pointer hits")
	t.is_false(layer.visible, "countdown layer starts hidden")
	layer.free()
