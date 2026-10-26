extends RefCounted
## Build-time product UI options selected by the Android export preset (or
## the matching `OPERATOR_*` Make variables). The operator-features export
## plugin turns each enabled option into a feature tag; editor/dev runs have
## no tags and therefore use the defaults (every optional field hidden, WiFi,
## launcher shown).
##
##   operator_ui_show_protocol      Teleop "Protocol" row (Operator / XRoboToolkit).
##                                  Hidden -> always Operator.
##   operator_ui_show_target_scope  Teleop "Inside / Outside" row.
##                                  Hidden -> always Outside.
##   operator_ui_show_link          Outside "WiFi / Wired (USB)" row.
##                                  Hidden -> always operator_ui_default_link.
##   operator_ui_default_link       wifi | usb (tag emitted only for usb).
##   operator_hide_launcher         Never show the mode launcher: every app start
##                                  opens the preset's quick-entry mode (teleop or
##                                  ego_capture) and that mode's settings Back
##                                  quits the app. Ignored when the quick entry
##                                  is the launcher itself.
##
## KEEP IN SYNC with addons/operator_features/export_plugin.gd (UI_OPTIONS);
## cicd/validate_xr_features.py cross-checks the tag names.

const QuickEntryConfigScript := preload("res://scripts/app/launcher/quick_entry_config.gd")

const TAG_SHOW_PROTOCOL := "operator_ui_show_protocol"
const TAG_SHOW_TARGET_SCOPE := "operator_ui_show_target_scope"
const TAG_SHOW_LINK := "operator_ui_show_link"
const TAG_DEFAULT_LINK_USB := "operator_ui_default_link_usb"
const TAG_HIDE_LAUNCHER := "operator_hide_launcher"

const LINK_WIFI := "wifi"
const LINK_USB := "usb"

## Test-only: tag -> bool, and "quick_entry" -> mode. Empty in production.
static var overrides: Dictionary = {}


static func show_protocol() -> bool:
	return _flag(TAG_SHOW_PROTOCOL)


static func show_target_scope() -> bool:
	return _flag(TAG_SHOW_TARGET_SCOPE)


static func show_link() -> bool:
	return _flag(TAG_SHOW_LINK)


static func default_link() -> String:
	return LINK_USB if _flag(TAG_DEFAULT_LINK_USB) else LINK_WIFI


## The quick-entry mode this build opens instead of the launcher, or "" when
## the launcher is shown (option off, or quick entry is the launcher).
static func launcher_hidden_mode() -> String:
	if not _flag(TAG_HIDE_LAUNCHER):
		return ""
	var mode := quick_entry_mode()
	return "" if mode == QuickEntryConfigScript.MODE_LAUNCHER else mode


static func hide_launcher() -> bool:
	return not launcher_hidden_mode().is_empty()


static func quick_entry_mode() -> String:
	if overrides.has("quick_entry"):
		return str(overrides["quick_entry"])
	return QuickEntryConfigScript.from_export_tags()


static func _flag(tag: String) -> bool:
	if overrides.has(tag):
		return bool(overrides[tag])
	return OS.has_feature(tag)
