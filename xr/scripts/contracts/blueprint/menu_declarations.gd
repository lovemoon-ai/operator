extends RefCounted
## Data only. Used both by validation and by the system-menu compositor.
## `contract` is the shared-`item_key` identity compared by every SDK; the
## presentation-only `display` fields (row text/title/detail bindings, order,
## style, intent and ack bindings) follow the canonical declaration instead.
static func entries(spec: Dictionary, primitive: Dictionary) -> Array[Dictionary]:
	if str(primitive.get("host", "")) != "system_menu":
		return []
	var properties := {}
	for key in primitive["properties"]:
		var field: Dictionary = primitive["properties"][key]
		if field.has("default"):
			properties[key] = field["default"]
	properties.merge(spec.get("properties", {}), true)
	var bindings: Dictionary = spec.get("bindings", {})
	var implementation := str(primitive.get("implementation", ""))
	var momentary := implementation == "menu_action"
	var result: Array[Dictionary] = []
	for event in primitive["events"]:
		var secondary: bool = event == "secondary_action"
		var action := str(properties.get("secondary_action" if secondary else "action", ""))
		if action.is_empty():
			continue
		var event_spec: Dictionary = primitive["events"][event]
		# toggle (boolean event), select (bound options) or text (free string).
		var kind := "action" if momentary else "toggle"
		if (primitive.get("bindings", {}) as Dictionary).has("options"):
			kind = "select"
		elif not momentary and str(event_spec.get("value_type", "")) == "string":
			kind = "text"
		var contract := {
			"action": action, "title": properties.get("title", ""), "kind": kind,
			"off": properties.get("secondary_text", "") if secondary else properties.get("locked_text", ""),
			"on": properties.get("secondary_text", "") if secondary else properties.get("unlocked_text", ""),
			"unavailable": properties.get("secondary_text", "") if secondary else properties.get("unavailable_text", ""),
			"value_binding": "" if secondary else bindings.get("value", ""),
			"available_binding": bindings.get("secondary_available" if secondary else "available", ""),
			"available_default": not secondary,
			"visible_binding": bindings.get("visible", ""), "visible_default": properties.get("visible", true),
			"detail_binding": bindings.get("detail", ""),
			# menu_select only: the row opens a choose-one dialog.
			"options_binding": bindings.get("options", ""), "empty": properties.get("empty_text", ""),
			"dialog_title": properties.get("dialog_title", ""), "confirm": properties.get("confirm_text", ""),
			"cancel": properties.get("cancel_text", ""),
			"user_overridable": spec.get("user_overridable", primitive.get("user_visibility_override", true)),
		}
		if kind == "text":
			# Free-text rows open an editor; they never merge with toggles.
			contract["placeholder"] = properties.get("placeholder", "")
			contract["max_length"] = int(properties.get("max_length", 0))
			contract["submit_text"] = properties.get("submit_text", "")
		result.append({
			"event": event, "item_key": str(properties.get("secondary_item_key" if secondary else "item_key", "")),
			"contract": contract,
			"display": {
				"kind": kind,
				"order": int(properties.get("order", 0)),
				"style": str(properties.get("style", "normal")),
				# menu_action: static text/detail defaults behind the bindings.
				"text": str(properties.get("text", "")) if momentary else "",
				"detail": str(properties.get("detail", "")) if momentary else "",
				# A bound `text` replaces the toggle's locked/unlocked text; the
				# controller_menu secondary row keeps its own secondary_text.
				"text_binding": "" if secondary else str(bindings.get("text", "")),
				"title_binding": str(bindings.get("title", "")),
				# controller_menu's `detail` keeps its original meaning (menu
				# bottom detail), so it is never a row subtitle.
				"subtitle_binding": "" if implementation == "controller_menu" else str(bindings.get("detail", "")),
				"menu_detail_binding": str(bindings.get("detail", "")) if implementation == "controller_menu" else "",
				"highlight_binding": str(bindings.get("highlight", "")),
				"intent_binding": str(bindings.get("intent", "")),
				"ack_sequence_binding": str(bindings.get("ack_sequence", "")),
				"ack_result_binding": str(bindings.get("ack_result", "")),
				"ack_text_binding": str(bindings.get("ack_text", "")),
			},
		})
	return result
