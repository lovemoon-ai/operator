extends RefCounted
## Local system Blueprint: its lifetime does not depend on a robot session.
## These actions are dispatched only by the local owner of this runtime.
const ID := "system.teleop.menu"


static func definition() -> Dictionary:
	var components: Array = [{
		"id": "settings", "type": "menu_item", "user_overridable": false,
		"properties": {
			"title": "", "action": "settings.open",
			"locked_text": "Settings", "unlocked_text": "Settings",
			"unavailable_text": "Settings",
		},
		"bindings": {
			"value": "local.settings_value", "available": "local.settings_available",
		},
	}, {
		"id": "connection", "type": "menu_item", "user_overridable": false,
		"properties": {
			"title": "",
			"action": "connection.toggle",
			# Disconnected reads "连接" and reconnects the saved endpoint
			# directly (Settings only when no link was ever saved); connected
			# reads "断开".
			"locked_text": str(TranslationServer.translate("UI_CONNECT")),
			"unlocked_text": str(TranslationServer.translate("UI_DISCONNECT")),
			"unavailable_text": str(TranslationServer.translate("UI_SELECT_ROBOT_FIRST")),
		},
		"bindings": {
			"value": "local.connection_active", "available": "local.connection_available",
		},
	}, {
		"id": "recenter", "type": "menu_item", "user_overridable": false,
		"properties": {"title": "", "action": "view.recenter",
			"locked_text": str(TranslationServer.translate("UI_RECENTER_ROBOT")),
			"unlocked_text": str(TranslationServer.translate("UI_RECENTER_ROBOT")),
			"unavailable_text": str(TranslationServer.translate("UI_RECENTER_ROBOT"))},
		"bindings": {
			"value": "local.recenter_value",
			"available": "local.can_recenter",
			"visible": "local.can_recenter",
		},
	}, {
		# App-owned show/hide of the robot video panel. Always offered while
		# a robot session declares a video panel; the robot's Blueprint does
		# not control it. value=true (shown) reads "Hide video".
		"id": "video_toggle", "type": "menu_item", "user_overridable": false,
		"properties": {"title": "", "action": "video.toggle",
			"locked_text": str(TranslationServer.translate("UI_VIDEO_SHOW_MINIMIZED")),
			"unlocked_text": str(TranslationServer.translate("UI_VIDEO_HIDE")),
			"unavailable_text": str(TranslationServer.translate("UI_VIDEO_SHOW_MINIMIZED"))},
		"bindings": {
			"value": "local.video_visible",
			"available": "local.video_toggle_available",
			"visible": "local.video_toggle_available",
		},
	}]
	for hand in ["left", "right"]:
		components.append({
			"id": hand + "_lamp", "type": "status_lamp", "anchor": hand + "_controller",
			"user_overridable": false,
			"transform": {"position": [0.0, 0.05, 0.0]},
			"properties": {
				"text": "", "radius": 0.008,
				"colors": {"disconnected": "#666666", "busy": "#269cff", "needs_reset": "#ffaa22", "ready": "#20d477"},
				"pulse_states": ["busy"], "pulse_hz": 2,
			},
			"bindings": {"state": "local.state", "visible": "local." + hand + "_tracked"},
		})
	return {"schema": BlueprintContract.BLUEPRINT_SCHEMA, "blueprint_id": ID, "revision": 1, "components": components}
