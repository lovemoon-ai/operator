extends RefCounted
## Shared pure decisions and ConfigFile storage; no XR runtime dependency.
const RATES: Array[int] = [72, 90, 120]
const DEFAULT_RATE := 72
const SETTINGS_PATH := "user://teleop_settings.cfg"
const SECTION := "settings"
const KEY := "xr_frame_rate_hz"


static func normalize(rate: int) -> int:
	return rate if rate in RATES else DEFAULT_RATE


static func supports(rate: int, available: Array) -> bool:
	if rate not in RATES:
		return false
	for value: Variant in available:
		if (value is float or value is int) and absf(float(value) - float(rate)) < 0.1:
			return true
	return false


static func is_new_frame(frame: int, previous: int) -> bool:
	return frame != previous


static func load_rate(path: String = SETTINGS_PATH) -> int:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return DEFAULT_RATE
	return normalize(int(config.get_value(SECTION, KEY, DEFAULT_RATE)))


static func save_rate(rate: int, path: String = SETTINGS_PATH) -> Error:
	var config := ConfigFile.new()
	var loaded := config.load(path)
	if loaded != OK and loaded != ERR_FILE_NOT_FOUND:
		return loaded
	config.set_value(SECTION, KEY, normalize(rate))
	return config.save(path)
