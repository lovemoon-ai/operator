extends RefCounted
## Offline input-device assets, separate from host-owned robot_model assets.

const DIRECTORY := "res://assets/blueprint_input/"
const CAPABILITY := "blueprint_pause_ghost_v1"
static var _manifest: Dictionary = {}


static func manifest() -> Dictionary:
	if _manifest.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIRECTORY + "manifest.json"))
		if parsed is Dictionary:
			_manifest = parsed
	return _manifest


static func model_for_profile(profile: String) -> String:
	var profiles: Dictionary = manifest().get("profiles", {})
	return str(profiles.get(profile, "generic"))


static func valid_model(model: String) -> bool:
	return model != "hand" and (manifest().get("models", {}) as Dictionary).has(model)


static func scene(model: String, side: String) -> PackedScene:
	var models: Dictionary = manifest().get("models", {})
	var sides: Dictionary = models.get(model, {})
	var entry: Dictionary = sides.get(side, {})
	if entry.is_empty():
		return null
	return load(DIRECTORY + str(entry["file"])) as PackedScene
