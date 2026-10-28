extends RefCounted
## Device coverage for the Teleop settings "Startup" group on the real
## composition-viewport page: the Inside/Outside, Protocol and WiFi/USB rows
## stay on the page but are hidden by default with their values fixed
## (Outside / Operator / WiFi); each Startup switch shows its row, the row then
## keeps the operator's choice, and switching it off again restores the fixed
## value. The direct-entry switch relabels Back as "Exit app".

const CASE_ID := "teleop.choice_rows"
const StartupPreferences := preload("res://scripts/app/launcher/startup_preferences.gd")
const SCRATCH_STARTUP := "user://teleop_choice_rows_startup.cfg"


class TestPanel:
	extends TeleopSettingsPanel

	const PREFERENCES_PATH := "user://teleop_choice_rows_test.cfg"

	func _settings_path() -> String:
		return PREFERENCES_PATH

	func _save_settings(_options: Dictionary) -> Error:
		return OK


const SAVED := {
	"target_scope": "inside",
	"protocol": "xrobot_toolkit_v1",
	"link": "usb",
	"ip": "192.168.1.50",
	"port": 63901,
	"usb_port": 7001,
}


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if not t.is_true(tree != null, "a scene tree is available"):
		return
	StartupPreferences.path_override = SCRATCH_STARTUP
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_STARTUP))
	var panel := TestPanel.new()
	tree.root.add_child(panel)
	panel.set_options(SAVED)

	var rows := ["_scope_row", "_protocol_row", "_link_row"]
	for row_name in rows:
		var row: Control = panel.get(row_name)
		t.is_true(row != null and not row.visible, "%s stays on the page but is hidden by default" % row_name)
	var options: Dictionary = panel.get_options()
	t.eq(options.get("target_scope"), "outside", "hidden Inside/Outside means Outside")
	t.eq(options.get("protocol"), "operator", "hidden protocol means Operator")
	t.eq(options.get("link"), "wifi", "hidden link means WiFi")

	var scope_toggle: CheckButton = panel.get("_show_scope_toggle")
	var protocol_toggle: CheckButton = panel.get("_show_protocol_toggle")
	var link_toggle: CheckButton = panel.get("_show_link_toggle")
	var direct_toggle: CheckButton = panel.get("_direct_entry_toggle")
	if not t.is_true(
		scope_toggle != null and protocol_toggle != null and link_toggle != null and direct_toggle != null,
		"the Startup group has the four switches"
	):
		_dispose(panel)
		return
	t.is_false(scope_toggle.button_pressed or protocol_toggle.button_pressed or link_toggle.button_pressed,
		"the show switches are off by default")

	scope_toggle.button_pressed = true
	t.is_true((panel.get("_scope_row") as Control).visible, "switching on shows the Inside/Outside row")
	if not (panel.get("_profile_buttons") as Dictionary).is_empty():
		panel.call("_on_scope_button_pressed", "inside")
		t.eq(panel.get_options().get("target_scope"), "inside", "a shown row lets the operator pick Inside")
	scope_toggle.button_pressed = false
	t.is_false((panel.get("_scope_row") as Control).visible, "switching off hides the row again")
	t.eq(panel.get_options().get("target_scope"), "outside", "and fixes Outside")

	link_toggle.button_pressed = true
	t.is_true((panel.get("_link_row") as Control).visible, "switching on shows the WiFi/USB row")
	panel.call("_on_link_pressed", "usb")
	t.eq(panel.get_options().get("link"), "usb", "a shown link row lets the operator pick USB")
	link_toggle.button_pressed = false
	t.eq(panel.get_options().get("link"), "wifi", "hiding the link row returns to WiFi")
	t.eq((panel.get("_ip_input") as LineEdit).text, "192.168.1.50", "with the WiFi address restored")

	protocol_toggle.button_pressed = true
	t.is_true((panel.get("_protocol_row") as Control).visible, "switching on shows the protocol row")
	if PicoPlatformAdapter.is_pico_build():
		panel.call("_on_protocol_pressed", "xrobot_toolkit_v1")
		t.eq(panel.get_options().get("protocol"), "xrobot_toolkit_v1", "a shown protocol row keeps the choice")
	protocol_toggle.button_pressed = false
	t.eq(panel.get_options().get("protocol"), "operator", "hiding the protocol row returns to Operator")

	var saved_prefs := ConfigFile.new()
	saved_prefs.load(TestPanel.PREFERENCES_PATH)
	t.is_true(saved_prefs.has_section_key(TeleopSettingsPanel.SECTION, TeleopSettingsPanel.KEY_SHOW_LINK_CHOICE),
		"flipping a switch persists it immediately")

	t.eq(panel.exit_quits_app_label(), panel.tr("UI_EXIT"), "Back returns to the launcher by default")
	direct_toggle.button_pressed = true
	t.eq(StartupPreferences.direct_mode(), "teleop", "the direct-entry switch makes Teleop the startup mode")
	t.eq(panel.exit_quits_app_label(), panel.tr("UI_EXIT_APP"), "Back then reads Exit app")
	direct_toggle.button_pressed = false
	t.eq(StartupPreferences.direct_mode(), "", "switching it off restores the launcher")
	t.eq(panel.exit_quits_app_label(), panel.tr("UI_EXIT"), "and Back again returns to the launcher")
	_dispose(panel)


func _dispose(panel: Node) -> void:
	if panel.get_parent() != null:
		panel.get_parent().remove_child(panel)
	panel.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TestPanel.PREFERENCES_PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_STARTUP))
	StartupPreferences.path_override = ""
