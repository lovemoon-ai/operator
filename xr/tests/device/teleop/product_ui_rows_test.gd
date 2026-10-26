extends RefCounted
## Device coverage for the build-time product UI options on the real Teleop
## settings page: with the options off (the default) the Inside/Outside,
## Protocol and WiFi/USB rows are not shown and their values are fixed to
## Outside / Operator / the build default link; with them on, the rows are
## shown and keep the operator's choice. A hidden launcher relabels Back as
## "Exit app".

const CASE_ID := "teleop.product_ui_rows"
const ProductUiOptions := preload("res://scripts/app/launcher/product_ui_options.gd")


class TestPanel:
	extends TeleopSettingsPanel

	const PREFERENCES_PATH := "user://teleop_product_ui_rows_test.cfg"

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

	_configure_options(false, false, true, "teleop")
	var hidden := _make(tree)
	for row_name in ["_scope_label", "_scope_row", "_protocol_label", "_protocol_row", "_link_label", "_link_row"]:
		var row: Control = hidden.get(row_name)
		t.is_true(row != null and not row.visible, "%s is hidden by default" % row_name)
	hidden.set_options(SAVED)
	var options: Dictionary = hidden.get_options()
	t.eq(options.get("target_scope"), "outside", "a hidden scope row means Outside")
	t.eq(options.get("protocol"), "operator", "a hidden protocol row means Operator")
	t.eq(options.get("link"), "wifi", "a hidden link row means the build default (WiFi)")
	t.is_true((hidden.get("_outside_box") as Control).visible, "the Outside settings are shown")
	t.eq((hidden.get("_ip_input") as LineEdit).text, "192.168.1.50", "the WiFi address is shown")
	t.is_true(_has_button(hidden, hidden.tr("UI_EXIT_APP")), "a hidden launcher labels Back as Exit app")
	_dispose(hidden)

	_configure_options(false, true, false, "teleop")
	var usb_default := _make(tree)
	usb_default.set_options(SAVED)
	options = usb_default.get_options()
	t.eq(options.get("link"), "usb", "a USB-default build with the row hidden uses USB")
	t.eq((usb_default.get("_ip_input") as LineEdit).text, "127.0.0.1", "it shows the fixed loopback host")
	t.is_true((usb_default.get("_usb_hint_label") as Control).visible, "and the adb reverse hint")
	t.is_true(_has_button(usb_default, usb_default.tr("UI_EXIT")), "a visible launcher keeps Back")
	_dispose(usb_default)

	_configure_options(true, false, false, "teleop")
	var shown := _make(tree)
	for row_name in ["_scope_row", "_protocol_row", "_link_row"]:
		var row: Control = shown.get(row_name)
		t.is_true(row != null and row.visible, "%s is shown when enabled" % row_name)
	shown.set_options(SAVED)
	options = shown.get_options()
	t.eq(options.get("target_scope"), "inside", "a shown scope row keeps the saved choice")
	t.eq(options.get("link"), "usb", "a shown link row keeps the saved choice")
	if PicoPlatformAdapter.is_pico_build():
		t.eq(options.get("protocol"), "xrobot_toolkit_v1", "a shown protocol row keeps the saved choice")
	_dispose(shown)
	ProductUiOptions.overrides = {}


func _configure_options(show_rows: bool, default_usb: bool, hide_launcher: bool, quick_entry: String) -> void:
	ProductUiOptions.overrides = {
		ProductUiOptions.TAG_SHOW_PROTOCOL: show_rows,
		ProductUiOptions.TAG_SHOW_TARGET_SCOPE: show_rows,
		ProductUiOptions.TAG_SHOW_LINK: show_rows,
		ProductUiOptions.TAG_DEFAULT_LINK_USB: default_usb,
		ProductUiOptions.TAG_HIDE_LAUNCHER: hide_launcher,
		"quick_entry": quick_entry,
	}


func _make(tree: SceneTree) -> TestPanel:
	var panel := TestPanel.new()
	tree.root.add_child(panel)
	return panel


func _has_button(root: Node, text: String) -> bool:
	for child in root.find_children("*", "Button", true, false):
		if (child as Button).text == text:
			return true
	return false


func _dispose(panel: Node) -> void:
	if panel.get_parent() != null:
		panel.get_parent().remove_child(panel)
	panel.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TestPanel.PREFERENCES_PATH))
