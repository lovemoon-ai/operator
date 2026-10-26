extends RefCounted
## Device coverage for the Outside Robot WiFi / Wired (USB) link choice on the
## real composition-viewport settings page: fixed loopback host, Operator-only
## protocol lock with a visible explanation, control-port validation, WiFi
## address preserved across switches, discovery unable to edit the USB
## endpoint, and Disconnect available while the wired link is retrying.

const CASE_ID := "teleop.usb_link_settings"
const ProductUiOptions := preload("res://scripts/app/launcher/product_ui_options.gd")


class TestPanel:
	extends TeleopSettingsPanel

	const PREFERENCES_PATH := "user://teleop_usb_link_settings_test.cfg"

	var saved_options: Dictionary = {}
	var applied: Array = []
	var disconnects := 0

	func _settings_path() -> String:
		return PREFERENCES_PATH

	func _save_settings(options: Dictionary) -> Error:
		saved_options = options.duplicate(true)
		return OK


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	# This case exercises the link/protocol rows themselves, so show them
	# regardless of the build's product UI options.
	ProductUiOptions.overrides = {
		ProductUiOptions.TAG_SHOW_PROTOCOL: true,
		ProductUiOptions.TAG_SHOW_TARGET_SCOPE: true,
		ProductUiOptions.TAG_SHOW_LINK: true,
		ProductUiOptions.TAG_DEFAULT_LINK_USB: false,
	}
	var panel := TestPanel.new()
	var tree := Engine.get_main_loop() as SceneTree
	if not t.is_true(tree != null, "a scene tree is available"):
		panel.free()
		return
	tree.root.add_child(panel)
	panel.settings_applied.connect(func(options: Dictionary) -> void: panel.applied.append(options))
	panel.disconnect_requested.connect(func() -> void: panel.disconnects += 1)

	var outside_box: Control = panel.get("_outside_box")
	var link_row: HBoxContainer = panel.get("_link_row")
	var link_buttons: Dictionary = panel.get("_link_buttons")
	var protocol_buttons: Dictionary = panel.get("_protocol_buttons")
	var ip_input: LineEdit = panel.get("_ip_input")
	var port_input: LineEdit = panel.get("_port_input")
	var usb_hint: Label = panel.get("_usb_hint_label")
	var connect_button: Button = panel.get("_connect_button")
	if not t.is_true(
		outside_box != null and link_row != null and ip_input != null and port_input != null
		and usb_hint != null and connect_button != null,
		"the page exposes the link controls"
	):
		_dispose(panel)
		return
	t.is_true(outside_box.is_ancestor_of(link_row), "the link choice belongs to Outside Robot settings")
	t.eq(link_buttons.keys().size(), 2, "WiFi and Wired (USB) are offered")
	t.is_true(link_buttons.has("wifi") and link_buttons.has("usb"), "the link ids are wifi|usb")

	var xrt := PicoPlatformAdapter.is_pico_build()
	panel.set_options({
		"target_scope": "outside",
		"link": "wifi",
		"protocol": "xrobot_toolkit_v1" if xrt else "operator",
		"ip": "192.168.1.50",
		"port": 63901,
		"usb_port": 7001,
	})
	t.eq(ip_input.text, "192.168.1.50", "WiFi shows its saved address")
	t.is_false(usb_hint.visible, "WiFi shows no USB hint")

	panel.call("_on_link_pressed", "usb")
	t.eq(ip_input.text, "127.0.0.1", "USB shows the fixed loopback host")
	t.eq(port_input.text, "7001", "USB shows its own control port")
	t.is_false(ip_input.editable, "the USB host is not editable")
	panel.call("_enter_ip_edit_mode")
	t.is_false(ip_input.editable, "double-click cannot unlock the USB host")
	t.is_true(usb_hint.visible, "USB explains the Operator-only / adb reverse limits")
	for protocol_id in protocol_buttons:
		var button: Button = protocol_buttons[protocol_id]
		t.is_true(button.disabled, "the protocol row is locked for USB (%s)" % protocol_id)
		t.eq(button.button_pressed, str(protocol_id) == "operator",
			"USB shows Operator as the protocol (%s)" % protocol_id)

	panel.set_discovery_state({
		"operator|192.168.1.60|63901": {
			"name": "robot-a", "ip": "192.168.1.60", "pose_port": 63901, "protocol": "operator",
		},
		"operator|192.168.1.61|63901": {
			"name": "robot-b", "ip": "192.168.1.61", "pose_port": 63901, "protocol": "operator",
		},
	}, "192.168.1.60", "operator", 63901)
	t.eq(ip_input.text, "127.0.0.1", "discovery cannot replace the USB host")
	t.eq(port_input.text, "7001", "discovery cannot replace the USB port")

	var options: Dictionary = panel.get_options()
	t.eq(options.get("link"), "usb", "the form reports the USB link")
	t.eq(options.get("ip"), "192.168.1.50", "the WiFi address is kept while USB is shown")
	t.eq(options.get("port"), 63901, "the WiFi port is kept while USB is shown")
	t.eq(options.get("usb_port"), 7001, "the USB control port is reported separately")

	port_input.text = "70000"
	panel.call("_on_connect_pressed")
	t.eq(panel.applied.size(), 0, "an out-of-range USB port is rejected")
	port_input.text = "0"
	panel.call("_on_connect_pressed")
	t.eq(panel.applied.size(), 0, "port 0 is rejected")
	port_input.text = "7002"
	panel.call("_on_connect_pressed")
	t.eq(panel.applied.size(), 1, "a valid USB port connects")
	t.eq(panel.saved_options.get("link"), "usb", "Connect persists link=usb")
	t.eq(panel.saved_options.get("usb_port"), 7002, "Connect persists the USB control port")
	t.eq(panel.saved_options.get("ip"), "192.168.1.50", "Connect keeps the WiFi address in the file")

	panel.set_link_intent(true)
	t.eq(connect_button.text, panel.tr("UI_DISCONNECT"), "a retrying USB link offers Disconnect")
	panel.call("_on_link_button_pressed")
	t.eq(panel.disconnects, 1, "Disconnect is reachable while retrying")
	panel.set_link_intent(false)
	t.eq(connect_button.text, panel.tr("UI_CONNECT"), "a stopped USB link offers Connect")

	panel.call("_on_link_pressed", "wifi")
	t.eq(ip_input.text, "192.168.1.50", "switching back restores the WiFi address")
	t.eq(port_input.text, "63901", "switching back restores the WiFi port")
	for protocol_id in protocol_buttons:
		var button: Button = protocol_buttons[protocol_id]
		t.is_false(button.disabled, "WiFi unlocks the protocol row (%s)" % protocol_id)
	if xrt:
		t.is_true((protocol_buttons["xrobot_toolkit_v1"] as Button).button_pressed,
			"WiFi keeps the operator's XRoboToolkit choice")
	panel.call("_on_link_pressed", "usb")
	t.eq(port_input.text, "7002", "the edited USB port is kept across switches")

	panel.call("_on_scope_button_pressed", "inside")
	t.is_false(outside_box.visible, "Inside Robot hides the link choice (no USB extension)")
	_dispose(panel)


func _dispose(panel: Node) -> void:
	ProductUiOptions.overrides = {}
	if panel.get_parent() != null:
		panel.get_parent().remove_child(panel)
	panel.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TestPanel.PREFERENCES_PATH))
