extends Node3D
## Blueprint `countdown`: head-locked digits on the topmost composition layer.
##
## The host binds `remaining_ms` as of its own publish time plus a refresh
## token `sample`. Host and headset share no clock, so the headset records its
## local receipt time on every new sample and extrapolates from it
## (`Clock`). The view never acts on reaching 0 and emits no events.
##
## The layer is a direct child of the XROrigin3D (composition layers take their
## pose from the origin-local transform); this node only owns its lifetime and
## hides it the same frame it is disabled, suspended or freed.

const LayerOrder := preload("res://scripts/ui/composition_layer_order.gd")

const DISTANCE_M := 1.2
## Digit height as a visual angle at DISTANCE_M.
const DIGIT_ANGLE_DEG := 6.0
const SLEW_THRESHOLD_MS := 150.0
const SLEW_DURATION_MS := 200.0
const POP_MS := 120.0
const POP_SCALE := 0.18
const MAX_REMAINING_MS := 60000.0
const VIEWPORT_SIZE := Vector2i(640, 480)
const QUAD_WIDTH_M := 0.40
const RING_CENTER_PX := Vector2(320.0, 170.0)
const RING_RADIUS_PX := 150.0
const RING_WIDTH_PX := 7.0
const DIGIT_COLOR := Color(0.97, 0.98, 1.0, 1.0)
const RING_COLOR := Color(0.55, 0.82, 1.0, 0.95)
const OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.78)
const STARTED_COLOR := Color(0.30, 0.90, 0.48, 1.0)
const CANCELLED_COLOR := Color(1.0, 0.72, 0.20, 1.0)
const OUTCOMES := ["started", "cancelled"]


## Pure countdown state: extrapolation, slew, staleness and outcome notice.
## Times are Time.get_ticks_usec() values passed in by the caller.
class Clock:
	extends RefCounted

	var counting := false
	var outcome := ""
	var outcome_text := ""
	var _sample: Variant = null
	var _sample_us := 0
	var _remaining_ms := 0.0
	var _slew_offset_ms := 0.0
	var _total_ms := 0.0
	var _outcome_until_us := 0

	## Hide immediately but remember the last sample, so a later refresh with
	## the same token (resume, unrelated key change) cannot revive old data.
	func hide(sample: Variant = null) -> void:
		# Consume tokens received while disabled so resume cannot replay them
		# with a new receipt time; only a later sample may show again.
		if CountdownMath.valid_sample(sample):
			_sample = sample
		counting = false
		outcome = ""
		outcome_text = ""
		_outcome_until_us = 0

	func update(
		active: Variant,
		remaining_ms: Variant,
		total_ms: Variant,
		sample: Variant,
		outcome_value: Variant,
		outcome_text_value: Variant,
		outcome_ms: float,
		stale_after_ms: float,
		now_us: int,
	) -> void:
		if not CountdownMath.valid_sample(sample) or not active is bool:
			hide()
			return
		var was_counting: bool = counting and not _is_stale(now_us, stale_after_ms)
		var shown_before: float = shown_ms(now_us) if was_counting else -1.0
		var changed: bool = _sample == null or sample != _sample
		if changed:
			_sample = sample
			_sample_us = now_us
		if bool(active):
			outcome = ""
			outcome_text = ""
			_outcome_until_us = 0
			if not CountdownMath.valid_remaining(remaining_ms):
				counting = false
				return
			if not changed and not was_counting:
				counting = false # Stale/hidden data is never revived without a new sample.
				return
			if changed:
				var remaining := float(remaining_ms)
				_slew_offset_ms = 0.0
				if was_counting and absf(shown_before - remaining) < SLEW_THRESHOLD_MS:
					_slew_offset_ms = shown_before - remaining
				_remaining_ms = remaining
			_total_ms = float(total_ms) if CountdownMath.valid_remaining(total_ms) else 0.0
			counting = true
			return
		counting = false
		if not changed:
			return
		var kind: String = str(outcome_value) if outcome_value is String else ""
		if kind in OUTCOMES and was_counting and outcome_ms > 0.0:
			outcome = kind
			outcome_text = str(outcome_text_value) if outcome_text_value is String else ""
			_outcome_until_us = now_us + int(outcome_ms * 1000.0)
		elif kind != outcome:
			hide()

	## Presentation for this frame: {"mode": "hidden" | "countdown" | "outcome", ...}.
	func evaluate(now_us: int, stale_after_ms: float) -> Dictionary:
		if counting:
			if _is_stale(now_us, stale_after_ms):
				counting = false
				return {"mode": "hidden"}
			var shown := shown_ms(now_us)
			return {
				"mode": "countdown",
				"shown_ms": shown,
				"digit": CountdownMath.digit(shown),
				"progress": clampf(shown / _total_ms, 0.0, 1.0) if _total_ms > 0.0 else -1.0,
			}
		if not outcome.is_empty() and now_us < _outcome_until_us:
			return {"mode": "outcome", "outcome": outcome, "text": outcome_text}
		if not outcome.is_empty():
			hide()
		return {"mode": "hidden"}

	func shown_ms(now_us: int) -> float:
		var elapsed_ms := maxf(float(now_us - _sample_us) / 1000.0, 0.0)
		var slew := _slew_offset_ms * maxf(0.0, 1.0 - elapsed_ms / SLEW_DURATION_MS)
		return maxf(0.0, _remaining_ms - elapsed_ms + slew)

	func _is_stale(now_us: int, stale_after_ms: float) -> bool:
		return float(now_us - _sample_us) > stale_after_ms * 1000.0


class CountdownMath:
	static func valid_sample(sample: Variant) -> bool:
		return BlueprintContract.value_matches_type(sample, "integer") and float(sample) >= 0.0

	static func valid_remaining(value: Variant) -> bool:
		if not BlueprintContract.value_matches_type(value, "number"):
			return false
		var number := float(value)
		return number >= 0.0 and number <= MAX_REMAINING_MS

	static func digit(shown: float) -> int:
		return int(ceil(maxf(shown, 0.0) / 1000.0))

	## Digit scale `elapsed_ms` after a whole-second change.
	static func pop_scale(elapsed_ms: float) -> float:
		if elapsed_ms < 0.0 or elapsed_ms >= POP_MS:
			return 1.0
		return 1.0 + POP_SCALE * sin(PI * elapsed_ms / POP_MS)


class Ring:
	extends Control

	var progress := -1.0

	func _draw() -> void:
		if progress < 0.0:
			return
		draw_arc(RING_CENTER_PX, RING_RADIUS_PX, 0.0, TAU, 96, OUTLINE_COLOR, RING_WIDTH_PX + 6.0, true)
		draw_arc(RING_CENTER_PX, RING_RADIUS_PX, 0.0, TAU, 96, Color(1, 1, 1, 0.16), RING_WIDTH_PX, true)
		if progress > 0.0:
			draw_arc(RING_CENTER_PX, RING_RADIUS_PX, -PI * 0.5, -PI * 0.5 + TAU * progress,
				96, RING_COLOR, RING_WIDTH_PX, true)


## Non-interactive head-locked layer, no background plate. It leaves the
## interaction-target group, so rays, pokes and teleop capture never see it.
class Layer:
	extends CompositionViewportUI

	var ring: Ring
	var digit_label: Label
	var outcome_label: Label
	var text_label: Label
	var hint_label: Label

	func _init() -> void:
		_setup_viewport_layer(
			"CountdownViewport",
			VIEWPORT_SIZE,
			Vector2(QUAD_WIDTH_M, QUAD_WIDTH_M * float(VIEWPORT_SIZE.y) / float(VIEWPORT_SIZE.x)),
			LayerOrder.COUNTDOWN,
			1.0,
		)
		remove_from_group(TARGET_GROUP)
		interaction_priority = -1000
		visible = false
		ring = Ring.new()
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.position = Vector2.ZERO
		ring.size = Vector2(VIEWPORT_SIZE)
		_viewport.add_child(ring)
		digit_label = _label(digit_font_size(), DIGIT_COLOR, 16)
		digit_label.position = Vector2(0.0, RING_CENTER_PX.y - RING_RADIUS_PX)
		digit_label.size = Vector2(VIEWPORT_SIZE.x, RING_RADIUS_PX * 2.0)
		digit_label.pivot_offset = digit_label.size * 0.5
		outcome_label = _label(64, STARTED_COLOR, 12)
		outcome_label.position = digit_label.position
		outcome_label.size = digit_label.size
		text_label = _label(40, DIGIT_COLOR, 10)
		text_label.position = Vector2(0.0, RING_CENTER_PX.y + RING_RADIUS_PX + 12.0)
		text_label.size = Vector2(VIEWPORT_SIZE.x, 56.0)
		hint_label = _label(28, Color(0.86, 0.89, 0.92, 0.95), 8)
		hint_label.position = Vector2(0.0, text_label.position.y + 58.0)
		hint_label.size = Vector2(VIEWPORT_SIZE.x, 40.0)
		if _cursor:
			_cursor.visible = false

	func is_interaction_target_visible() -> bool:
		return false

	func accepts_pointer() -> bool:
		return false

	func captures_teleop_input() -> bool:
		return false

	func captures_teleop_scroll() -> bool:
		return false

	func update_pointer_from_ray(_ray_origin: Vector3, _ray_direction: Vector3) -> bool:
		return false

	## Offset from the layer centre to the digit centre, in metres (+Y up).
	static func digit_offset_m() -> Vector2:
		var metres_per_px := QUAD_WIDTH_M / float(VIEWPORT_SIZE.x)
		return Vector2(
			(RING_CENTER_PX.x - VIEWPORT_SIZE.x * 0.5) * metres_per_px,
			(VIEWPORT_SIZE.y * 0.5 - RING_CENTER_PX.y) * metres_per_px,
		)

	## Font size whose digit glyphs (~0.72 em) span DIGIT_ANGLE_DEG at DISTANCE_M.
	static func digit_font_size() -> int:
		var height_m := 2.0 * DISTANCE_M * tan(deg_to_rad(DIGIT_ANGLE_DEG * 0.5))
		var px_per_m := float(VIEWPORT_SIZE.x) / QUAD_WIDTH_M
		return int(round(height_m * px_per_m / 0.72))

	func _label(font_size: int, color: Color, outline: int) -> Label:
		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.clip_text = true
		label.add_theme_font_size_override("font_size", font_size)
		label.add_theme_color_override("font_color", color)
		label.add_theme_color_override("font_outline_color", OUTLINE_COLOR)
		label.add_theme_constant_override("outline_size", outline)
		_viewport.add_child(label)
		return label


var _clock := Clock.new()
var _origin: XROrigin3D
var _camera: XRCamera3D
var _layer: Layer
var _enabled := false
var _stale_after_ms := 500.0
var _outcome_ms := 1200.0
var _text := ""
var _cancel_hint := ""
var _last_digit := -1
var _pop_started_us := -1


func configure(properties: Dictionary, origin: XROrigin3D, camera: XRCamera3D) -> void:
	_origin = origin
	_camera = camera
	_stale_after_ms = clampf(float(properties.get("stale_after_ms", 500)), 100.0, 5000.0)
	_outcome_ms = clampf(float(properties.get("outcome_ms", 1200)), 0.0, 3000.0)


## Resolved property/binding values from BlueprintRuntime. `enabled` is
## `visible and not suspended`; false hides this frame.
func update_state(values: Dictionary, enabled: bool) -> void:
	_enabled = enabled
	var text_v: Variant = values.get("text", "")
	var hint_v: Variant = values.get("cancel_hint", "")
	_text = str(text_v) if text_v is String else ""
	_cancel_hint = str(hint_v) if hint_v is String else ""
	if not enabled:
		_clock.hide(values.get("sample", null))
		_hide_layer()
		return
	_clock.update(
		values.get("active", null),
		values.get("remaining_ms", null),
		values.get("total_ms", null),
		values.get("sample", null),
		values.get("outcome", ""),
		values.get("outcome_text", ""),
		_outcome_ms,
		_stale_after_ms,
		Time.get_ticks_usec(),
	)
	_render()


func tick(_delta: float) -> void:
	_render()


func is_showing() -> bool:
	return is_instance_valid(_layer) and _layer.visible


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_VISIBILITY_CHANGED:
			if not is_visible_in_tree():
				_clock.hide()
				_hide_layer()
		NOTIFICATION_EXIT_TREE, NOTIFICATION_PREDELETE:
			_clock.hide()
			_hide_layer()
			if is_instance_valid(_layer):
				_layer.queue_free()
			_layer = null


func _render() -> void:
	var now := Time.get_ticks_usec()
	if not _enabled or not is_inside_tree() or not is_visible_in_tree() or is_queued_for_deletion():
		_clock.hide()
		_hide_layer()
		return
	var state := _clock.evaluate(now, _stale_after_ms)
	var mode := str(state.get("mode", "hidden"))
	if mode == "hidden" or not _ensure_layer() or not _place_layer():
		_hide_layer()
		return
	if mode == "countdown":
		var digit := int(state["digit"])
		if _last_digit >= 0 and digit != _last_digit:
			_pop_started_us = now
		_last_digit = digit
		var pop_ms: float = float(now - _pop_started_us) / 1000.0 if _pop_started_us >= 0 else POP_MS
		_layer.digit_label.visible = true
		_layer.digit_label.text = str(digit)
		_layer.digit_label.scale = Vector2.ONE * CountdownMath.pop_scale(pop_ms)
		_layer.outcome_label.visible = false
		_set_ring(float(state["progress"]))
		_layer.text_label.text = _text
		_layer.text_label.visible = not _text.is_empty()
		_layer.hint_label.text = _cancel_hint
		_layer.hint_label.visible = not _cancel_hint.is_empty()
	else:
		_last_digit = -1
		var kind := str(state.get("outcome", ""))
		var text := str(state.get("text", ""))
		if text.is_empty():
			text = tr("UI_COUNTDOWN_STARTED") if kind == "started" else tr("UI_COUNTDOWN_CANCELLED")
		_layer.digit_label.visible = false
		_layer.outcome_label.visible = true
		_layer.outcome_label.text = text
		_layer.outcome_label.add_theme_color_override(
			"font_color", STARTED_COLOR if kind == "started" else CANCELLED_COLOR
		)
		_set_ring(-1.0)
		_layer.text_label.visible = false
		_layer.hint_label.visible = false
	_layer.visible = true


func _set_ring(progress: float) -> void:
	if is_equal_approx(_layer.ring.progress, progress):
		return
	_layer.ring.progress = progress
	_layer.ring.queue_redraw()


func _ensure_layer() -> bool:
	if is_instance_valid(_layer):
		return true
	if _origin == null or not _origin.is_inside_tree():
		return false
	_layer = Layer.new()
	_layer.name = "BlueprintCountdownLayer_%s" % name
	_origin.add_child(_layer)
	return true


func _place_layer() -> bool:
	if _camera == null or not _camera.is_inside_tree() or _origin == null or not _origin.is_inside_tree():
		return false
	var head := _camera.global_transform
	if not head.is_finite():
		return false
	var offset := Layer.digit_offset_m()
	var pose := head * Transform3D(Basis.IDENTITY, Vector3(-offset.x, -offset.y, -DISTANCE_M))
	_layer.transform = _origin.global_transform.affine_inverse() * pose
	return true


func _hide_layer() -> void:
	if is_instance_valid(_layer):
		_layer.visible = false
	_last_digit = -1
	_pop_started_us = -1
