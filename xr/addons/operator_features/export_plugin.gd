@tool
extends EditorPlugin

var _export_plugin: EditorExportPlugin


func _enter_tree() -> void:
	_export_plugin = OperatorFeaturesExportPlugin.new()
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	if _export_plugin:
		remove_export_plugin(_export_plugin)
		_export_plugin = null


class OperatorFeaturesExportPlugin:
	extends EditorExportPlugin

	const CONFIGURED_FEATURE := "operator_features_configured"
	const TEST_HARNESS_OPTION := "operator_feature_test_harness"
	const QUICK_ENTRY_OPTION := "operator_quick_entry"
	const QUICK_ENTRY_DEFAULT := "launcher"
	const QUICK_ENTRY_MODES := ["launcher", "teleop", "ego_capture"]
	const QUICK_ENTRY_TAG_PREFIX := "operator_quick_entry_"
	# Single-build override for the preset's startup route, so a developer can
	# build the Teleop preset but still land on the launcher. It deliberately
	# overrides *only* the startup route — every product surface (which modes
	# exist, which sinks ship, which resources are packed) comes from the
	# selected export preset alone, so `godot --export-release "Pico Teleop"`
	# from the editor and `make build-pico-teleop` produce the same APK.
	const QUICK_ENTRY_ENV := "OPERATOR_QUICK_ENTRY"
	const CAPTURE_STACK_FEATURE := "operator_capture_stack"
	# Product UI options. Each enabled bool emits a feature tag of the same
	# name; `operator_ui_default_link=usb` emits `operator_ui_default_link_usb`.
	# Each can be overridden for one build by its env variable (1/0, true/false,
	# wifi/usb), like OPERATOR_QUICK_ENTRY.
	# KEEP IN SYNC with xr/scripts/app/launcher/product_ui_options.gd.
	const UI_BOOL_OPTIONS := [
		{"name": "operator_hide_launcher", "default": false, "env": "OPERATOR_HIDE_LAUNCHER"},
		{"name": "operator_ui_show_protocol", "default": false, "env": "OPERATOR_SHOW_PROTOCOL"},
		{"name": "operator_ui_show_target_scope", "default": false, "env": "OPERATOR_SHOW_TARGET_SCOPE"},
		{"name": "operator_ui_show_link", "default": false, "env": "OPERATOR_SHOW_LINK"},
	]
	const DEFAULT_LINK_OPTION := "operator_ui_default_link"
	const DEFAULT_LINK_VALUES := ["wifi", "usb"]
	const DEFAULT_LINK_DEFAULT := "wifi"
	const DEFAULT_LINK_ENV := "OPERATOR_DEFAULT_LINK"
	const DEFAULT_LINK_USB_TAG := "operator_ui_default_link_usb"
	const QUICK_ENTRY_REQUIRED_FEATURE := {
		"teleop": "operator_feature_mode_teleop",
		"ego_capture": "operator_feature_mode_ego_capture",
	}
	# Test-only resources excluded from the PCK whenever the test-harness
	# feature is disabled (all production presets). Test APKs (preset
	# "Meta Quest Test") set the option true and keep them.
	const TEST_ONLY_PREFIXES := [
		"res://tests/",
		"res://scripts/test_support/",
		"res://scenes/test_runner.tscn",
	]
	# KEEP IN SYNC with xr/scripts/contracts/features/feature_registry.gd.
	# This table is intentionally duplicated because a @tool export plugin
	# should not preload runtime scripts; tests/validate_xr_features.py
	# cross-checks both tables (name + default).
	const FEATURE_OPTIONS := [
		{"name": "operator_feature_mode_teleop", "default": false},
		{"name": "operator_feature_mode_ego_capture", "default": true},
		{"name": "operator_feature_mode_live_feed", "default": false},
		{"name": "operator_feature_mode_vr", "default": false},
		{"name": "operator_feature_mode_exit", "default": true},
		{"name": "operator_feature_sink_spatialmp4", "default": true},
		{"name": "operator_feature_sink_live_stream", "default": false},
		{"name": "operator_feature_sink_upload", "default": true},
		{"name": "operator_feature_robot_control", "default": false},
		{"name": "operator_feature_robot_constraint", "default": false},
		{"name": "operator_feature_debug_metrics", "default": false},
		{"name": "operator_feature_test_harness", "default": false},
	]
	# KEEP IN SYNC with xr/scripts/app/build_info.gd.
	const BUILD_INFO_PATH := "res://build_info.cfg"
	var _invalid_quick_entry_warned := false

	# The APK version follows the repo-wide VERSION (synced into
	# application/config/version by scripts/version.py), pre-release suffix
	# included; Godot's own empty-name fallback only accepts digits. versionCode
	# is the commit count so every newer build installs over an older one.
	func _get_export_options_overrides(_platform: EditorExportPlatform) -> Dictionary:
		var overrides := {
			"version/name": String(ProjectSettings.get_setting("application/config/version", "")),
		}
		var commit_count := _git(["rev-list", "--count", "HEAD"])
		if commit_count.is_valid_int():
			overrides["version/code"] = commit_count.to_int()
		return overrides

	# Bakes the source commit and build time into the PCK for the in-headset
	# Version info page.
	func _export_begin(
		_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int
	) -> void:
		var commit := _git(["rev-parse", "--short", "HEAD"])
		var build_info := ConfigFile.new()
		build_info.set_value("build", "commit", commit if not commit.is_empty() else "unknown")
		build_info.set_value("build", "time", int(Time.get_unix_time_from_system()))
		add_file(BUILD_INFO_PATH, build_info.encode_to_text().to_utf8_buffer(), false)
		_analyze_project_scripts()

	# Godot exports scene scripts as tokenized .gdc without running the GDScript
	# analyzer, so a type error in a script outside the autoload / editor-plugin
	# graph otherwise surfaces only on the headset (claw/lessons/008). Loading
	# every project script here analyzes it during export; errors print as
	# "SCRIPT ERROR: Parse Error", which the Makefile export targets reject.
	func _analyze_project_scripts() -> void:
		var roots := ["res://scripts"]
		if _feature_enabled(TEST_HARNESS_OPTION):
			roots.append("res://tests")
		var checked := 0
		for root in roots:
			for path in _gdscript_files(String(root)):
				var script: Script = ResourceLoader.load(path, "Script") as Script
				if script == null:
					push_error("Failed to load script %s during export analysis" % path)
				checked += 1
		print("[operator-features] analyzed %d project scripts" % checked)

	func _gdscript_files(root: String) -> PackedStringArray:
		var files := PackedStringArray()
		var dir := DirAccess.open(root)
		if dir == null:
			return files
		dir.list_dir_begin()
		var entry := dir.get_next()
		while not entry.is_empty():
			var path := root.path_join(entry)
			if dir.current_is_dir():
				if not entry.begins_with("."):
					files.append_array(_gdscript_files(path))
			elif entry.ends_with(".gd"):
				files.append(path)
			entry = dir.get_next()
		dir.list_dir_end()
		return files

	func _git(args: PackedStringArray) -> String:
		var command := PackedStringArray(["-C", ProjectSettings.globalize_path("res://")])
		command.append_array(args)
		var output: Array = []
		if OS.execute("git", command, output) != 0 or output.is_empty():
			return ""
		return String(output[0]).strip_edges()

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_name() -> String:
		return "operator-features"

	func _get_export_options(platform: EditorExportPlatform) -> Array[Dictionary]:
		var options: Array[Dictionary] = []
		for feature_option in FEATURE_OPTIONS:
			options.append({
				"option": {
					"name": String(feature_option["name"]),
					"type": TYPE_BOOL,
				},
				"default_value": bool(feature_option["default"]),
			})
		options.append({
			"option": {
				"name": QUICK_ENTRY_OPTION,
				"type": TYPE_STRING,
				"hint": PROPERTY_HINT_ENUM,
				"hint_string": "launcher,teleop,ego_capture",
			},
			"default_value": QUICK_ENTRY_DEFAULT,
		})
		for ui_option in UI_BOOL_OPTIONS:
			options.append({
				"option": {"name": String(ui_option["name"]), "type": TYPE_BOOL},
				"default_value": bool(ui_option["default"]),
			})
		options.append({
			"option": {
				"name": DEFAULT_LINK_OPTION,
				"type": TYPE_STRING,
				"hint": PROPERTY_HINT_ENUM,
				"hint_string": ",".join(DEFAULT_LINK_VALUES),
			},
			"default_value": DEFAULT_LINK_DEFAULT,
		})
		return options

	func _get_export_option_warning(
		_platform: EditorExportPlatform, option: String
	) -> String:
		if option == "operator_hide_launcher":
			if _ui_bool("operator_hide_launcher") and _selected_quick_entry() == QUICK_ENTRY_DEFAULT:
				return "operator_hide_launcher needs %s=teleop or ego_capture" % QUICK_ENTRY_OPTION
			return ""
		if option != QUICK_ENTRY_OPTION \
				and not option.begins_with("operator_feature_mode_"):
			return ""
		var quick_entry := _selected_quick_entry()
		if quick_entry == QUICK_ENTRY_DEFAULT:
			return ""
		var required_feature := String(QUICK_ENTRY_REQUIRED_FEATURE.get(quick_entry, ""))
		if required_feature.is_empty():
			return "Unknown operator quick entry: %s" % quick_entry
		if not _feature_enabled(required_feature):
			return "%s requires %s to be enabled" % [QUICK_ENTRY_OPTION, required_feature]
		return ""

	func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
		# NOTE: .gd files under these prefixes never reach this hook in 4.5
		# exports — the built-in script export plugin skip()s them first (the
		# plugin loop breaks on skip). The authoritative exclusion is the
		# presets' exclude_filter in export_presets.cfg; this hook remains as
		# belt-and-braces for non-script resources.
		#
		# The same applies to the Teleop presets' capture/VR resources: they are
		# excluded by that preset's own exclude_filter, not here, because a
		# preset is the only thing that decides which product surface an APK
		# ships.
		if _feature_enabled(TEST_HARNESS_OPTION):
			return
		for prefix in TEST_ONLY_PREFIXES:
			var prefix_string := String(prefix)
			if path == prefix_string or path.begins_with(prefix_string):
				skip()
				return

	func _get_export_features(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		var features := PackedStringArray([CONFIGURED_FEATURE])
		for feature_option in FEATURE_OPTIONS:
			var option_name := String(feature_option["name"])
			if _feature_enabled(option_name):
				features.append(option_name)
		# `operator_capture_stack` must be a preset custom feature. Godot does not
		# propagate features returned here to sibling export plugins or GDExtension
		# library selection, so deriving that tag dynamically would strip native
		# capture libraries from otherwise complete builds.
		features.append(QUICK_ENTRY_TAG_PREFIX + _selected_quick_entry())
		for ui_option in UI_BOOL_OPTIONS:
			var ui_name := String(ui_option["name"])
			if _ui_bool(ui_name):
				features.append(ui_name)
		if _selected_default_link() == "usb":
			features.append(DEFAULT_LINK_USB_TAG)
		return features

	func _ui_bool(option_name: String) -> bool:
		var env_name := ""
		for ui_option in UI_BOOL_OPTIONS:
			if String(ui_option["name"]) == option_name:
				env_name = String(ui_option["env"])
		var override := OS.get_environment(env_name).strip_edges().to_lower() if not env_name.is_empty() else ""
		if override in ["1", "true", "yes", "on"]:
			return true
		if override in ["0", "false", "no", "off"]:
			return false
		if not override.is_empty():
			push_warning("[operator-features] Ignoring invalid %s=%s" % [env_name, override])
		return bool(get_option(option_name))

	func _selected_default_link() -> String:
		var override := OS.get_environment(DEFAULT_LINK_ENV).strip_edges().to_lower()
		if DEFAULT_LINK_VALUES.has(override):
			return override
		if not override.is_empty():
			push_warning("[operator-features] Ignoring invalid %s=%s" % [DEFAULT_LINK_ENV, override])
		var configured := String(get_option(DEFAULT_LINK_OPTION)).strip_edges().to_lower()
		return configured if DEFAULT_LINK_VALUES.has(configured) else DEFAULT_LINK_DEFAULT

	func _selected_quick_entry() -> String:
		var configured := String(get_option(QUICK_ENTRY_OPTION)).strip_edges().to_lower()
		var override := OS.get_environment(QUICK_ENTRY_ENV).strip_edges().to_lower()
		if not override.is_empty():
			if QUICK_ENTRY_MODES.has(override):
				return override
			if not _invalid_quick_entry_warned:
				push_warning(
					"[operator-features] Ignoring invalid %s=%s"
					% [QUICK_ENTRY_ENV, override]
				)
				_invalid_quick_entry_warned = true
		if not QUICK_ENTRY_MODES.has(configured):
			return QUICK_ENTRY_DEFAULT
		return configured

	func _feature_enabled(option_name: String) -> bool:
		return bool(get_option(option_name))
