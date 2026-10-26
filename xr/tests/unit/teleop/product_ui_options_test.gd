extends RefCounted
## Build-time product UI options: hidden rows fix their value (Outside,
## Operator, build default link), visible rows keep the saved choice, and a
## hidden launcher routes every launcher visit to the preset's quick-entry
## mode (teleop or ego_capture) instead of once per process.

const CASE_ID := "teleop.product_ui_options"
const Options := preload("res://scripts/app/launcher/product_ui_options.gd")
const SettingsUI := preload("res://scripts/ui/teleop_settings_panel.gd")
const ModeSelect := preload("res://scripts/app/launcher/mode_select.gd")


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_test_hidden_rows_fix_values(t)
	_test_visible_rows_keep_choice(t)
	_test_hidden_launcher_route(t)
	Options.overrides = {}


func _configure_options(show_rows: bool, default_usb := false, hide_launcher := false, quick_entry := "launcher") -> void:
	Options.overrides = {
		Options.TAG_SHOW_PROTOCOL: show_rows,
		Options.TAG_SHOW_TARGET_SCOPE: show_rows,
		Options.TAG_SHOW_LINK: show_rows,
		Options.TAG_DEFAULT_LINK_USB: default_usb,
		Options.TAG_HIDE_LAUNCHER: hide_launcher,
		"quick_entry": quick_entry,
	}


static func _saved() -> Dictionary:
	return {
		"target_scope": "inside",
		"protocol": "xrobot_toolkit_v1",
		"link": "usb",
		"ip": "192.168.1.50",
		"port": 63901,
		"usb_port": 7001,
	}


func _test_hidden_rows_fix_values(t: OperatorTestAssertions) -> void:
	_configure_options(false)
	var fixed := SettingsUI.apply_ui_policy(_saved())
	t.eq(fixed.get("target_scope"), "outside", "hidden Inside/Outside row -> Outside")
	t.eq(fixed.get("protocol"), "operator", "hidden protocol row -> Operator")
	t.eq(fixed.get("link"), "wifi", "hidden link row -> the build default (WiFi)")
	t.eq(fixed.get("ip"), "192.168.1.50", "the WiFi endpoint itself is untouched")
	t.eq(fixed.get("usb_port"), 7001, "the USB port itself is untouched")
	var resolved := SettingsUI.resolve_link_options(fixed)
	t.eq(resolved.get("ip"), "192.168.1.50", "a hidden WiFi-default link connects over WiFi")

	_configure_options(false, true)
	fixed = SettingsUI.apply_ui_policy({"target_scope": "outside", "link": "wifi", "usb_port": 7001})
	t.eq(fixed.get("link"), "usb", "a USB-default build with the row hidden always uses USB")
	resolved = SettingsUI.resolve_link_options(fixed)
	t.eq(resolved.get("ip"), "127.0.0.1", "it connects to loopback")
	t.eq(resolved.get("protocol"), "operator", "with the Operator protocol")
	t.eq(SettingsUI._default_options().get("link"), "usb", "a USB-default build defaults new installs to USB")
	_configure_options(false, false)
	t.eq(SettingsUI._default_options().get("link"), "wifi", "the default build defaults to WiFi")
	t.eq(SettingsUI.apply_ui_policy(SettingsUI._default_options()).get("protocol"), "operator",
		"a fresh install with the protocol row hidden uses Operator")


func _test_visible_rows_keep_choice(t: OperatorTestAssertions) -> void:
	_configure_options(true)
	var kept := SettingsUI.apply_ui_policy(_saved())
	t.eq(kept.get("target_scope"), "inside", "a visible scope row keeps the saved scope")
	t.eq(kept.get("protocol"), "xrobot_toolkit_v1", "a visible protocol row keeps the saved protocol")
	t.eq(kept.get("link"), "usb", "a visible link row keeps the saved link")


func _test_hidden_launcher_route(t: OperatorTestAssertions) -> void:
	_configure_options(false, false, false, "teleop")
	t.eq(Options.launcher_hidden_mode(), "", "the launcher is shown unless the option is on")
	t.is_false(Options.hide_launcher(), "hide_launcher is off by default")
	_configure_options(false, false, true, "teleop")
	t.eq(Options.launcher_hidden_mode(), "teleop", "a hidden launcher opens Teleop")
	_configure_options(false, false, true, "ego_capture")
	t.eq(Options.launcher_hidden_mode(), "ego_capture", "a hidden launcher opens Ego capture")
	_configure_options(false, false, true, "launcher")
	t.eq(Options.launcher_hidden_mode(), "", "hiding the launcher needs a mode to open")
	t.is_false(Options.hide_launcher(), "a launcher quick entry keeps the launcher")

	var root := Node.new()
	t.eq(ModeSelect.startup_quick_entry(root, "teleop", "teleop"), "teleop",
		"a hidden launcher routes the first visit")
	t.eq(ModeSelect.startup_quick_entry(root, "teleop", "teleop"), "teleop",
		"and every later visit (the launcher never shows)")
	var plain_root := Node.new()
	t.eq(ModeSelect.startup_quick_entry(plain_root, "teleop", ""), "teleop",
		"a visible launcher honours the quick entry once")
	t.eq(ModeSelect.startup_quick_entry(plain_root, "teleop", ""), "",
		"then shows the launcher on return (unchanged behaviour)")
	root.free()
	plain_root.free()
