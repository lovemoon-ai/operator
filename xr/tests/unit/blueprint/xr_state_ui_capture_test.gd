extends RefCounted
## Every XrStateFrame carries `ui_capture`; a missing or malformed provider
## reports both hands idle. Hello advertises the hand-ops capabilities.

const CASE_ID := "blueprint.xr_state_ui_capture"
const SessionScript := preload("res://scripts/network/session.gd")

const IDLE := {
	"left": {"active": false, "since_ns": 0},
	"right": {"active": false, "since_ns": 0},
}


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	t.eq(XrStateSender.normalize_ui_capture(null), IDLE, "no provider state means both idle")
	t.eq(XrStateSender.normalize_ui_capture({}), IDLE, "empty state means both idle")
	t.eq(
		XrStateSender.normalize_ui_capture({
			"left": {"active": true, "since_ns": 123456789},
			"right": {"active": false, "since_ns": 0},
		}),
		{"left": {"active": true, "since_ns": 123456789}, "right": {"active": false, "since_ns": 0}},
		"a well-formed state passes through",
	)
	t.eq(
		XrStateSender.normalize_ui_capture({"left": {"active": true, "since_ns": 42.0}}),
		{"left": {"active": true, "since_ns": 42}, "right": {"active": false, "since_ns": 0}},
		"integral float since_ns is accepted as int and a missing side is idle",
	)
	for bad: Variant in [
		{"left": {"active": "yes", "since_ns": 1}},
		{"left": {"active": true, "since_ns": -1}},
		{"left": {"active": true, "since_ns": 1.5}},
		{"left": {"active": true}},
		{"left": true},
		[],
	]:
		t.eq(XrStateSender.normalize_ui_capture(bad), IDLE, "malformed %s is idle" % str(bad))
	t.eq(
		XrStateSender.normalize_ui_capture({"right": {"active": false, "since_ns": 99}}),
		IDLE,
		"an idle side always reports since_ns 0",
	)
	var sender := XrStateSender.new()
	t.eq(sender.ui_capture_snapshot(), IDLE, "an unset provider sends both hands inactive")
	sender.ui_capture_provider = func() -> Dictionary:
		return {"left": {"active": false, "since_ns": 0}, "right": {"active": true, "since_ns": 7}}
	t.eq(
		sender.ui_capture_snapshot(),
		{"left": {"active": false, "since_ns": 0}, "right": {"active": true, "since_ns": 7}},
		"the provider's state is reported",
	)
	sender.ui_capture_provider = func() -> Variant: return "broken"
	t.eq(sender.ui_capture_snapshot(), IDLE, "a provider returning a non-dictionary is idle")
	sender.free()
	var capabilities: Array = SessionScript.hello_payload()["capabilities"]
	t.contains(capabilities, "blueprint_hand_ops_v1", "Hello advertises blueprint_hand_ops_v1")
	t.contains(capabilities, "xr_state_ui_capture_v1", "Hello advertises xr_state_ui_capture_v1")
