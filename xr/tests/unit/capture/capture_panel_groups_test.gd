extends RefCounted
## Regression contract for the groups owned by the Ego capture settings panel.
## Robot constraints are configured by Teleop and must not reappear here.

const CASE_ID := "capture.panel_groups"
const CapturePanelScript := preload("res://scripts/ui/view_locked_capture_panel.gd")
const BuildInfo := preload("res://scripts/app/build_info.gd")


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	var panel: Node = CapturePanelScript.new()
	var root := Engine.get_main_loop().root as Window
	root.add_child(panel)

	var group_containers: Dictionary = panel.get("_group_containers")
	var group_buttons: Dictionary = panel.get("_group_buttons")
	t.is_true(group_containers.has("display"), "Ego capture panel builds its display group")
	t.is_false(group_containers.has("robot_constraint"), "Ego capture panel omits robot constraints")
	t.is_false(group_buttons.has("robot_constraint"), "Ego capture sidebar omits robot constraints")
	t.eq(group_containers.keys().back(), "build_info", "Ego capture sidebar ends with Version info")
	var build_texts := _label_texts(group_containers.get("build_info"))
	t.ne(BuildInfo.version(), "", "the release version is baked into the project")
	t.contains(build_texts, BuildInfo.version(), "Version info shows the release version")
	t.is_true(BuildInfo.commit().is_valid_hex_number(), "the exported APK carries its source commit")
	t.contains(build_texts, BuildInfo.commit(), "Version info shows the source commit")
	t.eq(BuildInfo.build_time().length(), 16, "the exported APK carries its build time")
	t.contains(build_texts, BuildInfo.build_time(), "Version info shows the build time")

	# Output = local pushes nothing, so live-server Connect is disabled and a
	# stray press reports that instead of sitting on "Connecting…".
	var connect_button := panel.get("_live_connect_button") as Button
	var status_label := panel.get("_live_server_status_label") as Label
	t.is_true(connect_button != null, "Live server group builds a Connect button")
	panel.call("_on_capture_output_option_pressed", "local")
	t.is_true(connect_button.disabled, "Connect is disabled while Output = local")
	panel.call("_on_connect_live_server_button_pressed")
	t.eq(status_label.text, panel.tr("UI_LIVE_SERVER_OUTPUT_LOCAL"), "Connect with Output = local reports that nothing is streamed")
	panel.call("_on_capture_output_option_pressed", "ingest")
	t.is_false(connect_button.disabled, "Connect is enabled for a streaming Output")
	panel.call("set_live_server_connectivity_status", "Connecting…", "normal")
	panel.call("_on_capture_output_option_pressed", "local")
	t.eq(status_label.text, panel.tr("UI_LIVE_SERVER_OUTPUT_LOCAL"), "Switching back to local replaces a stale connection status")
	panel.call("_on_capture_output_option_pressed", "both")
	t.is_false(status_label.visible, "A streaming Output clears the local-only notice")

	panel.queue_free()


func _label_texts(group: Node) -> Array:
	var texts: Array = []
	if group != null:
		for label in group.find_children("*", "Label", true, false):
			texts.append((label as Label).text)
	return texts
