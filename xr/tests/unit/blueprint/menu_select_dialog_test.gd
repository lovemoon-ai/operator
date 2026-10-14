extends RefCounted

const CASE_ID := "blueprint.menu_select_dialog"
const DialogScript = preload("res://scripts/ui/menu_select_dialog.gd")
const LayerOrder = preload("res://scripts/ui/composition_layer_order.gd")


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var offered: Array[String] = ["Pick cup", "Open drawer"]
	t.eq(DialogScript.reconcile_selection(offered, "Open drawer", "Pick cup"), "Open drawer",
		"a selection that is still offered is kept")
	t.eq(DialogScript.reconcile_selection(offered, "Wipe table", "Pick cup"), "Pick cup",
		"a withdrawn selection falls back to the current value")
	t.eq(DialogScript.reconcile_selection(offered, null, "Wipe table"), null,
		"nothing is preselected when the current value is not offered")
	t.eq(DialogScript.page_count(0), 1, "an empty list still has one page")
	t.eq(DialogScript.page_count(DialogScript.PAGE_SIZE + 1), 2, "options beyond one page are paged")

	var dialog: Node3D = DialogScript.new()
	t.eq(dialog.get("sort_order"), LayerOrder.SYSTEM_MENU, "the dialog shares the system-menu layer")
	t.eq(int(dialog.call("get_interaction_priority")), LayerOrder.SYSTEM_MENU_INTERACTION_PRIORITY,
		"the dialog wins rays over content panels")
	var confirmed: Array[String] = []
	var cancelled: Array[bool] = []
	dialog.connect("confirmed", func(choice: String) -> void: confirmed.append(choice))
	dialog.connect("cancelled", func() -> void: cancelled.append(true))
	var token := {"component_id": "task", "generation": 1}
	var row := {
		"token": token, "title": "Task", "dialog_title": "Choose a task",
		"options": ["Pick cup", "Open drawer", "Wipe table"], "value": "Open drawer",
		"confirm_text": "Go", "cancel_text": "Back",
	}
	t.is_false(bool(dialog.call("is_open")), "the dialog starts closed")
	dialog.call("open", row, Transform3D.IDENTITY)
	t.is_true(bool(dialog.call("is_open")), "open shows the dialog")
	t.eq(dialog.call("token"), token, "the dialog remembers its source row")
	t.eq(dialog.call("selected"), "Open drawer", "the current value is preselected")
	t.eq((dialog.get("_title") as Label).text, "Choose a task", "dialog_title is shown")
	var confirm := dialog.get("_confirm") as Button
	var cancel := dialog.get("_cancel") as Button
	t.eq(confirm.text, "Go", "confirm_text labels Confirm")
	t.eq(cancel.text, "Back", "cancel_text labels Cancel")
	var options: Array = dialog.get("_option_buttons")
	t.is_true((options[1] as Button).button_pressed, "the preselected option is highlighted")
	t.is_false((options[3] as Button).visible, "unused option slots are hidden")
	(options[2] as Button).pressed.emit()
	t.eq(dialog.call("selected"), "Wipe table", "pressing an option selects it")
	row["options"] = ["Wipe table", "Pick cup"]
	dialog.call("update_row", row)
	t.eq(dialog.call("selected"), "Wipe table", "an options refresh keeps a still-offered selection")
	t.eq((options[0] as Button).text, "Wipe table", "an options refresh redraws the list")
	row["options"] = ["Pick cup"]
	dialog.call("update_row", row)
	t.eq(dialog.call("selected"), null, "a withdrawn selection with no offered value clears")
	t.is_true(confirm.disabled, "Confirm is disabled without a selection")
	confirm.pressed.emit()
	t.eq(confirmed.size(), 0, "Confirm without a selection emits nothing")
	(options[0] as Button).pressed.emit()
	t.is_false(confirm.disabled, "choosing an option enables Confirm")
	confirm.pressed.emit()
	t.eq(confirmed.size(), 1, "Confirm emits once")
	t.eq(confirmed[0] if not confirmed.is_empty() else "", "Pick cup", "Confirm emits the chosen option")
	cancel.pressed.emit()
	t.eq(cancelled.size(), 1, "Cancel asks the owner to close")
	dialog.call("close")
	t.is_false(bool(dialog.call("is_open")), "close forgets the source row")
	t.is_false(dialog.visible, "close hides the dialog")
	t.is_false(bool(dialog.call("is_interaction_target_visible")), "a closed dialog takes no rays")

	var many: Array[String] = []
	for index in range(DialogScript.PAGE_SIZE + 2):
		many.append("Task %d" % index)
	row["options"] = many
	row["value"] = many[DialogScript.PAGE_SIZE + 1]
	dialog.call("open", row, Transform3D.IDENTITY)
	t.eq(dialog.get("_page"), 1, "open shows the page holding the current value")
	t.is_true((dialog.get("_next") as Button).disabled, "the last page cannot advance")
	(dialog.get("_previous") as Button).pressed.emit()
	t.eq(dialog.get("_page"), 0, "the pager moves between pages")
	t.eq((options[0] as Button).text, "Task 0", "the first page lists the first options")
	row["options"] = ["", "Pick cup"]
	row["value"] = "Pick cup"
	dialog.call("open", row, Transform3D.IDENTITY)
	(options[0] as Button).pressed.emit()
	t.eq(dialog.call("selected"), "", "an empty-string option can be selected")
	t.is_false(confirm.disabled, "an empty-string selection enables Confirm")
	row["options"] = ["", "Open drawer"]
	row["value"] = "Open drawer"
	dialog.call("update_row", row)
	t.eq(dialog.call("selected"), "", "an offered empty-string selection survives updates")
	confirm.pressed.emit()
	t.eq(confirmed.size(), 2, "Confirm emits for the empty-string selection")
	t.eq(confirmed.back(), "", "Confirm preserves the empty-string event value")
	row["value"] = ""
	dialog.call("open", row, Transform3D.IDENTITY)
	t.is_false(confirm.disabled, "an offered empty current value is preselected")
	t.is_true((options[0] as Button).button_pressed, "the empty current value is highlighted")
	row["value"] = "missing"
	dialog.call("open", row, Transform3D.IDENTITY)
	t.eq(dialog.call("selected"), null, "a missing current value is distinct from an empty option")
	t.is_true(confirm.disabled, "an empty option does not imply a selection")
	t.is_false((options[0] as Button).button_pressed, "no option is highlighted without a selection")
	dialog.free()
