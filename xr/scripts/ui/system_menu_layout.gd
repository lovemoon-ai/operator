extends RefCounted
## Pure logic of the system menu: row arrangement, physical layout, relayout
## lockout and acknowledgement feedback. No nodes, so it is unit-testable and
## shared by both presenters (palm touch and controller ray).

## Viewport pixels per physical millimetre in hands mode. The hands-mode quad is
## PANEL_WIDTH_MM wide, so the millimetre sizes below are the worn sizes.
const PX_PER_MM := 2.5
const PANEL_WIDTH_MM := 200.0
const MARGIN_MM := 8.0
const TITLE_TOP_MM := 4.0
const TITLE_HEIGHT_MM := 10.0
const CONTENT_TOP_MM := 18.0
const DANGER_SIZE_MM := Vector2(184.0, 44.0)
const CELL_SIZE_MM := Vector2(86.0, 40.0)
const GAP_MM := 12.0
const SYSTEM_SIZE_MM := Vector2(40.0, 28.0)
const SYSTEM_GAP_MM := 8.0
## Robot area to system buttons: divider + "System" heading, >= 20 mm.
const SECTION_GAP_MM := 22.0
const SYSTEM_HEADING_MM := 7.0
const DETAIL_GAP_MM := 4.0
const DETAIL_HEIGHT_MM := 16.0
const BOTTOM_MARGIN_MM := 6.0
const GRID_COLUMNS := 2
const GRID_MAX_ROWS := 3
## Cells on one screen when no paging is needed; with paging the last grid
## row becomes previous/next and a page holds PAGED_CELLS.
const GRID_CELLS := 6
const PAGED_CELLS := 4
const SYSTEM_SLOTS := 4

const DANGER_SLOT := &"danger"
const PREVIOUS_SLOT := &"previous"
const NEXT_SLOT := &"next"

const RELAYOUT_LOCK_MS := 300
const ACK_ACCEPTED_MS := 1200
const ACK_REJECTED_MS := 2000
const ACK_DEFERRED_MS := 3000
## A row binding ack_sequence that hears nothing within this shows "no response".
const ACK_TIMEOUT_MS := 2000
const ACK_NO_RESPONSE_MS := 2000


## Identity of a composed row, stable across text/value/availability changes
## and across menu generations of the same declaration.
static func row_identity(row: Dictionary) -> String:
	var token_v: Variant = row.get("token", {})
	var token: Dictionary = token_v as Dictionary if token_v is Dictionary else {}
	return "%s|%s|%s|%s" % [
		str(row.get("owner", "")), str(token.get("runtime", "")),
		str(token.get("component_id", "")), str(token.get("event", "")),
	]


static func is_danger(row: Dictionary) -> bool:
	return str(row.get("kind", "")) == "action" and str(row.get("style", "")) == "danger"


## Stable sort by (order, declaration order).
static func sort_rows(rows: Array) -> Array:
	var keyed: Array = []
	for index in range(rows.size()):
		var row_v: Variant = rows[index]
		var order := int((row_v as Dictionary).get("order", 0)) if row_v is Dictionary else 0
		keyed.append([order, index])
	keyed.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[0]) < int(b[0]) or (int(a[0]) == int(b[0]) and int(a[1]) < int(b[1])))
	var result: Array = []
	for key_v: Variant in keyed:
		result.append(rows[int((key_v as Array)[1])])
	return result


## At most one danger menu_action is pinned full-width on top; every other
## robot row (including further danger rows) goes into the sorted grid.
static func arrange(robot_rows: Array) -> Dictionary:
	var danger: Dictionary = {}
	var grid: Array = []
	for row_v: Variant in sort_rows(robot_rows):
		var row := row_v as Dictionary
		if danger.is_empty() and is_danger(row):
			danger = row
		else:
			grid.append(row)
	return {"danger": danger, "grid": grid}


static func is_paged(grid_count: int) -> bool:
	return grid_count > GRID_CELLS


static func cells_per_page(grid_count: int) -> int:
	return PAGED_CELLS if is_paged(grid_count) else GRID_CELLS


static func page_count(grid_count: int) -> int:
	if not is_paged(grid_count):
		return 1
	return ceili(float(grid_count) / float(PAGED_CELLS))


static func clamp_page(grid_count: int, page: int) -> int:
	return clampi(page, 0, page_count(grid_count) - 1)


## [first grid index, cell count] shown on `page`.
static func page_slice(grid_count: int, page: int) -> Array[int]:
	var per_page := cells_per_page(grid_count)
	var first := clamp_page(grid_count, page) * per_page
	return [first, clampi(grid_count - first, 0, per_page)]


static func grid_rows(grid_count: int) -> int:
	if grid_count <= 0:
		return 0
	if is_paged(grid_count):
		return GRID_MAX_ROWS
	return ceili(float(grid_count) / float(GRID_COLUMNS))


## Everything that changes the panel geometry. Pure state changes never do.
static func shape(system_count: int, has_danger: bool, grid_count: int) -> Dictionary:
	var rows := grid_rows(grid_count)
	var paged := is_paged(grid_count)
	return {
		"robot": has_danger or grid_count > 0,
		"danger": has_danger,
		"grid_rows": rows,
		"paged": paged,
		"cells": PAGED_CELLS if paged else rows * GRID_COLUMNS,
		"system": mini(SYSTEM_SLOTS, system_count),
	}


static func _px(rect_mm: Rect2) -> Rect2:
	return Rect2(
		Vector2(roundf(rect_mm.position.x * PX_PER_MM), roundf(rect_mm.position.y * PX_PER_MM)),
		Vector2(roundf(rect_mm.size.x * PX_PER_MM), roundf(rect_mm.size.y * PX_PER_MM)),
	)


## Viewport pixel layout for a shape: {"size", "slots" {StringName: Rect2},
## "title", "divider" (zero-size without robot rows), "system_heading", "detail"}.
static func geometry(layout_shape: Dictionary) -> Dictionary:
	var slots := {}
	var content_width := PANEL_WIDTH_MM - 2.0 * MARGIN_MM
	var y := CONTENT_TOP_MM
	var robot := bool(layout_shape.get("robot", false))
	var rows := int(layout_shape.get("grid_rows", 0))
	if bool(layout_shape.get("danger", false)):
		slots[DANGER_SLOT] = _px(Rect2(Vector2(MARGIN_MM, y), DANGER_SIZE_MM))
		y += DANGER_SIZE_MM.y + (GAP_MM if rows > 0 else 0.0)
	var cells := int(layout_shape.get("cells", 0))
	for index in range(cells):
		var column := index % GRID_COLUMNS
		var row := floori(float(index) / float(GRID_COLUMNS))
		slots[StringName("robot_%d" % index)] = _px(Rect2(_cell_origin(y, row, column), CELL_SIZE_MM))
	if bool(layout_shape.get("paged", false)):
		slots[PREVIOUS_SLOT] = _px(Rect2(_cell_origin(y, GRID_MAX_ROWS - 1, 0), CELL_SIZE_MM))
		slots[NEXT_SLOT] = _px(Rect2(_cell_origin(y, GRID_MAX_ROWS - 1, 1), CELL_SIZE_MM))
	if rows > 0:
		y += rows * CELL_SIZE_MM.y + (rows - 1) * GAP_MM
	var divider := Rect2()
	var heading_y := y
	if robot:
		divider = _px(Rect2(MARGIN_MM, y + 8.0, content_width, 0.8))
		heading_y = y + 11.0
		y += SECTION_GAP_MM
	else:
		y += SYSTEM_HEADING_MM + 2.0
	for index in range(int(layout_shape.get("system", 0))):
		slots[StringName("system_%d" % index)] = _px(Rect2(
			Vector2(MARGIN_MM + index * (SYSTEM_SIZE_MM.x + SYSTEM_GAP_MM), y), SYSTEM_SIZE_MM
		))
	y += SYSTEM_SIZE_MM.y + DETAIL_GAP_MM
	var detail := _px(Rect2(MARGIN_MM, y, content_width, DETAIL_HEIGHT_MM))
	y += DETAIL_HEIGHT_MM + BOTTOM_MARGIN_MM
	return {
		"size": Vector2i(roundi(PANEL_WIDTH_MM * PX_PER_MM), roundi(y * PX_PER_MM)),
		"slots": slots,
		"title": _px(Rect2(MARGIN_MM, TITLE_TOP_MM, content_width, TITLE_HEIGHT_MM)),
		"divider": divider,
		"system_heading": _px(Rect2(MARGIN_MM, heading_y, content_width, SYSTEM_HEADING_MM)),
		"detail": detail,
	}


static func _cell_origin(top: float, row: int, column: int) -> Vector2:
	return Vector2(
		MARGIN_MM + column * (CELL_SIZE_MM.x + GAP_MM),
		top + row * (CELL_SIZE_MM.y + GAP_MM),
	)


## Height of the largest layout, in panel widths: the panel top is anchored at
## half of it so a full menu sits where the previous centred panel did, and
## smaller layouts shrink from the bottom without moving the top rows.
static func full_height_ratio() -> float:
	var full: Dictionary = geometry(shape(SYSTEM_SLOTS, true, GRID_CELLS))
	var size: Vector2i = full["size"]
	return float(size.y) / float(size.x)


# --- Relayout lockout -------------------------------------------------------

## Compare slot occupants ("identity@rect" per slot) after a relayout. Every
## slot whose occupant or position changed (except the pinned danger row)
## refuses presses for RELAYOUT_LOCK_MS and until the finger retreats / the
## trigger is released. Returns true when anything changed, so the caller
## cancels the current touch or ray press.
static func apply_relayout(previous_ids: Dictionary, next_ids: Dictionary, now_ms: int,
		locks: Dictionary) -> bool:
	var changed := previous_ids.size() != next_ids.size()
	for slot_v: Variant in next_ids:
		if str(previous_ids.get(slot_v, "")) == str(next_ids[slot_v]):
			continue
		changed = true
		if StringName(slot_v) != DANGER_SLOT:
			locks[StringName(slot_v)] = {"until_ms": now_ms + RELAYOUT_LOCK_MS, "retreated": false}
	for slot_v: Variant in previous_ids:
		if not next_ids.has(slot_v):
			changed = true
			locks.erase(StringName(slot_v))
	return changed


## Finger beyond the release distance, or ray trigger released.
static func note_retreat(locks: Dictionary) -> void:
	for slot_v: Variant in locks:
		(locks[slot_v] as Dictionary)["retreated"] = true


static func slot_pressable(locks: Dictionary, slot: StringName, now_ms: int) -> bool:
	if slot == DANGER_SLOT or not locks.has(slot):
		return true
	var lock := locks[slot] as Dictionary
	if now_ms < int(lock.get("until_ms", 0)) or not bool(lock.get("retreated", false)):
		return false
	locks.erase(slot)
	return true


# --- Acknowledgement feedback -----------------------------------------------

## Advance one row's feedback track (mutated in place) from its composed row
## (ack_bound/ack_emitted/ack_match/ack_result/ack_text, see BlueprintRuntime)
## and return "", "pending", "accepted", "rejected", "deferred" or
## "no_response". A new emission restarts the track; a cleared emission
## (disconnect, replacement, suspension) drops it.
static func ack_state(track: Dictionary, row: Dictionary, now_ms: int) -> String:
	var emitted := int(row.get("ack_emitted", 0))
	if emitted != int(track.get("emitted", 0)):
		track.clear()
		track["emitted"] = emitted
		track["sent_ms"] = now_ms
	if emitted <= 0:
		return ""
	if bool(row.get("ack_match", false)):
		var result := str(row.get("ack_result", ""))
		var text := str(row.get("ack_text", ""))
		if result != str(track.get("result", "")) or text != str(track.get("text", "")):
			track["result"] = result
			track["text"] = text
			track["result_ms"] = now_ms
			track["fresh"] = true
	var result_state := str(track.get("result", ""))
	if not result_state.is_empty():
		var age := now_ms - int(track.get("result_ms", now_ms))
		var duration := ACK_ACCEPTED_MS
		if result_state == "rejected":
			duration = ACK_REJECTED_MS
		elif result_state == "deferred":
			duration = ACK_DEFERRED_MS
		return result_state if age < duration else ""
	if not bool(row.get("ack_bound", false)):
		return ""
	var waited := now_ms - int(track.get("sent_ms", now_ms))
	if waited < ACK_TIMEOUT_MS:
		return "pending"
	if waited < ACK_TIMEOUT_MS + ACK_NO_RESPONSE_MS:
		return "no_response"
	return ""
