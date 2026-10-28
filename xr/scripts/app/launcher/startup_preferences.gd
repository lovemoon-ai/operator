extends RefCounted
## App-level startup preference, set from a mode's settings "Startup" group:
## open one mode directly instead of the launcher. While a mode is the direct
## entry, the launcher is never shown and that mode's settings Back quits the
## app (there is nothing to go back to). Turning the switch off in that mode's
## settings restores the launcher on the next start.
##
## Kept outside every mode's own settings file so the launcher can read it
## without loading a mode, and so only one mode can be the direct entry.

const PATH := "user://operator_startup.cfg"
const SECTION := "startup"
const KEY_DIRECT_MODE := "direct_mode"
const MODE_TELEOP := "teleop"
const MODE_EGO_CAPTURE := "ego_capture"
const DIRECT_MODES := [MODE_TELEOP, MODE_EGO_CAPTURE]

## Test-only: a scratch file instead of the user's preference.
static var path_override := ""


## The mode to open instead of the launcher, or "" for the launcher.
static func direct_mode() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(_path()) != OK:
		return ""
	var mode := str(cfg.get_value(SECTION, KEY_DIRECT_MODE, "")).strip_edges()
	return mode if DIRECT_MODES.has(mode) else ""


static func is_direct(mode: String) -> bool:
	return not mode.is_empty() and direct_mode() == mode


## Makes `mode` the direct entry (replacing any other), or clears it when
## `enabled` is false and `mode` currently holds it.
static func set_direct(mode: String, enabled: bool) -> Error:
	if not DIRECT_MODES.has(mode):
		return ERR_INVALID_PARAMETER
	var cfg := ConfigFile.new()
	cfg.load(_path())
	if enabled:
		cfg.set_value(SECTION, KEY_DIRECT_MODE, mode)
	elif str(cfg.get_value(SECTION, KEY_DIRECT_MODE, "")) == mode:
		cfg.set_value(SECTION, KEY_DIRECT_MODE, "")
	else:
		return OK
	var err := cfg.save(_path())
	if err != OK:
		push_warning("[Startup] Failed to save %s: error %d" % [_path(), err])
	return err


static func _path() -> String:
	return path_override if not path_override.is_empty() else PATH
