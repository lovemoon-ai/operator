extends RefCounted
## Settings "Startup" switches: hidden optional rows fix their value
## (Outside, Operator, WiFi) while shown rows keep the saved choice; the
## direct-entry preference routes every launcher visit to its mode and only
## one mode can hold it.

const CASE_ID := "teleop.startup_options"
const SettingsUI := preload("res://scripts/ui/teleop_settings_panel.gd")
const StartupPreferences := preload("res://scripts/app/launcher/startup_preferences.gd")
const ModeSelect := preload("res://scripts/app/launcher/mode_select.gd")
const SCRATCH_PATH := "user://startup_options_test.cfg"


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_test_hidden_rows_fix_values(t)
	_test_shown_rows_keep_choice(t)
	_test_direct_entry_preference(t)
	_test_launcher_route(t)


static func _saved(show_rows: bool) -> Dictionary:
	return {
		"target_scope": "inside",
		"protocol": "xrobot_toolkit_v1",
		"link": "usb",
		"ip": "192.168.1.50",
		"port": 63901,
		"usb_port": 7001,
		SettingsUI.KEY_SHOW_SCOPE_CHOICE: show_rows,
		SettingsUI.KEY_SHOW_PROTOCOL_CHOICE: show_rows,
		SettingsUI.KEY_SHOW_LINK_CHOICE: show_rows,
	}


func _test_hidden_rows_fix_values(t: OperatorTestAssertions) -> void:
	var defaults := SettingsUI._default_options()
	t.is_false(bool(defaults.get(SettingsUI.KEY_SHOW_SCOPE_CHOICE)), "Inside/Outside is hidden by default")
	t.is_false(bool(defaults.get(SettingsUI.KEY_SHOW_PROTOCOL_CHOICE)), "the protocol is hidden by default")
	t.is_false(bool(defaults.get(SettingsUI.KEY_SHOW_LINK_CHOICE)), "the link is hidden by default")
	t.is_false(SettingsUI.LINK_OPTION_KEYS.has(SettingsUI.KEY_SHOW_LINK_CHOICE),
		"the switches are preferences, saved when flipped (not only on Connect)")
	var fresh := SettingsUI.apply_ui_policy(defaults)
	t.eq(fresh.get("protocol"), "operator", "a fresh install (PICO default XRoboToolkit included) uses Operator")
	t.eq(fresh.get("target_scope"), "outside", "a fresh install uses Outside")

	var fixed := SettingsUI.apply_ui_policy(_saved(false))
	t.eq(fixed.get("target_scope"), "outside", "hidden Inside/Outside -> Outside")
	t.eq(fixed.get("protocol"), "operator", "hidden protocol -> Operator")
	t.eq(fixed.get("link"), "wifi", "hidden link -> WiFi")
	t.eq(fixed.get("ip"), "192.168.1.50", "the endpoint itself is untouched")
	t.eq(fixed.get("usb_port"), 7001, "the USB port itself is untouched")


func _test_shown_rows_keep_choice(t: OperatorTestAssertions) -> void:
	var kept := SettingsUI.apply_ui_policy(_saved(true))
	t.eq(kept.get("target_scope"), "inside", "a shown Inside/Outside row keeps the saved scope")
	t.eq(kept.get("protocol"), "xrobot_toolkit_v1", "a shown protocol row keeps the saved protocol")
	t.eq(kept.get("link"), "usb", "a shown link row keeps the saved link")


func _test_direct_entry_preference(t: OperatorTestAssertions) -> void:
	StartupPreferences.path_override = SCRATCH_PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_PATH))
	t.eq(StartupPreferences.direct_mode(), "", "the launcher is shown by default")
	StartupPreferences.set_direct(StartupPreferences.MODE_TELEOP, true)
	t.eq(StartupPreferences.direct_mode(), "teleop", "Teleop can be the direct entry")
	t.is_true(StartupPreferences.is_direct("teleop"), "Teleop's Back then quits the app")
	StartupPreferences.set_direct(StartupPreferences.MODE_EGO_CAPTURE, true)
	t.eq(StartupPreferences.direct_mode(), "ego_capture", "Ego capture replaces Teleop as the direct entry")
	t.is_false(StartupPreferences.is_direct("teleop"), "only one mode is the direct entry")
	StartupPreferences.set_direct(StartupPreferences.MODE_TELEOP, false)
	t.eq(StartupPreferences.direct_mode(), "ego_capture", "turning Teleop's switch off leaves Ego's choice")
	StartupPreferences.set_direct(StartupPreferences.MODE_EGO_CAPTURE, false)
	t.eq(StartupPreferences.direct_mode(), "", "turning the holder's switch off restores the launcher")
	t.eq(StartupPreferences.set_direct("vr", true), ERR_INVALID_PARAMETER, "only Teleop and Ego can be direct entries")
	var cfg := ConfigFile.new()
	cfg.set_value(StartupPreferences.SECTION, StartupPreferences.KEY_DIRECT_MODE, "live_feed")
	cfg.save(SCRATCH_PATH)
	t.eq(StartupPreferences.direct_mode(), "", "an unknown stored mode shows the launcher")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_PATH))
	StartupPreferences.path_override = ""


func _test_launcher_route(t: OperatorTestAssertions) -> void:
	var root := Node.new()
	t.eq(ModeSelect.startup_quick_entry(root, "launcher", "teleop"), "teleop",
		"a direct entry opens its mode")
	t.eq(ModeSelect.startup_quick_entry(root, "launcher", "teleop"), "teleop",
		"on every visit (the launcher never shows)")
	t.eq(ModeSelect.startup_quick_entry(root, "teleop", "ego_capture"), "ego_capture",
		"the operator's direct entry outranks the preset quick entry")
	var plain_root := Node.new()
	t.eq(ModeSelect.startup_quick_entry(plain_root, "teleop", ""), "teleop",
		"without a direct entry the preset quick entry is honoured once")
	t.eq(ModeSelect.startup_quick_entry(plain_root, "teleop", ""), "",
		"then the launcher shows on return (unchanged behaviour)")
	root.free()
	plain_root.free()
