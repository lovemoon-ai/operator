extends RefCounted
## Pure system-menu rules: ordering, danger pinning, paging, physical sizes,
## relayout lockout and acknowledgement feedback timing.

const CASE_ID := "blueprint.system_menu_layout"
const Layout = preload("res://scripts/ui/system_menu_layout.gd")


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_check_ordering(t)
	_check_paging(t)
	_check_geometry(t)
	_check_lockout(t)
	_check_acks(t)


static func _row(id: String, order: int = 0, kind: String = "toggle", style: String = "normal") -> Dictionary:
	return {
		"owner": "robot", "kind": kind, "style": style, "order": order,
		"token": {"runtime": 1, "generation": 1, "component_id": id, "event": "action"},
	}


static func _ids(rows: Array) -> Array:
	var result: Array = []
	for row_v: Variant in rows:
		result.append(str(((row_v as Dictionary)["token"] as Dictionary)["component_id"]))
	return result


func _check_ordering(t: OperatorTestAssertions) -> void:
	var rows: Array = [_row("rec", 10), _row("mode", 0), _row("ok", 20), _row("fail", 20), _row("early", -5)]
	t.eq(_ids(Layout.sort_rows(rows)), ["early", "mode", "rec", "ok", "fail"],
		"rows sort by order, then by declaration order")
	var with_danger: Array = [
		_row("mode"), _row("stop", 50, "action", "danger"), _row("stop2", 60, "action", "danger"), _row("rec", 10),
	]
	var arranged := Layout.arrange(with_danger)
	t.eq(_ids([arranged["danger"]]), ["stop"], "the first danger menu_action is pinned on top")
	t.eq(_ids(arranged["grid"] as Array), ["mode", "rec", "stop2"], "further danger rows join the sorted grid")
	t.is_false(Layout.is_danger(_row("toggle", 0, "toggle", "danger")), "only menu_action rows can be danger rows")
	t.is_true((Layout.arrange([_row("a")])["danger"] as Dictionary).is_empty(), "no danger row without one declared")


func _check_paging(t: OperatorTestAssertions) -> void:
	t.eq(Layout.page_count(6), 1, "six cells fit one screen")
	t.is_false(Layout.is_paged(6), "six cells need no paging")
	t.eq(Layout.grid_rows(5), 3, "five cells take three grid rows")
	t.eq(Layout.grid_rows(1), 1, "one cell takes one grid row")
	t.is_true(Layout.is_paged(7), "a seventh cell turns on paging")
	t.eq(Layout.page_count(7), 2, "paged screens hold four cells")
	t.eq(Layout.page_count(9), 3, "nine cells take three pages")
	t.eq(Layout.grid_rows(7), 3, "a paged grid keeps three rows, the last one for page controls")
	t.eq(Layout.page_slice(7, 1), [4, 3], "the second page shows the remaining three cells")
	t.eq(Layout.page_slice(7, 9), [4, 3], "an out-of-range page clamps to the last one")
	t.eq(Layout.page_slice(3, 0), [0, 3], "an unpaged grid shows every cell")


func _check_geometry(t: OperatorTestAssertions) -> void:
	var full := Layout.geometry(Layout.shape(4, true, 6))
	var size: Vector2i = full["size"]
	t.eq(size.x, roundi(Layout.PANEL_WIDTH_MM * Layout.PX_PER_MM), "viewport width maps to the 0.20 m panel")
	var slots: Dictionary = full["slots"]
	var mm := 1.0 / Layout.PX_PER_MM
	var danger: Rect2 = slots[Layout.DANGER_SLOT]
	t.almost_eq(danger.size.x * mm, 184.0, 0.5, "danger row is 184 mm wide")
	t.almost_eq(danger.size.y * mm, 44.0, 0.5, "danger row is 44 mm tall")
	var cell0: Rect2 = slots[&"robot_0"]
	var cell1: Rect2 = slots[&"robot_1"]
	var cell2: Rect2 = slots[&"robot_2"]
	t.almost_eq(cell0.size.x * mm, 86.0, 0.5, "cells are 86 mm wide")
	t.almost_eq(cell0.size.y * mm, 40.0, 0.5, "cells are 40 mm tall")
	t.almost_eq((cell1.position.x - cell0.end.x) * mm, 12.0, 0.5, "12 mm between columns")
	t.almost_eq((cell2.position.y - cell0.end.y) * mm, 12.0, 0.5, "12 mm between rows")
	t.almost_eq((cell0.position.y - danger.end.y) * mm, 12.0, 0.5, "12 mm below the danger row")
	t.almost_eq(cell0.position.x * mm, 8.0, 0.5, "8 mm side margin")
	var system0: Rect2 = slots[&"system_0"]
	var system1: Rect2 = slots[&"system_1"]
	t.almost_eq(system0.size.x * mm, 40.0, 0.5, "system buttons are about 40 mm wide")
	t.almost_eq(system0.size.y * mm, 28.0, 0.5, "system buttons are about 28 mm tall")
	t.almost_eq((system1.position.x - system0.end.x) * mm, 8.0, 0.5, "8 mm between system buttons")
	var last_cell: Rect2 = slots[&"robot_5"]
	t.is_true((system0.position.y - last_cell.end.y) * mm >= 20.0, "the system strip sits >= 20 mm below robot rows")
	t.is_true((full["divider"] as Rect2).has_area(), "robot and system areas are divided")
	var no_danger := Layout.geometry(Layout.shape(4, false, 2))
	t.eq(((no_danger["slots"] as Dictionary)[&"robot_0"] as Rect2).position, danger.position,
		"without a danger row the grid starts at the top")
	var fewer := Layout.geometry(Layout.shape(4, true, 2))
	t.eq(((fewer["slots"] as Dictionary)[Layout.DANGER_SLOT] as Rect2), danger,
		"the danger row keeps its position when the grid shrinks")
	var paged := Layout.geometry(Layout.shape(4, true, 9))
	var paged_slots: Dictionary = paged["slots"]
	t.is_true(paged_slots.has(Layout.PREVIOUS_SLOT) and paged_slots.has(Layout.NEXT_SLOT), "paging adds page controls")
	t.is_false(paged_slots.has(&"robot_4"), "a paged screen allocates four cells")
	t.eq((paged_slots[Layout.PREVIOUS_SLOT] as Rect2).position, cell2.position + Vector2(0, cell2.size.y + 12.0 * Layout.PX_PER_MM),
		"page controls take the last grid row")
	var compact := Layout.geometry(Layout.shape(2, false, 0))
	t.is_false((compact["divider"] as Rect2).has_area(), "no divider without robot rows")
	t.is_true((compact["size"] as Vector2i).y < size.y, "the panel without robot rows is shorter")
	t.is_true(Layout.full_height_ratio() > 1.0, "the full layout is taller than wide")


func _check_lockout(t: OperatorTestAssertions) -> void:
	var locks := {}
	var before := {&"danger": "stop@a", &"robot_0": "mode@b", &"robot_1": "rec@c"}
	t.is_false(Layout.apply_relayout(before, before.duplicate(), 1000, locks), "an unchanged layout is no relayout")
	var after := {&"danger": "stop@a", &"robot_0": "ok@b", &"robot_1": "mode@c", &"robot_2": "rec@d"}
	t.is_true(Layout.apply_relayout(before, after, 1000, locks), "inserted rows are a relayout")
	t.is_false(locks.has(&"danger"), "the danger row is never locked")
	t.is_true(Layout.slot_pressable(locks, &"danger", 1000), "the danger row is immediately pressable")
	t.is_false(Layout.slot_pressable(locks, &"robot_0", 1100), "a moved cell refuses presses at first")
	Layout.note_retreat(locks)
	t.is_false(Layout.slot_pressable(locks, &"robot_0", 1299), "a moved cell stays locked for 300 ms")
	t.is_true(Layout.slot_pressable(locks, &"robot_0", 1300), "after 300 ms and a retreat it is pressable")
	var locks2 := {}
	Layout.apply_relayout(before, after, 1000, locks2)
	t.is_false(Layout.slot_pressable(locks2, &"robot_1", 5000), "time alone does not unlock without a retreat")
	Layout.note_retreat(locks2)
	t.is_true(Layout.slot_pressable(locks2, &"robot_1", 5000), "a retreat after the lock time unlocks")
	var locks3 := {}
	var removed := {&"danger": "stop@a", &"robot_0": "mode@b"}
	t.is_true(Layout.apply_relayout(before, removed, 1000, locks3), "a removed row is a relayout")
	t.is_true(locks3.is_empty(), "cells that did not move are not locked")


func _check_acks(t: OperatorTestAssertions) -> void:
	var track := {}
	var row := {"ack_bound": true, "ack_emitted": 0, "ack_match": false}
	t.eq(Layout.ack_state(track, row, 0), "", "nothing pending before a press")
	row["ack_emitted"] = 5
	t.eq(Layout.ack_state(track, row, 100), "pending", "a press waits for its acknowledgement")
	t.eq(Layout.ack_state(track, row, 2099), "pending", "still waiting just before 2 s")
	t.eq(Layout.ack_state(track, row, 2100), "no_response", "no acknowledgement within 2 s shows no response")
	t.eq(Layout.ack_state(track, row, 4200), "", "no response clears afterwards")
	row["ack_emitted"] = 6
	t.eq(Layout.ack_state(track, row, 5000), "pending", "a new press restarts the track")
	row["ack_match"] = true
	row["ack_result"] = "accepted"
	row["ack_text"] = ""
	t.eq(Layout.ack_state(track, row, 5100), "accepted", "a matched acknowledgement is shown")
	t.eq(Layout.ack_state(track, row, 6299), "accepted", "accepted shows for 1.2 s")
	t.eq(Layout.ack_state(track, row, 6300), "", "accepted clears after 1.2 s")
	row = {"ack_bound": true, "ack_emitted": 7, "ack_match": false}
	Layout.ack_state(track, row, 7000)
	row["ack_match"] = true
	row["ack_result"] = "rejected"
	row["ack_text"] = "busy"
	t.eq(Layout.ack_state(track, row, 7100), "rejected", "rejected is shown")
	t.eq(str(track.get("text")), "busy", "the bound ack text is kept")
	t.is_true(bool(track.get("fresh", false)), "a new result is marked for one-shot error feedback")
	t.eq(Layout.ack_state(track, row, 9099), "rejected", "rejected shows for 2 s")
	t.eq(Layout.ack_state(track, row, 9100), "", "rejected clears after 2 s")
	row = {"ack_bound": true, "ack_emitted": 8, "ack_match": false}
	Layout.ack_state(track, row, 10000)
	row.merge({"ack_match": true, "ack_result": "deferred", "ack_text": ""}, true)
	t.eq(Layout.ack_state(track, row, 10100), "deferred", "deferred is shown")
	row["ack_result"] = "accepted"
	t.eq(Layout.ack_state(track, row, 11000), "accepted", "a later result for the same press replaces deferred")
	row = {"ack_bound": true, "ack_emitted": 9, "ack_match": false}
	Layout.ack_state(track, row, 20000)
	row.merge({"ack_match": true, "ack_result": "deferred"}, true)
	Layout.ack_state(track, row, 20000)
	t.eq(Layout.ack_state(track, row, 23000), "", "deferred clears after 3 s")
	row["ack_emitted"] = 0
	t.eq(Layout.ack_state(track, row, 23001), "", "a cleared emission (disconnect) drops the track")
	var unbound := {}
	t.eq(Layout.ack_state(unbound, {"ack_bound": false, "ack_emitted": 3}, 0), "",
		"a row without an ack binding only shows press feedback")
