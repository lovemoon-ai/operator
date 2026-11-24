class_name BlueprintRuntime
extends Node3D

signal event_emitted(event: Dictionary)
signal warning_raised(message: String)
signal menu_changed
signal external_view_changed(
	component_id: String,
	component_type: String,
	visible: bool,
	properties: Dictionary,
)

const ChoiceDialogScript := preload("res://scripts/ui/choice_dialog.gd")
const AudioCueScript := preload("res://scripts/blueprint/audio_cue.gd")
const ControllerHapticScript := preload("res://scripts/blueprint/controller_haptic.gd")
const InputModelScript := preload("res://scripts/blueprint/input_model_view.gd")
const InputModelContext := preload("res://scripts/blueprint/input_model_context.gd")
const InputModelCatalog := preload("res://scripts/blueprint/input_model_catalog.gd")
const RobotModelScript := preload("res://scripts/blueprint/robot_model_view.gd")
const GroundGridScript := preload("res://scripts/blueprint/ground_grid.gd")
const ModelLightingScript := preload("res://scripts/blueprint/model_lighting.gd")
const PathScript := preload("res://scripts/blueprint/path_view.gd")
const MarkerScript := preload("res://scripts/blueprint/marker_view.gd")
const CountdownScript := preload("res://scripts/blueprint/countdown_view.gd")
const HandJoystickScript := preload("res://scripts/blueprint/hand_joystick_view.gd")
const CompositionLampLayerScript := preload("res://scripts/ui/composition_lamp_layer.gd")
const MenuDeclarations := preload("res://scripts/contracts/blueprint/menu_declarations.gd")
const InputBindingScript := preload("res://scripts/blueprint/controller_input_binding.gd")
const FingertipTactileScript := preload(
	"res://scripts/ui/dexterous_hand_tactile_overlay.gd"
)
const OVERRIDES_PATH := "user://blueprint_overrides.cfg"
const HAND_LEFT := 0
const HAND_RIGHT := 1
const PALM_JOINT := 0
const ANCHOR_IMPLEMENTATIONS := {
	"world": "origin",
	"head": "head",
	"left_controller": "controller",
	"right_controller": "controller",
	"left_palm": "hand",
	"right_palm": "hand",
}
const NODE_IMPLEMENTATIONS := {
	"choice_dialog": {
		"properties": ["visible", "settings_label", "title", "text", "action", "choices", "button_labels", "ack_timeout_s"],
		"bindings": ["visible", "text", "request_id", "available", "acknowledged_request", "message"],
		"events": ["action"],
	},
	"audio_cue": {
		"properties": ["visible", "settings_label", "enabled", "volume"],
		"bindings": ["visible", "pulse", "notes", "enabled", "volume"],
		"events": [],
	},
	"controller_haptic": {
		"properties": ["visible", "settings_label", "side", "amplitude", "duration_ms", "enabled"],
		"bindings": ["visible", "pulse", "amplitude", "duration_ms", "enabled"],
		"events": [],
	},
	"controller_model": {
		"properties": ["visible", "settings_label", "side", "model", "opacity", "smoothing_ms"],
		"bindings": ["visible", "pose", "profile", "color"],
		"events": [],
	},
	"hand_model": {
		"properties": ["visible", "settings_label", "side", "opacity", "smoothing_ms"],
		"bindings": ["visible", "joints", "color"],
		"events": [],
	},
	"ground_grid": {
		"properties": ["visible", "settings_label", "size", "spacing", "major_every", "line_width", "color", "major_color", "placement_target"],
		"bindings": ["visible"],
		"events": [],
	},
	"model_lighting": {
		"properties": ["visible", "settings_label", "key_energy", "fill_energy", "key_color", "fill_color"],
		"bindings": ["visible", "key_energy", "fill_energy"],
		"events": [],
	},
	"robot_model": {
		"properties": ["visible", "settings_label", "asset_sha256", "asset_size", "asset_port", "joint_names", "smoothing_ms", "stale_after_ms"],
		"bindings": ["visible", "joint_positions", "base_pose", "sample"],
		"events": [],
	},
	"label": {
		"properties": [
			"visible", "settings_label", "text", "font_size", "pixel_size",
			"outline_size", "no_depth_test", "color",
		],
		"bindings": ["visible", "text", "color"],
		"events": [],
	},
	"status_lamp": {
		"properties": [
			"visible", "settings_label", "text", "font_size", "pixel_size", "radius", "colors", "pulse_states", "pulse_hz",
		],
		"bindings": ["visible", "state", "text"],
		"events": [],
	},
	"path": {
		"properties": ["visible", "settings_label", "points", "color", "width", "closed", "no_depth_test"],
		"bindings": ["visible", "points", "color"],
		"events": [],
	},
	"marker": {
		"properties": ["visible", "settings_label", "shape", "color", "size", "text", "pulse"],
		"bindings": ["visible", "position", "color", "text"],
		"events": [],
	},
	"input_binding": {
		"properties": ["visible", "settings_label", "gesture", "action", "hold_seconds", "ack_timeout_seconds", "target_component"],
		"bindings": ["visible", "available", "required", "acknowledged_request", "success", "message"],
		"events": ["action"],
	},
	"countdown": {
		"properties": ["visible", "settings_label", "stale_after_ms", "outcome_ms", "text", "cancel_hint"],
		"bindings": [
			"visible", "active", "remaining_ms", "total_ms", "sample", "text",
			"cancel_hint", "outcome", "outcome_text",
		],
		"events": [],
	},
	"hand_joystick": {
		"properties": [
			"visible", "settings_label", "side", "mode", "dead_zone_m", "saturation_m",
			"stale_after_ms", "color",
		],
		"bindings": [
			"visible", "active", "origin", "frame", "displacement", "axes",
			"dead_zone_m", "saturation_m", "text", "sample",
		],
		"events": [],
	},
	"fingertip_tactile": {
		"properties": ["visible", "settings_label"],
		"bindings": [
			"visible", "left_normal", "left_tangential", "left_direction",
			"left_proximity", "left_status", "right_normal", "right_tangential",
			"right_direction", "right_proximity", "right_status", "sample",
		],
		"events": [],
	},
}
const EVENT_IMPLEMENTATIONS := ["action", "secondary_action"]
const MENU_IMPLEMENTATIONS := {
	"menu_item": {
		"properties": ["visible", "settings_label", "title", "action", "item_key", "locked_text", "unlocked_text", "unavailable_text", "order"],
		"bindings": ["visible", "value", "available", "text", "title", "detail", "ack_sequence", "ack_result", "ack_text"], "events": ["action"],
	},
	"text_input": {
		"properties": ["visible", "settings_label", "title", "action", "item_key", "placeholder", "max_length", "submit_text"],
		"bindings": ["visible", "value", "available"], "events": ["action"],
	},
	"palm_menu": {
		"properties": ["visible", "settings_label", "title", "action", "item_key", "locked_text", "unlocked_text", "unavailable_text", "order"],
		"bindings": ["visible", "value", "available", "text", "title", "detail", "ack_sequence", "ack_result", "ack_text"], "events": ["action"],
	},
	"menu_action": {
		"properties": ["visible", "settings_label", "action", "text", "detail", "unavailable_text", "style", "order", "item_key"],
		"bindings": ["visible", "text", "detail", "available", "highlight", "intent", "ack_sequence", "ack_result", "ack_text"], "events": ["action"],
	},
	"menu_select": {
		"properties": ["visible", "settings_label", "title", "action", "item_key", "dialog_title", "confirm_text", "cancel_text", "empty_text", "unavailable_text", "order"],
		"bindings": ["visible", "options", "value", "available", "title", "detail", "ack_sequence", "ack_result", "ack_text"], "events": ["action"],
	},
	"controller_menu": {
		"properties": ["visible", "settings_label", "title", "action", "item_key", "locked_text", "unlocked_text", "unavailable_text", "secondary_action", "secondary_text", "secondary_item_key", "order"],
		"bindings": ["visible", "value", "available", "secondary_available", "detail", "text", "title", "ack_sequence", "ack_result", "ack_text"], "events": ["action", "secondary_action"],
	},
}
const MENU_ACK_RESULTS := ["accepted", "rejected", "deferred"]
## Per menu row (component + event): the BlueprintEvent sequence it last
## emitted, the bound ack_sequence present at emission (baseline) and the menu
## generation. A generation change (disconnect, replacement, suspension)
## silently drops every pending acknowledgement.
var _menu_acks: Dictionary = {}
const RUNTIME_REVISION := 2

var _ghost_context: RefCounted = InputModelContext.new()
var _origin: XROrigin3D
var asset_host := "" # Supplied by the connected transport, never by Blueprint.
var _camera: XRCamera3D
var _left_controller: XRController3D
var _right_controller: XRController3D
var _tracking_provider: Node
var _external_view_implementations: Array[String] = []
var _blueprint_id := ""
var _blueprint_revision := 0
var _last_state_sequence := 0
var _last_state_received_us := 0
var _local_view_offsets: Dictionary = {}
var _event_sequence := 0
var _state_values: Dictionary = {}
var _blueprint_components: Array = []
var _binding_contracts: Dictionary = {}
## State keys bound only by entries this headset ignored (newer minor spec).
var _ignored_state_keys: Array = []
var _components: Dictionary = {}
var _component_order: Array[String] = []
var _dynamic_components: Array = []
var _frame_hand_joints: Dictionary = {}
var _user_visibility_overrides: Dictionary = {}
var _audio_channel: Node3D
var _audio_muted := false
var _suspended := false
var _menu_generation := 0


func _init() -> void:
	set_process(false)


func configure(
	origin: XROrigin3D,
	camera: XRCamera3D,
	left_controller: XRController3D,
	right_controller: XRController3D,
	tracking_provider: Node,
	external_view_implementations: Array[String] = [],
) -> void:
	_origin = origin
	_camera = camera
	_left_controller = left_controller
	_right_controller = right_controller
	_tracking_provider = tracking_provider
	_ghost_context.call("configure", _origin, _tracking_provider)
	var xr_interface := XRServer.find_interface("OpenXR")
	if xr_interface != null:
		for signal_name in ["session_visible", "session_stopping"]:
			var cancel := Callable(self, "_cancel_audio_cues")
			if xr_interface.has_signal(signal_name) and not xr_interface.is_connected(signal_name, cancel):
				xr_interface.connect(signal_name, cancel)
	if xr_interface != null and xr_interface.has_signal("pose_recentered"):
		var callback := Callable(self, "_invalidate_ghost_space")
		if not xr_interface.is_connected("pose_recentered", callback):
			xr_interface.connect("pose_recentered", callback)
	_external_view_implementations.clear()
	for implementation in external_view_implementations:
		_external_view_implementations.append(str(implementation))


func apply_blueprint(source_blueprint: Dictionary) -> bool:
	var parsed := BlueprintContract.parse_blueprint(source_blueprint)
	var errors: Array = parsed.get("errors", [])
	if not errors.is_empty():
		warning_raised.emit("Invalid Blueprint: %s" % str(errors))
		return false
	var blueprint: Dictionary = parsed["blueprint"]
	for component_v in blueprint.get("components", []):
		var component := component_v as Dictionary
		var primitive_spec := BlueprintContract.primitive(str(component.get("type", "")))
		if not ANCHOR_IMPLEMENTATIONS.has(BlueprintContract.resolved_anchor(component)):
			warning_raised.emit(
				"Unsupported Blueprint anchor implementation: %s"
				% BlueprintContract.resolved_anchor(component)
			)
			return false
		var host := str(primitive_spec.get("host", ""))
		var implementation := str(primitive_spec.get("implementation", ""))
		if host == "system_menu" and not MENU_IMPLEMENTATIONS.has(implementation):
			warning_raised.emit("Unsupported system menu declaration")
			return false
		if host == "node3d" and not NODE_IMPLEMENTATIONS.has(implementation):
			warning_raised.emit(
				"Unsupported Blueprint implementation: %s"
				% implementation
			)
			return false
		if host == "external_view" and implementation not in _external_view_implementations:
			warning_raised.emit(
				"Unsupported external Blueprint implementation: %s" % implementation
			)
			return false
		var events_v: Variant = primitive_spec.get("events", {})
		if events_v is Dictionary:
			for event_name_v in events_v as Dictionary:
				if str(event_name_v) not in EVENT_IMPLEMENTATIONS:
					warning_raised.emit(
						"Unsupported Blueprint event implementation: %s"
						% str(event_name_v)
					)
					return false
	clear()
	_blueprint_id = str(blueprint.get("blueprint_id", ""))
	_blueprint_revision = int(blueprint.get("revision", 0))
	_blueprint_components = (blueprint.get("components", []) as Array).duplicate(true)
	_binding_contracts = BlueprintContract.compile_binding_contracts(_blueprint_components)
	_ignored_state_keys = parsed.get("ignored_state_keys", [])
	_load_user_overrides()
	for component_v in blueprint.get("components", []):
		var component := component_v as Dictionary
		var entry := _create_component(component)
		if not entry.is_empty():
			var component_id := str(component.get("id", ""))
			_components[component_id] = entry
			_component_order.append(component_id)
	_refresh_components()
	_refresh_dynamic_processing()
	print(
		"[Blueprint] Applied runtime=%d id=%s revision=%d declared=%d created=%d overrides=%s suspended=%s"
		% [
			RUNTIME_REVISION,
			_blueprint_id,
			_blueprint_revision,
			_blueprint_components.size(),
			_components.size(),
			JSON.stringify(_user_visibility_overrides),
			str(_suspended),
		]
	)
	return true


func apply_state(state: Dictionary) -> bool:
	var parsed := BlueprintContract.parse_state(state)
	var errors: Array = parsed.get("errors", [])
	if not errors.is_empty():
		warning_raised.emit("Invalid BlueprintState: %s" % str(errors))
		return false
	if str(state.get("blueprint_id", "")) != _blueprint_id \
			or int(state.get("blueprint_revision", 0)) != _blueprint_revision:
		warning_raised.emit(
			"Ignoring BlueprintState for id=%s revision=%d; active id=%s revision=%d"
			% [
				str(state.get("blueprint_id", "")),
				int(state.get("blueprint_revision", 0)),
				_blueprint_id,
				_blueprint_revision,
			]
		)
		return false
	var sequence := int(state.get("sequence", 0))
	if sequence <= _last_state_sequence:
		return false
	var values_v: Variant = state.get("values", {})
	if values_v is Dictionary and not _ignored_state_keys.is_empty():
		var supported_values := (values_v as Dictionary).duplicate()
		for state_key in _ignored_state_keys:
			supported_values.erase(state_key)
		values_v = supported_values
	if values_v is Dictionary:
		var value_errors := BlueprintContract.validate_bound_values(
			_blueprint_components,
			values_v as Dictionary,
			_binding_contracts,
		)
		if not value_errors.is_empty():
			warning_raised.emit("Invalid BlueprintState values: %s" % str(value_errors))
			return false
		# Session JSON parsing creates a fresh state dictionary and never mutates
		# it after emission. Retain that snapshot instead of recursively copying
		# every robot/scene joint array at Blueprint rate on the render thread.
		var next_values := values_v as Dictionary
		var changed_keys := _changed_state_keys(_state_values, next_values)
		_state_values = next_values
		_last_state_sequence = sequence
		_last_state_received_us = Time.get_ticks_usec()
		_refresh_components(changed_keys)
	else:
		_last_state_sequence = sequence
		_last_state_received_us = Time.get_ticks_usec()
	if sequence == 1:
		print(
			"[Blueprint] Initial state applied id=%s values=%d"
			% [_blueprint_id, _state_values.size()]
		)
	return true


func clear() -> void:
	if is_instance_valid(_audio_channel):
		_audio_channel.call("reset")
	_menu_generation += 1
	for entry_v in _components.values():
		var entry := entry_v as Dictionary
		if bool(entry.get("external_view", false)):
			var spec: Dictionary = entry.get("spec", {})
			external_view_changed.emit(
				str(spec.get("id", "")),
				str(entry.get("type", "")),
				false,
				{},
			)
		var node := entry.get("node") as Node
		if node != null:
			if str(entry.get("implementation", "")) == "input_binding":
				node.call("set_active", false)
			if node is Node3D:
				(node as Node3D).visible = false
			node.queue_free()
		var layer_v: Variant = entry.get("layer")
		if is_instance_valid(layer_v):
			(layer_v as Node).queue_free()
	_components.clear()
	_component_order.clear()
	_dynamic_components.clear()
	_frame_hand_joints.clear()
	_state_values.clear()
	_blueprint_components.clear()
	_binding_contracts.clear()
	_ignored_state_keys = []
	_user_visibility_overrides.clear()
	_blueprint_id = ""
	_blueprint_revision = 0
	_last_state_sequence = 0
	_last_state_received_us = 0
	_local_view_offsets.clear()
	_ghost_context = InputModelContext.new()
	_ghost_context.call("configure", _origin, _tracking_provider)
	# _event_sequence stays monotonic for this runtime's lifetime so a stale
	# ack_sequence from an earlier revision can never match a new press.
	_menu_acks.clear()
	set_process(false)
	menu_changed.emit()


func _cancel_audio_cues() -> void:
	if is_instance_valid(_audio_channel):
		_audio_channel.call("stop")


func _audio_playback_allowed() -> bool:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr == null or not xr.is_initialized() or xr.get_session_state() != OpenXRInterface.SESSION_STATE_FOCUSED:
		return false
	if _suspended:
		return false
	# Head validity is known locally. Hand/controller mode does not gate sound.
	var tracker: XRPositionalTracker = XRServer.get_tracker("head") as XRPositionalTracker
	if tracker == null:
		return false
	var pose: XRPose = tracker.get_pose("default")
	return pose != null and pose.has_tracking_data and pose.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_NONE


func set_audio_cues_muted(value: bool) -> void:
	_audio_muted = value
	if is_instance_valid(_audio_channel):
		_audio_channel.call("set_muted", value)


func set_suspended(value: bool) -> void:
	if value and is_instance_valid(_audio_channel):
		_audio_channel.call("stop")
	if _suspended != value:
		_menu_generation += 1
	_suspended = value
	_refresh_components()
	_refresh_dynamic_processing()


func set_user_visibility_override(component_id: String, visible: Variant) -> void:
	var entry_v: Variant = _components.get(component_id, null)
	if not entry_v is Dictionary:
		return
	var entry := entry_v as Dictionary
	var spec: Dictionary = entry.get("spec", {})
	if not BlueprintContract.user_visibility_overridable(spec):
		return
	if visible == null:
		_user_visibility_overrides.erase(component_id)
	else:
		_user_visibility_overrides[component_id] = bool(visible)
	_save_user_overrides()
	_refresh_component(entry_v as Dictionary)
	menu_changed.emit()


## Id of the first active component with this primitive implementation whose
## visibility the user may override, or "" when none is declared.
func user_overridable_component_id(implementation: String) -> String:
	for component_id in _component_order:
		var entry_v: Variant = _components.get(component_id, null)
		if not entry_v is Dictionary:
			continue
		var entry := entry_v as Dictionary
		if str(entry.get("implementation", "")) != implementation:
			continue
		var spec: Dictionary = entry.get("spec", {})
		if BlueprintContract.user_visibility_overridable(spec):
			return component_id
	return ""


## The user's visibility override for a component: true/false, or null when
## the Blueprint's own visible binding applies.
func user_visibility_override(component_id: String) -> Variant:
	return _user_visibility_overrides.get(component_id, null)


func user_visibility_options() -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	for component_id in _component_order:
		var entry_v: Variant = _components.get(component_id, null)
		if not entry_v is Dictionary:
			continue
		var spec: Dictionary = (entry_v as Dictionary).get("spec", {})
		if not BlueprintContract.user_visibility_overridable(spec):
			continue
		var properties := BlueprintContract.resolved_properties(spec)
		var label := str(
			properties.get(
				"settings_label",
				properties.get("title", properties.get("text", component_id)),
			)
		).strip_edges()
		if label.is_empty():
			label = component_id
		options.append({
			"id": component_id,
			"label": label,
			"override": _user_visibility_overrides.get(component_id, null),
		})
	return options


func component_count() -> int:
	return _components.size()


func has_blueprint() -> bool:
	return not _blueprint_id.is_empty()


func component_node(component_id: String) -> Node3D:
	var entry_v: Variant = _components.get(component_id, null)
	if not entry_v is Dictionary:
		return null
	return (entry_v as Dictionary).get("node") as Node3D


func component_visible(component_id: String) -> bool:
	var entry_v: Variant = _components.get(component_id, null)
	if not entry_v is Dictionary:
		return false
	var entry := entry_v as Dictionary
	if bool(entry.get("menu", false)):
		return not _suspended and bool(entry.get("requested_visible", true))
	if bool(entry.get("external_view", false)):
		return bool(entry.get("effective_visible", false))
	var node := entry.get("node") as Node3D
	return node != null and node.visible


func _invalidate_ghost_space() -> void:
	_cancel_audio_cues()
	_ghost_context.call("invalidate")
	var affected := false
	for entry_v in _components.values():
		var entry: Dictionary = entry_v
		if str(entry.get("implementation", "")) in ["controller_model", "hand_model"]:
			var ghost := entry.get("node") as Node3D
			if ghost != null:
				ghost.call("invalidate_space")
				affected = true
		elif str(entry.get("implementation", "")) == "hand_joystick":
			var joystick := entry.get("node") as Node3D
			if joystick != null:
				joystick.call("invalidate_space") # Hidden until a newer sample.
	if affected:
		warning_raised.emit("Pause ghosts invalidated by reference-space/recenter change; republish Blueprint revision and valid snapshots")


func _poll_ghost_context() -> void:
	if bool(_ghost_context.call("poll")):
		_invalidate_ghost_space()


func _process(delta: float) -> void:
	_poll_ghost_context()
	_frame_hand_joints.clear()
	for entry_v in _dynamic_components:
		var entry := entry_v as Dictionary
		_update_anchor(entry)
		if str(entry.get("implementation", "")) in ["controller_model", "hand_model"]:
			var ghost := entry.get("node") as Node3D
			if ghost != null and ghost.visible:
				ghost.call("tick", delta)
		if str(entry.get("implementation", "")) == "status_lamp":
			_update_lamp(entry)
		if str(entry.get("implementation", "")) in ["countdown", "hand_joystick"]:
			var overlay := entry.get("node") as Node3D
			if overlay != null:
				overlay.call("tick", delta)
	_frame_hand_joints.clear()


func _create_component(spec: Dictionary) -> Dictionary:
	var component_type := str(spec.get("type", ""))
	var primitive_spec := BlueprintContract.primitive(component_type)
	var implementation := str(primitive_spec.get("implementation", ""))
	var node: Node3D
	var properties := BlueprintContract.resolved_properties(spec)
	var binding_keys: Array[String] = []
	var bindings_v: Variant = spec.get("bindings", {})
	if bindings_v is Dictionary:
		for state_key_v: Variant in (bindings_v as Dictionary).values():
			var state_key := str(state_key_v)
			if not state_key.is_empty() and state_key not in binding_keys:
				binding_keys.append(state_key)
	var entry := {
		"type": component_type,
		"implementation": implementation,
		"spec": spec,
		"properties": properties,
		"binding_keys": binding_keys,
	}
	if str(primitive_spec.get("host", "")) == "external_view":
		entry["external_view"] = true
		entry["effective_visible"] = null
		entry["effective_properties"] = {}
		return entry
	if str(primitive_spec.get("host", "")) == "system_menu":
		entry["menu"] = true
		return entry # Declarations never allocate panels or input listeners.
	match implementation:
		"choice_dialog":
			node = ChoiceDialogScript.new()
			node.call("configure", properties)
			node.connect("action_triggered", Callable(self, "_on_palm_menu_action").bind(str(spec.get("id", ""))))
		"audio_cue":
			if not is_instance_valid(_audio_channel):
				_audio_channel = AudioCueScript.new()
				_audio_channel.name = "BlueprintAudioChannel"
				_audio_channel.set("playback_allowed", Callable(self, "_audio_playback_allowed"))
				add_child(_audio_channel)
				_audio_channel.call("set_muted", _audio_muted)
			node = Node3D.new()
			node.name = "BlueprintAudio_%s" % str(spec.get("id", ""))
		"controller_haptic":
			node = ControllerHapticScript.new()
			node.name = "BlueprintHaptic_%s" % str(spec.get("id", ""))
			node.call("configure", _left_controller if properties["side"] == "left" else _right_controller)
		"controller_model", "hand_model":
			node = InputModelScript.new()
			node.name = "BlueprintInput_%s" % str(spec.get("id", ""))
			node.connect("warning_raised", func(message: String) -> void: warning_raised.emit(message))
			var configured: bool = node.call("configure", implementation, properties, _ghost_context)
			if not configured:
				node.free()
				return {}
		"ground_grid":
			node = GroundGridScript.new()
			node.name = "BlueprintGroundGrid_%s" % str(spec.get("id", ""))
			node.call("configure", properties, _parse_color(properties["color"], Color.WHITE),
				_parse_color(properties["major_color"], Color.WHITE))
		"model_lighting":
			node = ModelLightingScript.new()
			node.name = "BlueprintModelLighting_%s" % str(spec.get("id", ""))
		"input_binding":
			node = InputBindingScript.new()
			var configured: bool = node.call("configure", properties, _left_controller, _right_controller)
			if not configured:
				warning_raised.emit("Unsupported Blueprint input gesture")
				node.free()
				return {}
			node.set("target_ready", Callable(self, "_input_target_ready"))
			node.connect("action_triggered", Callable(self, "_on_palm_menu_action").bind(str(spec.get("id", ""))))
		"robot_model":
			node = RobotModelScript.new()
			node.name = "BlueprintRobot_%s" % str(spec.get("id", ""))
			node.connect("warning_raised", func(message: String) -> void: warning_raised.emit(message))
			var configured: bool = node.call("configure", properties, asset_host)
			if not configured:
				node.free()
				return {}
		"label":
			node = _create_label(spec)
		"path":
			node = PathScript.new()
			node.name = "BlueprintPath_%s" % str(spec.get("id", ""))
			node.connect("warning_raised", func(message: String) -> void: warning_raised.emit(message))
			node.call("configure", properties)
		"marker":
			node = MarkerScript.new()
			node.name = "BlueprintMarker_%s" % str(spec.get("id", ""))
			node.connect("warning_raised", func(message: String) -> void: warning_raised.emit(message))
			node.call("configure", properties)
		"status_lamp":
			node = _create_status_lamp(spec, entry)
		"countdown":
			node = CountdownScript.new()
			node.name = "BlueprintCountdown_%s" % str(spec.get("id", ""))
			node.call("configure", properties, _origin, _camera)
		"hand_joystick":
			node = HandJoystickScript.new()
			node.name = "BlueprintHandJoystick_%s" % str(spec.get("id", ""))
			var configured: bool = node.call("configure", properties, _origin)
			if not configured:
				warning_raised.emit("Invalid hand_joystick side/mode")
				node.free()
				return {}
		"fingertip_tactile":
			node = FingertipTactileScript.new()
			node.name = "BlueprintFingertipTactile_%s" % str(spec.get("id", ""))
			node.call("set_tracking_provider", _tracking_provider)
		_:
			return {}
	add_child(node)
	entry["node"] = node
	entry["local_transform"] = _parse_transform(BlueprintContract.resolved_transform(spec))
	if implementation in ["status_lamp", "controller_model", "hand_model", "countdown", "hand_joystick"] or BlueprintContract.resolved_anchor(spec) != "world":
		_dynamic_components.append(entry)
	elif implementation != "fingertip_tactile":
		_update_anchor(entry)
	return entry


func _create_label(spec: Dictionary) -> Label3D:
	var properties := BlueprintContract.resolved_properties(spec)
	var label := Label3D.new()
	label.name = "BlueprintLabel_%s" % str(spec.get("id", ""))
	label.text = str(properties.get("text", ""))
	label.font_size = int(properties["font_size"])
	label.pixel_size = float(properties["pixel_size"])
	label.outline_size = int(properties["outline_size"])
	label.no_depth_test = bool(properties["no_depth_test"])
	label.modulate = _parse_color(properties["color"], Color.WHITE)
	return label


func _create_status_lamp(spec: Dictionary, entry: Dictionary) -> Node3D:
	var properties := BlueprintContract.resolved_properties(spec)
	var root := Node3D.new()
	root.name = "BlueprintStatusLamp_%s" % str(spec.get("id", ""))
	var lamp := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	var radius := float(properties["radius"])
	sphere.radius = radius
	sphere.height = radius * 2.0
	lamp.mesh = sphere
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	material.emission_enabled = true
	lamp.material_override = material
	root.add_child(lamp)
	var label := Label3D.new()
	label.position = Vector3(radius * 1.8, radius * 0.4, 0.0)
	label.text = str(properties.get("text", ""))
	label.font_size = int(properties["font_size"])
	label.pixel_size = float(properties["pixel_size"])
	label.no_depth_test = true
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	root.add_child(label)
	entry["material"] = material
	entry["label"] = label
	entry["mesh"] = lamp
	entry["radius"] = radius
	return root


func _refresh_components(changed_keys: Variant = null) -> void:
	var filter_changes := changed_keys is Dictionary
	var menu_dirty := not filter_changes
	# Explicit declaration order also defines same-side haptic arbitration.
	for component_id in _component_order:
		var entry: Dictionary = _components[component_id]
		var implementation := str(entry.get("implementation", ""))
		var affected := not filter_changes or implementation == "input_binding"
		if filter_changes and not affected:
			for state_key_v: Variant in entry.get("binding_keys", []):
				if (changed_keys as Dictionary).has(str(state_key_v)):
					affected = true
					break
		if not affected:
			continue
		_refresh_component(entry)
		menu_dirty = menu_dirty or bool(entry.get("menu", false))
	if menu_dirty:
		menu_changed.emit()


func _refresh_component(entry: Dictionary) -> void:
	var spec: Dictionary = entry.get("spec", {})
	var properties: Dictionary = entry.get("properties", {})
	var visible := bool(_bound_value(spec, "visible", properties["visible"]))
	var component_id := str(spec.get("id", ""))
	if BlueprintContract.user_visibility_overridable(spec) \
			and _user_visibility_overrides.has(component_id):
		visible = bool(_user_visibility_overrides[component_id])
	entry["requested_visible"] = visible
	var component_type := str(entry.get("type", ""))
	var implementation := str(entry.get("implementation", ""))
	if bool(entry.get("external_view", false)):
		var effective_visible := visible and not _suspended
		var effective_properties := _resolved_properties(entry)
		var previous_visible: Variant = entry.get("effective_visible", null)
		var previous_properties: Dictionary = entry.get("effective_properties", {})
		entry["effective_visible"] = effective_visible
		entry["effective_properties"] = effective_properties
		if (
			previous_visible == null
			or bool(previous_visible) != effective_visible
			or previous_properties != effective_properties
		):
			external_view_changed.emit(
				component_id,
				component_type,
				effective_visible,
				effective_properties,
			)
		return
	var node := entry.get("node") as Node3D
	if node == null:
		return
	if implementation == "input_binding":
		node.call("set_active", visible and not _suspended)
		node.call("set_bound_state", bool(_bound_value(spec, "available", false)),
			bool(_bound_value(spec, "required", true)), str(_bound_value(spec, "acknowledged_request", "")),
			bool(_bound_value(spec, "success", false)), str(_bound_value(spec, "message", "")), _last_state_received_us)
	elif implementation == "fingertip_tactile":
		node.call("set_suspended", _suspended)
		node.call("set_enabled", visible)
		if visible and not _suspended:
			node.call(
				"update_bound_values",
				_state_values,
				spec.get("bindings", {}),
				BlueprintContract.binding_with_semantics(
					component_type, "refresh_token"
				),
			)
	else:
		_update_anchor(entry)
	match implementation:
		"choice_dialog":
			node.call("set_bound_state", str(_bound_value(spec, "request_id", "")),
				str(_bound_value(spec, "text", properties["text"])),
				bool(_bound_value(spec, "available", false)),
				str(_bound_value(spec, "acknowledged_request", "")),
				str(_bound_value(spec, "message", "")), visible and not _suspended)
		"audio_cue":
			_audio_channel.call("submit", component_id, _bound_value(spec, "pulse", null),
				_bound_value(spec, "notes", null), _bound_value(spec, "enabled", properties["enabled"]),
				_bound_value(spec, "volume", properties["volume"]), visible and not _suspended,
				int(_last_state_received_us / 1000))
		"controller_haptic":
			node.call("update_sample", _bound_value(spec, "pulse", null),
				_bound_value(spec, "amplitude", properties["amplitude"]),
				_bound_value(spec, "duration_ms", properties["duration_ms"]),
				_bound_value(spec, "enabled", properties["enabled"]), visible and not _suspended)
		"controller_model", "hand_model":
			_poll_ghost_context()
			if bool(_ghost_context.get("invalidated")):
				node.call("invalidate_space")
			else:
				node.call("update_sample",
					_bound_value(spec, "pose" if implementation == "controller_model" else "joints", null),
					_bound_value(spec, "profile", ""),
					_parse_color(_bound_value(spec, "color", Color.WHITE), Color.WHITE))
		"model_lighting":
			node.call("update_lighting", float(_bound_value(spec, "key_energy", properties["key_energy"])),
				float(_bound_value(spec, "fill_energy", properties["fill_energy"])),
				_parse_color(properties["key_color"], Color.WHITE), _parse_color(properties["fill_color"], Color.WHITE))
		"robot_model":
			node.call(
				"update_sample",
				_bound_value(spec, "joint_positions", null),
				_bound_value(spec, "base_pose", null),
				_bound_value(spec, "sample", null),
			)
		"label":
			var label := node as Label3D
			label.text = str(_bound_value(spec, "text", properties["text"]))
			label.modulate = _parse_color(
				_bound_value(spec, "color", properties["color"]),
				Color.WHITE,
			)
		"path":
			node.call(
				"update_path",
				_bound_value(spec, "points", properties["points"]),
				_parse_color(_bound_value(spec, "color", properties["color"]), Color.WHITE),
			)
		"marker":
			node.call(
				"update_marker",
				_bound_value(spec, "position", null),
				_parse_color(_bound_value(spec, "color", properties["color"]), Color.WHITE),
				str(_bound_value(spec, "text", properties["text"])),
			)
		"countdown", "hand_joystick":
			# Both hide the same frame when not visible or suspended.
			node.call("update_state", _resolved_properties(entry), visible and not _suspended)
		"status_lamp":
			var label := entry.get("label") as Label3D
			if label != null:
				label.text = str(
					_bound_value(spec, "text", properties["text"])
				)
			var material := entry.get("material") as StandardMaterial3D
			if material != null:
				var color := _status_color(
					str(_bound_value(spec, "state", "inactive")),
					properties,
				)
				material.albedo_color = color
				material.emission = Color(color.r, color.g, color.b, 1.0)


func _update_anchor(entry: Dictionary) -> void:
	var node := entry.get("node") as Node3D
	if node == null:
		return
	if _suspended or not bool(entry.get("requested_visible", true)):
		node.visible = false
		return
	var spec: Dictionary = entry.get("spec", {})
	var local_transform: Transform3D = entry.get("local_transform", Transform3D.IDENTITY)
	var anchor_transform_v: Variant = _anchor_transform(BlueprintContract.resolved_anchor(spec))
	if anchor_transform_v is Transform3D:
		node.global_transform = (anchor_transform_v as Transform3D) * local_transform
		var placement_id := str(spec.get("id", ""))
		if str(entry.get("implementation", "")) == "ground_grid":
			var properties: Dictionary = entry.get("properties", {})
			placement_id = str(properties.get("placement_target", ""))
		node.global_position += Vector3(_local_view_offsets.get(placement_id, Vector3.ZERO))
		node.visible = true
	else:
		node.visible = false


func _refresh_dynamic_processing() -> void:
	set_process(not _suspended and not _dynamic_components.is_empty())


func menu_entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var shared := {}
	for id in _component_order:
		var entry: Dictionary = _components[id]
		if not bool(entry.get("menu", false)):
			continue
		var spec: Dictionary = entry["spec"]
		for declaration in MenuDeclarations.entries(spec, BlueprintContract.primitive(str(spec["type"]))):
			var contract: Dictionary = declaration["contract"]
			var display: Dictionary = declaration["display"]
			var kind := str(display["kind"])
			var select := kind == "select"
			var value: Variant = false
			if select or kind == "text":
				value = str(_state_values.get(contract["value_binding"], ""))
			elif kind == "toggle":
				value = bool(_state_values.get(contract["value_binding"], false))
			var available := bool(_state_values.get(contract["available_binding"], contract["available_default"])) and not _suspended
			var visible := bool(entry.get("requested_visible", true)) and not _suspended
			var key: String = declaration["item_key"]
			if not key.is_empty() and shared.has(key):
				# First declaration is canonical; hiding either alias hides the row.
				var row: Dictionary = result[int(shared[key])]
				row["visible"] = bool(row["visible"]) and visible
				row["available"] = bool(row["available"]) and available
				continue
			if not key.is_empty():
				shared[key] = result.size()
			var event_name := str(declaration["event"])
			var row := {
				"token": {"runtime": get_instance_id(), "generation": _menu_generation,
					"blueprint_id": _blueprint_id, "revision": _blueprint_revision,
					"component_id": id, "event": event_name},
				"kind": kind,
				"title": _bound_menu_text(str(display["title_binding"]), str(contract["title"])),
				"value": value, "available": available, "visible": visible,
				"unavailable_text": contract["unavailable"],
				# controller_menu only: the menu-bottom detail text.
				"detail": _bound_menu_text(str(display["menu_detail_binding"]), ""),
				# Second line of the row itself.
				"subtitle": _bound_menu_text(str(display["subtitle_binding"]), str(display["detail"])),
				"order": int(display["order"]),
				"style": str(display["style"]) if kind == "action" else "normal",
				"highlight": bool(_state_values.get(str(display["highlight_binding"]), false)) \
					if not str(display["highlight_binding"]).is_empty() else false,
			}
			_add_menu_ack_fields(row, display, id, event_name)
			if select:
				var options: Array[String] = []
				var options_v: Variant = _state_values.get(contract["options_binding"], [])
				if options_v is Array:
					for option_v: Variant in options_v as Array:
						options.append(str(option_v))
				row["select"] = true
				row["options"] = options
				row["text"] = contract["empty"] if str(value).is_empty() else value
				row["dialog_title"] = row["title"] if str(contract["dialog_title"]).is_empty() \
					else contract["dialog_title"]
				row["confirm_text"] = contract["confirm"]
				row["cancel_text"] = contract["cancel"]
			elif kind == "text":
				# The row shows the host-echoed text, or the hint while empty.
				var shown := str(value) if not str(value).is_empty() else str(contract["placeholder"])
				row["text"] = shown
				row["unavailable_text"] = shown
				row["placeholder"] = contract["placeholder"]
				row["max_length"] = contract["max_length"]
				row["submit_text"] = contract["submit_text"]
			elif kind == "action":
				var text := _bound_menu_text(str(display["text_binding"]), str(display["text"]))
				row["text"] = text
				# Empty unavailable_text keeps the main text, greyed out.
				row["unavailable_text"] = text if str(contract["unavailable"]).is_empty() else contract["unavailable"]
				row["intent"] = _bound_menu_text(str(display["intent_binding"]), "")
			else:
				row["text"] = _bound_menu_text(
					str(display["text_binding"]), str(contract["on"] if bool(value) else contract["off"])
				)
			result.append(row)
	return result


## A bound string replaces the static fallback once BlueprintState carries it.
func _bound_menu_text(state_key: String, fallback: String) -> String:
	if state_key.is_empty() or not _state_values.has(state_key):
		return fallback
	return str(_state_values[state_key])


static func _menu_ack_key(component_id: String, event_name: String) -> String:
	return "%s\n%s" % [component_id, event_name]


func _add_menu_ack_fields(row: Dictionary, display: Dictionary, component_id: String, event_name: String) -> void:
	var sequence_key := str(display["ack_sequence_binding"])
	var record_v: Variant = _menu_acks.get(_menu_ack_key(component_id, event_name), null)
	var record: Dictionary = record_v as Dictionary if record_v is Dictionary else {}
	if int(record.get("generation", -1)) != _menu_generation:
		record = {}
	var emitted := int(record.get("sequence", 0))
	var result_value := str(_state_values.get(str(display["ack_result_binding"]), "")) \
		if not str(display["ack_result_binding"]).is_empty() else ""
	var ack_value: Variant = _state_values.get(sequence_key, null) if not sequence_key.is_empty() else null
	var matched := not sequence_key.is_empty() and not record.is_empty() \
		and result_value in MENU_ACK_RESULTS \
		and menu_ack_matches(ack_value, emitted, record.get("baseline", null))
	row["ack_bound"] = not sequence_key.is_empty()
	row["ack_emitted"] = emitted
	row["ack_match"] = matched
	row["ack_result"] = result_value if matched else ""
	row["ack_text"] = _bound_menu_text(str(display["ack_text_binding"]), "") if matched else ""


## An acknowledgement belongs to a row only when it names the sequence that
## row last emitted and differs from the value bound when it was emitted.
static func menu_ack_matches(ack_value: Variant, emitted_sequence: int, baseline: Variant) -> bool:
	if emitted_sequence <= 0 or not (ack_value is int or ack_value is float):
		return false
	if int(ack_value) != emitted_sequence:
		return false
	return not (baseline is int or baseline is float) or int(baseline) != int(ack_value)


func _record_menu_ack(component_id: String, event_name: String, spec: Dictionary) -> void:
	var bindings_v: Variant = spec.get("bindings", {})
	var bindings: Dictionary = bindings_v as Dictionary if bindings_v is Dictionary else {}
	var sequence_key := str(bindings.get("ack_sequence", ""))
	_menu_acks[_menu_ack_key(component_id, event_name)] = {
		"sequence": _event_sequence,
		"generation": _menu_generation,
		"baseline": _state_values.get(sequence_key, null) if not sequence_key.is_empty() else null,
	}
	# Deferred: dispatch runs inside the menu's own press handling.
	call_deferred("emit_signal", "menu_changed")


func dispatch_menu(token: Dictionary, expected_value: bool) -> bool:
	# Check the current source generation and resolved item, never a remote
	# action name. A queued click cannot cross disconnect/replacement/suspension.
	for row in menu_entries():
		if row["token"] == token and bool(row["visible"]) and bool(row["available"]) \
				and str(row.get("kind", "")) == "toggle" and bool(row["value"]) == expected_value:
			_on_palm_menu_action(StringName(token["event"]), not expected_value, str(token["component_id"]))
			return true
	return false


## Free-text counterpart of dispatch_menu: the same token checks, then emits
## the submitted text as the event value. Empty (after trimming) or over-long
## text is dropped here; the host still owns trimming and validation.
func submit_menu_text(token: Dictionary, text: String) -> bool:
	if text.strip_edges().is_empty():
		return false
	for row in menu_entries():
		if row["token"] == token and row["kind"] == "text" and bool(row["visible"]) \
				and bool(row["available"]):
			if text.length() > int(row["max_length"]):
				warning_raised.emit("Blueprint text input exceeds max_length")
				return false
			_on_palm_menu_action(StringName(token["event"]), text, str(token["component_id"]))
			return true
	return false


## Confirm of a menu_select dialog: emits the chosen option string. Like
## dispatch_menu, a stale token or an option no longer offered emits nothing.
func dispatch_menu_select(token: Dictionary, choice: String) -> bool:
	for row in menu_entries():
		if row["token"] == token and bool(row["visible"]) and bool(row["available"]) \
				and bool(row.get("select", false)) and choice in (row["options"] as Array):
			_on_palm_menu_action(StringName(token["event"]), choice, str(token["component_id"]))
			return true
	return false


## Press of a momentary menu_action row. `shown_intent` is the bound intent the
## menu displayed at press time; it is the event value. A stale token or an
## intent the robot has since changed emits nothing (the robot never receives
## an action for a state the user did not see).
func dispatch_menu_action(token: Dictionary, shown_intent: String) -> bool:
	for row in menu_entries():
		if row["token"] == token and bool(row["visible"]) and bool(row["available"]) \
				and str(row.get("kind", "")) == "action" and str(row.get("intent", "")) == shown_intent:
			_on_palm_menu_action(StringName(token["event"]), shown_intent, str(token["component_id"]))
			return true
	return false


func _on_palm_menu_action(
	internal_action: StringName,
	proposed_value: Variant,
	component_id: String,
) -> void:
	var entry_v: Variant = _components.get(component_id, null)
	if not entry_v is Dictionary:
		return
	var entry := entry_v as Dictionary
	var spec: Dictionary = entry.get("spec", {})
	var primitive_spec := BlueprintContract.primitive(str(spec.get("type", "")))
	var events_v: Variant = primitive_spec.get("events", {})
	if not events_v is Dictionary:
		warning_raised.emit("Blueprint primitive has no event contract")
		return
	var event_name := "secondary_action" if internal_action == &"secondary_action" else "action"
	var event_spec_v: Variant = (events_v as Dictionary).get(event_name, null)
	if not event_spec_v is Dictionary:
		warning_raised.emit("Blueprint primitive does not support action events")
		return
	var event_spec := event_spec_v as Dictionary
	var action_property := str(event_spec.get("action_property", ""))
	var properties: Dictionary = entry.get("properties", {})
	var action := str(properties.get(action_property, ""))
	if action.is_empty():
		warning_raised.emit("Blueprint action property is empty")
		return
	if str(entry.get("implementation", "")) == "choice_dialog":
		var request: Variant = JSON.parse_string(str(proposed_value))
		if _suspended or not bool(_bound_value(spec, "visible", false)) or not bool(_bound_value(spec, "available", false)):
			return
		if not request is Dictionary or str(request.get("request_id", "")) != str(_bound_value(spec, "request_id", "")):
			return
		if str(request.get("choice", "")) not in properties.get("choices", []):
			return
	var value: Variant = proposed_value
	if value == null:
		value = not bool(_bound_value(spec, "value", false))
	if not BlueprintContract.value_matches_type(value, str(event_spec.get("value_type", ""))):
		warning_raised.emit("Blueprint action value has invalid type")
		return
	_event_sequence += 1
	event_emitted.emit({
		"schema": BlueprintContract.EVENT_SCHEMA,
		"blueprint_id": _blueprint_id,
		"blueprint_revision": _blueprint_revision,
		"sequence": _event_sequence,
		"timestamp_ns": Time.get_ticks_usec() * 1000,
		"component_id": component_id,
		"action": action,
		"value": value,
	})
	if bool(entry.get("menu", false)):
		_record_menu_ack(component_id, event_name, spec)


func _update_lamp(entry: Dictionary) -> void:
	var material := entry.get("material") as StandardMaterial3D
	if material == null:
		return
	_ensure_lamp_layer(entry, material)
	var spec: Dictionary = entry.get("spec", {})
	var properties: Dictionary = entry.get("properties", {})
	var state := str(_bound_value(spec, "state", "inactive"))
	var color := _status_color(state, properties)
	if state in properties.get("pulse_states", []):
		var phase := float(Time.get_ticks_usec()) / 1000000.0 * TAU * float(properties.get("pulse_hz", 2.0))
		var brightness := 0.3 + 0.7 * (sin(phase) * 0.5 + 0.5)
		color = Color(color.r * brightness, color.g * brightness, color.b * brightness, color.a)
	material.albedo_color = color
	material.emission = Color(color.r, color.g, color.b, 1.0)


## Lamp meshes sit in the projection layer, which every composition-layer
## panel (video status bar, sidecar, menus) covers regardless of depth
## settings. Mirror the lamp into a top-sorted composition layer once the
## origin is live; the layer frees itself when the lamp node goes away.
func _ensure_lamp_layer(entry: Dictionary, material: StandardMaterial3D) -> void:
	if is_instance_valid(entry.get("layer")):
		return
	var root := entry.get("node") as Node3D
	if root == null or not root.is_inside_tree() or _origin == null or not _origin.is_inside_tree():
		return
	entry["layer"] = CompositionLampLayerScript.attach(
		_origin, root, entry.get("mesh") as MeshInstance3D, material, float(entry.get("radius", 0.01))
	)


func _input_target_ready(component_id: String) -> bool:
	if component_id.is_empty():
		return true
	var node := component_node(component_id)
	return node != null and node.has_method("is_asset_ready") and bool(node.call("is_asset_ready"))


func controller_status() -> Dictionary:
	var status := {"present": false, "required": false, "pending": false, "available": false, "message": "", "target_component": ""}
	for entry_v in _components.values():
		var entry: Dictionary = entry_v
		if str(entry.get("implementation", "")) == "input_binding":
			var node := entry.get("node") as Node
			if node != null:
				status = node.call("ui_status")
	var target := recenter_target()
	if not target.is_empty():
		var model := component_node(target)
		if not bool(model.call("is_asset_ready")):
			status["required"] = true
			var error: String = model.call("asset_error")
			status["pending"] = error.is_empty()
			status["message"] = error if not error.is_empty() else tr("UI_ROBOT_MODEL_LOADING")
		elif not bool(model.call("sample_is_fresh")):
			status["required"] = true
	return status


func recenter_target() -> String:
	var models: Array[String] = []
	var target := ""
	for id in _component_order:
		var entry: Dictionary = _components[id]
		if str(entry.get("implementation", "")) == "robot_model":
			models.append(id)
		elif str(entry.get("implementation", "")) == "input_binding":
			var properties: Dictionary = entry.get("properties", {})
			target = str(properties.get("target_component", ""))
	if not target.is_empty():
		return target if target in models else ""
	return models[0] if models.size() == 1 else ""


func can_recenter() -> bool:
	var target := recenter_target()
	return not target.is_empty() and _input_target_ready(target)


func recenter_robot(distance: float = 2.0) -> bool:
	if _camera == null or not can_recenter() or not is_finite(distance) or distance <= 0:
		return false
	var target := recenter_target()
	var model := component_node(target)
	var current: Vector3 = model.call("base_world_position")
	var shift_v: Variant = front_translation(_camera.global_transform, current, distance)
	if not shift_v is Vector3:
		return false
	_invalidate_ghost_space()
	_local_view_offsets[target] = Vector3(_local_view_offsets.get(target, Vector3.ZERO)) + (shift_v as Vector3)
	_update_anchor(_components[target])
	for entry_v in _components.values():
		var entry: Dictionary = entry_v
		if str(entry.get("implementation", "")) == "ground_grid":
			_update_anchor(entry)
	return true


static func front_translation(head: Transform3D, current: Vector3, distance: float) -> Variant:
	if not head.is_finite() or not current.is_finite() or not is_finite(distance) or distance <= 0:
		return null
	var forward := -head.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		# Looking straight up/down still has a meaningful horizontal right axis.
		forward = Vector3.UP.cross(head.basis.x)
	if forward.length_squared() < 0.0001:
		return null
	var desired := head.origin + forward.normalized() * distance
	desired.y = current.y # Keep ground height; do not move/rotate the simulation.
	return desired - current


func _bound_value(spec: Dictionary, property: String, fallback: Variant) -> Variant:
	var bindings: Dictionary = spec.get("bindings", {})
	var key := str(bindings.get(property, ""))
	return _state_values.get(key, fallback) if not key.is_empty() else fallback


func _resolved_properties(entry: Dictionary) -> Dictionary:
	var spec: Dictionary = entry.get("spec", {})
	var properties: Dictionary = (entry.get("properties", {}) as Dictionary).duplicate()
	var bindings_v: Variant = spec.get("bindings", {})
	if not bindings_v is Dictionary:
		return properties
	for property_v in (bindings_v as Dictionary).keys():
		var property := str(property_v)
		if property == "visible":
			continue
		properties[property] = _bound_value(spec, property, properties.get(property))
	return properties


static func _changed_state_keys(previous: Dictionary, current: Dictionary) -> Dictionary:
	var changed := {}
	for key_v: Variant in previous:
		if not current.has(key_v) or previous[key_v] != current[key_v]:
			changed[str(key_v)] = true
	for key_v: Variant in current:
		if not previous.has(key_v):
			changed[str(key_v)] = true
	return changed


func _anchor_transform(anchor: String) -> Variant:
	match anchor:
		"world":
			return Transform3D.IDENTITY
		"head":
			return _camera.global_transform if _camera != null else null
		"left_controller":
			return _left_controller.global_transform if _left_controller != null else null
		"right_controller":
			return _right_controller.global_transform if _right_controller != null else null
		"left_palm":
			return _tracked_palm_transform(HAND_LEFT)
		"right_palm":
			return _tracked_palm_transform(HAND_RIGHT)
		_:
			return null


func _tracked_palm_transform(hand: int) -> Variant:
	if _tracking_provider == null or not _tracking_provider.has_method("get_hand_joints"):
		return null
	var joints := _hand_joints(hand)
	if joints.size() <= PALM_JOINT or not joints[PALM_JOINT] is Dictionary:
		return null
	var palm := joints[PALM_JOINT] as Dictionary
	if not bool(palm.get("tracked", false)):
		return null
	var position_v: Variant = palm.get("position", null)
	var rotation_v: Variant = palm.get("rotation", null)
	if not position_v is Vector3 or not rotation_v is Quaternion:
		return null
	var local_transform := Transform3D(Basis(rotation_v as Quaternion), position_v as Vector3)
	return (
		(_origin.global_transform if _origin != null else Transform3D.IDENTITY)
		* local_transform
	)


func _hand_joints(hand: int) -> Array:
	if _frame_hand_joints.has(hand):
		return _frame_hand_joints[hand] as Array
	var joints: Array = []
	if _tracking_provider != null and _tracking_provider.has_method("get_hand_joints"):
		joints = _tracking_provider.call("get_hand_joints", hand)
	_frame_hand_joints[hand] = joints
	return joints


static func _parse_transform(value: Variant) -> Transform3D:
	if not value is Dictionary:
		return Transform3D.IDENTITY
	var data := value as Dictionary
	var transform_spec: Dictionary = BlueprintPrimitiveSpec.TRANSFORM
	var position_default: Variant = (transform_spec["position"] as Dictionary)["default"]
	var rotation_default: Variant = (transform_spec["rotation"] as Dictionary)["default"]
	var scale_default: Variant = (transform_spec["scale"] as Dictionary)["default"]
	var position := _vector3(data.get("position", position_default), Vector3.ZERO)
	var rotation_values: Variant = data.get("rotation", rotation_default)
	var rotation := Quaternion.IDENTITY
	if rotation_values is Array and (rotation_values as Array).size() >= 4:
		var values := rotation_values as Array
		rotation = Quaternion(
			float(values[0]), float(values[1]), float(values[2]), float(values[3])
		).normalized()
	var scale := _vector3(data.get("scale", scale_default), Vector3.ONE)
	return Transform3D(Basis(rotation).scaled(scale), position)


static func _vector3(value: Variant, fallback: Vector3) -> Vector3:
	if value is Array and (value as Array).size() >= 3:
		var values := value as Array
		return Vector3(float(values[0]), float(values[1]), float(values[2]))
	return fallback


static func _parse_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value as Color
	if value is String and Color.html_is_valid(str(value)):
		return Color.from_string(str(value), fallback)
	if value is Array and (value as Array).size() >= 3:
		var values := value as Array
		return Color(
			float(values[0]),
			float(values[1]),
			float(values[2]),
			float(values[3]) if values.size() >= 4 else 1.0,
		)
	return fallback


static func _status_color(state: String, properties: Dictionary) -> Color:
	var defaults := {
		"active": Color(0.08, 1.0, 0.28, 1.0),
		"warning": Color(1.0, 0.72, 0.18, 1.0),
		"error": Color(1.0, 0.20, 0.16, 1.0),
		"inactive": Color(0.32, 0.34, 0.38, 0.95),
	}
	var colors_v: Variant = properties.get("colors", {})
	var colors: Dictionary = colors_v if colors_v is Dictionary else {}
	return _parse_color(colors.get(state, defaults.get(state, defaults["inactive"])), defaults["inactive"])


func _load_user_overrides() -> void:
	_user_visibility_overrides.clear()
	if _blueprint_id.is_empty():
		return
	var config := ConfigFile.new()
	if config.load(OVERRIDES_PATH) != OK:
		return
	for key in config.get_section_keys(_blueprint_id):
		_user_visibility_overrides[str(key)] = bool(
			config.get_value(_blueprint_id, key, true)
		)


func _save_user_overrides() -> void:
	if _blueprint_id.is_empty():
		return
	var config := ConfigFile.new()
	config.load(OVERRIDES_PATH)
	config.erase_section(_blueprint_id)
	for component_id in _user_visibility_overrides:
		config.set_value(
			_blueprint_id,
			str(component_id),
			bool(_user_visibility_overrides[component_id]),
		)
	config.save(OVERRIDES_PATH)
