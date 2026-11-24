extends RefCounted

const CASE_ID := "blueprint.runtime"
const RuntimeScript = preload(
	"res://scripts/blueprint/blueprint_runtime.gd"
)
const RobotModelScript = preload("res://scripts/blueprint/robot_model_view.gd")
const PathScript = preload("res://scripts/blueprint/path_view.gd")
const MarkerScript = preload("res://scripts/blueprint/marker_view.gd")
const TeleopControllerScript = preload(
	"res://scripts/app/modes/teleop_controller.gd"
)
const SessionScript = preload("res://scripts/network/session.gd")
const SystemMenuHostScript = preload("res://scripts/blueprint/system_menu_host.gd")
const SystemMenuBlueprintScript = preload("res://scripts/blueprint/system_menu_blueprint.gd")


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_check_haptics(t)
	_check_audio_cues(t)
	var rigid_view := RobotModelScript.new()
	t.is_true(
		rigid_view.configure(
			{
				"asset_sha256": "a".repeat(64),
				"asset_size": 100,
				"asset_port": 63904,
				"joint_names": [],
			},
			"127.0.0.1",
		),
		"zero-joint rigid model is accepted",
	)
	t.is_true(
		rigid_view.update_sample([], [0, 0, 0, 0, 0, 0, 1], 1),
		"zero-joint rigid model accepts a base-pose sample",
	)
	rigid_view.free()
	var path_view := PathScript.new()
	path_view.configure(BlueprintContract.resolved_properties({"type": "path"}))
	t.is_true(
		path_view.update_path([0, 0, 0, 0, 0, 0, 1, 0, 0], Color.WHITE),
		"path accepts finite points",
	)
	var path_mesh := path_view.mesh as ArrayMesh
	t.eq(path_mesh.surface_get_array_len(0), 8, "path drops repeated points")
	t.eq(path_mesh.surface_get_array_index_len(0), 36, "open path has one segment and two caps")
	t.is_false(
		path_view.update_path([0, 0, 0, NAN, 0, 0], Color.WHITE),
		"path rejects non-finite points",
	)
	t.eq(path_mesh.surface_get_array_len(0), 8, "rejected points keep the previous path")
	path_view.free()
	var closed_path := PathScript.new()
	closed_path.configure(
		BlueprintContract.resolved_properties({"type": "path", "properties": {"closed": true}})
	)
	t.is_true(
		closed_path.update_path([0, 0, 0, 1, 0, 0, 1, 0, 1, 0, 0, 0], Color.WHITE),
		"closed path accepts a loop that repeats its first point",
	)
	t.eq(
		(closed_path.mesh as ArrayMesh).surface_get_array_index_len(0),
		72,
		"closed path joins its last point to the first without a duplicate",
	)
	closed_path.free()
	var marker_warnings: Array[String] = []
	var fallback_marker := MarkerScript.new()
	fallback_marker.warning_raised.connect(
		func(message: String) -> void: marker_warnings.append(message)
	)
	fallback_marker.configure(
		BlueprintContract.resolved_properties({"type": "marker", "properties": {"shape": "cube"}})
	)
	t.eq(marker_warnings.size(), 1, "an unknown marker shape raises one warning")
	var fallback_part := (
		(fallback_marker.get_child(0) as Node3D).get_child(0) as Node3D
	).get_child(0) as MeshInstance3D
	t.is_true(fallback_part.mesh is SphereMesh, "an unknown marker shape falls back to a sphere")
	t.is_false(
		fallback_marker.update_marker([0, 0], Color.WHITE, ""),
		"marker rejects a malformed position",
	)
	fallback_marker.free()
	t.is_true(
		SessionScript.descriptor_supports_blueprint({
			"capabilities": {
				BlueprintPrimitiveSpec.CAPABILITY: true,
				BlueprintPrimitiveSpec.SPEC_HASH_CAPABILITY: BlueprintPrimitiveSpec.SPEC_SHA256,
			},
		}),
		"headset accepts its own descriptor spec hash",
	)
	t.is_true(
		SessionScript.descriptor_supports_blueprint({
			"capabilities": {
				BlueprintPrimitiveSpec.CAPABILITY: true,
				BlueprintPrimitiveSpec.SPEC_HASH_CAPABILITY: "older-or-newer-minor",
			},
		}),
		"headset accepts any blueprint_v1 host regardless of minor spec hash",
	)
	t.is_false(
		SessionScript.descriptor_supports_blueprint({
			"capabilities": {BlueprintPrimitiveSpec.SPEC_HASH_CAPABILITY: BlueprintPrimitiveSpec.SPEC_SHA256},
		}),
		"headset requires blueprint_v1",
	)
	t.is_true(
		(SessionScript.hello_payload().get("capabilities", []) as Array).has(
			SessionScript.LEGACY_BLUEPRINT_SPEC_CAPABILITIES[0]
		),
		"Hello keeps the spec capability published 0.2.x bridges require",
	)
	t.is_true(
		SessionScript.DEDICATED_TELEMETRY_CAPABILITY \
			in (SessionScript.hello_payload().get("capabilities", []) as Array),
		"headset negotiates the dedicated telemetry channel in Hello",
	)
	t.is_true(
		"blueprint_text_input_v1" in (SessionScript.hello_payload().get("capabilities", []) as Array),
		"Hello advertises text_input so the bridge does not withhold prompt rows",
	)
	var json_envelope := {
		"revision": 2.0,
		"sequence": 3.0,
		"timestamp_ns": 4.0,
		"fraction": 1.5,
	}
	SessionScript._normalize_json_wire_integers(
		json_envelope, ["revision", "sequence", "timestamp_ns", "fraction"]
	)
	t.is_true(json_envelope["revision"] is int, "JSON revision is normalized to int")
	t.is_true(json_envelope["sequence"] is int, "JSON sequence is normalized to int")
	t.is_true(json_envelope["timestamp_ns"] is int, "JSON timestamp is normalized to int")
	t.is_true(json_envelope["fraction"] is float, "fractional JSON numbers stay floats")
	for value_type_v in BlueprintPrimitiveSpec.VALUE_TYPE_CONFORMANCE:
		var value_type := str(value_type_v)
		var cases := BlueprintPrimitiveSpec.VALUE_TYPE_CONFORMANCE[value_type_v] as Dictionary
		for value_v in cases.get("valid", []) as Array:
			t.is_true(
				BlueprintContract.value_matches_type(value_v, value_type),
				"generated %s valid case is accepted" % value_type,
			)
		for value_v in cases.get("invalid", []) as Array:
			t.is_false(
				BlueprintContract.value_matches_type(value_v, value_type),
				"generated %s invalid case is rejected" % value_type,
				)
	for value_v in BlueprintPrimitiveSpec.WIRE_INTEGER_CONFORMANCE.get("valid", []) as Array:
		t.is_true(
			BlueprintContract.wire_integer_matches_type(value_v),
			"generated valid wire integer is accepted",
		)
	for value_v in BlueprintPrimitiveSpec.WIRE_INTEGER_CONFORMANCE.get("invalid", []) as Array:
		t.is_false(
			BlueprintContract.wire_integer_matches_type(value_v),
			"generated invalid wire integer is rejected",
		)
	for anchor_v in BlueprintPrimitiveSpec.ANCHORS:
		t.is_true(
			str(anchor_v) in RuntimeScript.ANCHOR_IMPLEMENTATIONS,
			"every generated anchor is registered by BlueprintRuntime",
		)
		t.eq(
			RuntimeScript.ANCHOR_IMPLEMENTATIONS.get(str(anchor_v)),
			(BlueprintPrimitiveSpec.ANCHOR_SPECS[anchor_v] as Dictionary).get("tracking"),
			"every registered anchor keeps the generated tracking contract",
		)
	for primitive_name_v in BlueprintPrimitiveSpec.PRIMITIVES:
		var primitive := BlueprintPrimitiveSpec.PRIMITIVES[primitive_name_v] as Dictionary
		var implementation := str(primitive.get("implementation", ""))
		var implementation_contract: Dictionary = {}
		if str(primitive.get("host", "")) == "node3d":
			t.is_true(
				implementation in RuntimeScript.NODE_IMPLEMENTATIONS,
				"every generated node implementation is registered by BlueprintRuntime",
			)
			implementation_contract = RuntimeScript.NODE_IMPLEMENTATIONS.get(
				implementation, {}
			) as Dictionary
		elif str(primitive.get("host", "")) == "system_menu":
			implementation_contract = RuntimeScript.MENU_IMPLEMENTATIONS.get(implementation, {})
		elif str(primitive.get("host", "")) == "external_view":
			t.is_true(
				implementation \
					in TeleopControllerScript.BLUEPRINT_EXTERNAL_VIEW_IMPLEMENTATIONS,
				"every generated external view implementation is registered by its host",
			)
			implementation_contract = TeleopControllerScript.BLUEPRINT_EXTERNAL_VIEW_CONTRACTS.get(
				implementation, {}
			) as Dictionary
		t.eq(
			_sorted_strings(implementation_contract.get("properties", [])),
			_sorted_strings((primitive.get("properties", {}) as Dictionary).keys()),
			"the implementation consumes every generated property",
		)
		t.eq(
			_sorted_strings(implementation_contract.get("bindings", [])),
			_sorted_strings((primitive.get("bindings", {}) as Dictionary).keys()),
			"the implementation consumes every generated binding",
		)
		t.eq(
			_sorted_strings(implementation_contract.get("events", [])),
			_sorted_strings((primitive.get("events", {}) as Dictionary).keys()),
			"the implementation consumes every generated event",
		)
		for event_name_v in (primitive.get("events", {}) as Dictionary):
			t.is_true(
				str(event_name_v) in RuntimeScript.EVENT_IMPLEMENTATIONS,
				"every generated event implementation is registered by BlueprintRuntime",
			)

	var compatible_bindings := {
		"schema": BlueprintContract.BLUEPRINT_SCHEMA,
		"blueprint_id": "compatible-bindings",
		"revision": 1,
		"components": [
			{"id": "label", "type": "label", "bindings": {"text": "shared"}},
			{"id": "status", "type": "status_lamp", "bindings": {"state": "shared"}},
		],
	}
	t.is_true(
		(BlueprintContract.parse_blueprint(compatible_bindings).get("errors", []) as Array).is_empty(),
		"binding requiredness does not change the shared state value contract",
	)
	var conflicting_bindings := compatible_bindings.duplicate(true)
	conflicting_bindings["blueprint_id"] = "conflicting-bindings"
	(conflicting_bindings["components"] as Array).append({
		"id": "menu",
		"type": "palm_menu",
		"properties": {"title": "Menu", "action": "toggle"},
		"bindings": {"value": "shared"},
	})
	t.is_false(
		(BlueprintContract.parse_blueprint(conflicting_bindings).get("errors", []) as Array).is_empty(),
		"one state key cannot have conflicting generated value contracts",
	)
	t.is_false(
		BlueprintContract.validate_bound_values(
			(compatible_bindings.get("components", []) as Array),
			{"shared_typo": "ready"},
		).is_empty(),
		"state keys not declared by any binding are rejected",
	)
	var invalid_transform := compatible_bindings.duplicate(true)
	invalid_transform["blueprint_id"] = "invalid-transform"
	((invalid_transform["components"] as Array)[0] as Dictionary)["transform"] = "identity"
	t.is_false(
		(BlueprintContract.parse_blueprint(invalid_transform).get("errors", []) as Array).is_empty(),
		"a non-object transform cannot be replaced silently by generated defaults",
	)
	var newer_minor := compatible_bindings.duplicate(true)
	newer_minor["blueprint_id"] = "newer-minor"
	((newer_minor["components"] as Array)[0] as Dictionary)["properties"] = {"future_style": "x"}
	((newer_minor["components"] as Array)[0] as Dictionary)["bindings"] = {
		"text": "shared", "future_glow": "glow",
	}
	(newer_minor["components"] as Array).append(
		{"id": "hologram", "type": "future_hologram", "bindings": {"visible": "holo_on"}}
	)
	var newer_parsed := BlueprintContract.parse_blueprint(newer_minor)
	t.is_true(
		(newer_parsed.get("errors", []) as Array).is_empty(),
		"a newer minor Blueprint parses once unknown entries are dropped",
	)
	t.eq(
		((newer_parsed["blueprint"] as Dictionary)["components"] as Array).size(), 2,
		"an unknown primitive type is dropped, known components stay",
	)
	t.eq((newer_parsed.get("ignored", []) as Array).size(), 3, "every dropped entry is reported")
	var ignored_keys: Array = newer_parsed.get("ignored_state_keys", [])
	ignored_keys.sort()
	t.eq(ignored_keys, ["glow", "holo_on"], "state keys only dropped bindings used are ignorable")
	await _check_newer_minor_through_session(newer_minor, t)
	var origin := XROrigin3D.new()
	var camera := XRCamera3D.new()
	var left_controller := XRController3D.new()
	var right_controller := XRController3D.new()
	var tracking_provider := Node.new()
	var runtime := RuntimeScript.new()
	var runtime_warnings: Array[String] = []
	var menu_change_count := 0
	runtime.warning_raised.connect(func(message: String) -> void: runtime_warnings.append(message))
	runtime.menu_changed.connect(func() -> void: menu_change_count += 1)
	origin.add_child(camera)
	origin.add_child(left_controller)
	origin.add_child(right_controller)
	origin.add_child(tracking_provider)
	origin.add_child(runtime)
	var external_views: Array[String] = []
	external_views.assign(TeleopControllerScript.BLUEPRINT_EXTERNAL_VIEW_IMPLEMENTATIONS)
	runtime.configure(
		origin,
		camera,
		left_controller,
		right_controller,
		tracking_provider,
		external_views,
	)
	var builtin_changes: Array[Dictionary] = []
	runtime.external_view_changed.connect(
		func(
			component_id: String,
			component_type: String,
			visible: bool,
			properties: Dictionary,
		) -> void:
			builtin_changes.append({
				"id": component_id,
				"type": component_type,
				"visible": visible,
				"properties": properties.duplicate(true),
			})
	)

	var blueprint_id := "unit.blueprint.%d" % Time.get_ticks_usec()
	# Contract-only case: the separate device case loads an actual robot-hosted
	# G1. This fixture must not depend on any Inside Robot bundle.
	var robot_joint_names: Array = ["left_knee_joint"]
	runtime.asset_host = "127.0.0.1"
	var blueprint := {
		"schema": BlueprintContract.BLUEPRINT_SCHEMA,
		"blueprint_id": blueprint_id,
		"revision": 2,
		"components": [
			{
				"id": "message",
				"type": "label",
				"anchor": "world",
				"properties": {"text": "Waiting", "visible": true, "font_size": 28},
				"bindings": {"text": "robot.message", "visible": "ui.message_visible"},
				"user_overridable": true,
			},
			{
				"id": "status",
				"type": "status_lamp",
				"anchor": "right_controller",
				"properties": {"text": "Robot"},
				"bindings": {"state": "robot.state", "text": "robot.name"},
				"user_overridable": false,
			},
			{
				"id": "hand_control",
				"type": "palm_menu",
				"properties": {"title": "Hand control", "action": "toggle_unlock"},
				"bindings": {"value": "hand.unlocked", "available": "hand.available"},
				"user_overridable": true,
			},
			{
				"id": "touch",
				"type": "fingertip_tactile",
				"anchor": "world",
				"properties": {"settings_label": "Fingertip touch"},
				"bindings": {
					"left_normal": "left.touch.normal",
					"left_tangential": "left.touch.tangential",
					"left_direction": "left.touch.direction",
					"left_proximity": "left.touch.proximity",
					"left_status": "left.touch.status",
					"sample": "touch.sample_ns",
				},
				"user_overridable": true,
			},
			{
				"id": "fpv",
				"type": "video_panel",
				"anchor": "world",
				"properties": {
					"follow_camera": true,
					"settings_label": "First-person video",
				},
				"bindings": {
					"visible": "video.visible",
					"follow_camera": "video.follow_camera",
				},
				"user_overridable": true,
			},
			{
				"id": "controller_help",
				"type": "controller_help",
				"anchor": "world",
				"properties": {"settings_label": "Controller help"},
				"bindings": {},
				"user_overridable": true,
			},
			{
				"id": "control_frame",
				"type": "control_frame",
				"anchor": "world",
				"properties": {"settings_label": "Control frame"},
				"bindings": {},
				"user_overridable": true,
			},
			{
				"id": "trajectory",
				"type": "operation_trajectory",
				"anchor": "world",
				"properties": {"settings_label": "Operation trajectory"},
				"bindings": {},
				"user_overridable": true,
			},
			{
				"id": "robot_model",
				"type": "robot_model",
				"properties": {"asset_sha256": "a".repeat(64), "asset_size": 100, "asset_port": 63904, "joint_names": robot_joint_names, "smoothing_ms": 0},
				"bindings": {"joint_positions": "g1.joints", "base_pose": "g1.base", "sample": "g1.sample"},
			},
			{
				"id": "controller_menu", "type": "controller_menu",
				"properties": {"title": "Controller", "action": "toggle_unlock"},
				"bindings": {"value": "hand.unlocked", "available": "hand.available", "detail": "controller.detail"},
			},
			{
				"id": "reset", "type": "input_binding", "properties": {"action": "reset"},
				"bindings": {"available": "hand.available", "required": "reset.required", "acknowledged_request": "reset.ack", "success": "reset.ok"},
			},
			{"id": "ground", "type": "ground_grid", "properties": {"placement_target": "robot_model"}},
			{"id": "lighting", "type": "model_lighting", "bindings": {"key_energy": "lighting.key"}},
			{
				"id": "item", "type": "menu_item", "properties": {"title": "Item", "action": "toggle", "order": 5},
				"bindings": {
					"value": "hand.unlocked", "text": "item.text", "title": "item.title", "detail": "item.detail",
					"ack_sequence": "ui.ack.sequence", "ack_result": "ui.ack.result", "ack_text": "ui.ack.text",
				},
			},
			{
				"id": "prompt", "type": "text_input",
				"properties": {"title": "Prompt", "action": "prompt.submit", "placeholder": "Type", "max_length": 8},
				"bindings": {"value": "prompt.text", "available": "hand.available"},
			},
			{
				"id": "task", "type": "menu_select", "user_overridable": false,
				"properties": {"title": "Task", "action": "task.select", "dialog_title": "Choose a task"},
				"bindings": {"options": "task.options", "value": "task.current", "available": "task.ready"},
			},
			{
				"id": "route", "type": "path", "properties": {"points": [0, 0, 0, 1, 0, 0], "width": 0.04},
				"bindings": {"points": "nav.path", "color": "nav.path_color"},
			},
			{
				"id": "goal", "type": "marker", "properties": {"shape": "ring", "text": "Goal"},
				"bindings": {"position": "nav.goal", "text": "nav.goal_text"},
			},
			{"id": "feedback", "type": "controller_haptic", "properties": {"side": "left"}, "bindings": {"pulse": "feedback.pulse"}},
			{"id": "controller_ghost", "type": "controller_model", "properties": {"side": "left"}, "bindings": {"pose": "ghost.pose"}},
			{"id": "hand_ghost", "type": "hand_model", "properties": {"side": "right"}, "bindings": {"joints": "ghost.joints"}},
			{
				"id": "map", "type": "dense_map", "properties": {"display": "minimap"},
				"bindings": {"display": "map.display"},
			},
			{"id": "sound", "type": "audio_cue", "bindings": {"pulse": "sound.pulse", "notes": "sound.notes"}},
			{"id": "outcome", "type": "choice_dialog", "properties": {"action": "outcome.choose"}, "bindings": {"request_id": "outcome.request"}},
			{
				"id": "stop", "type": "menu_action",
				"properties": {"action": "robot.stop", "text": "STOP", "style": "danger", "order": -10},
			},
			{
				"id": "record", "type": "menu_action",
				"properties": {
					"action": "rec.toggle", "text": "Record", "detail": "idle", "unavailable_text": "Busy", "order": 10,
				},
				"bindings": {
					"text": "rec.text", "detail": "rec.detail", "available": "rec.available",
					"highlight": "rec.highlight", "intent": "rec.intent",
					"ack_sequence": "ui.ack.sequence", "ack_result": "ui.ack.result", "ack_text": "ui.ack.text",
				},
			},
			{
				"id": "countdown", "type": "countdown",
				"bindings": {"active": "countdown.active", "remaining_ms": "countdown.remaining_ms", "sample": "countdown.sample"},
			},
			{
				"id": "walk", "type": "hand_joystick", "properties": {"side": "left"},
				"bindings": {
					"active": "walk.active", "origin": "walk.origin", "frame": "walk.frame",
					"axes": "walk.axes", "sample": "walk.sample",
				},
			},
		],
	}
	var wire_blueprint_v: Variant = JSON.parse_string(JSON.stringify(blueprint))
	t.is_true(wire_blueprint_v is Dictionary, "wire Blueprint JSON decodes to an object")
	var wire_blueprint := wire_blueprint_v as Dictionary
	# Match the network boundary: Godot JSON decodes envelope integers as floats.
	SessionScript._normalize_json_wire_integers(wire_blueprint, ["revision"])
	var declared_types: Array[String] = []
	for component_v in wire_blueprint.get("components", []) as Array:
		var component_type := str((component_v as Dictionary).get("type", ""))
		if component_type not in declared_types:
			declared_types.append(component_type)
	declared_types.sort()
	var spec_types: Array[String] = []
	for primitive_name_v in BlueprintPrimitiveSpec.PRIMITIVES:
		spec_types.append(str(primitive_name_v))
	spec_types.sort()
	t.eq(declared_types, spec_types, "runtime fixture covers every generated primitive")
	if not t.is_true(
		runtime.apply_blueprint(wire_blueprint),
		"wire Blueprint accepts integral JSON numbers for integer properties",
		{"warnings": runtime_warnings, "parsed": BlueprintContract.parse_blueprint(wire_blueprint)},
	):
		origin.free()
		return
	t.eq(
		BlueprintContract.resolved_anchor(wire_blueprint["components"][2]),
		"left_palm",
		"palm menu anchor default comes from the generated spec",
	)
	t.eq(runtime.component_count(), 28, "blueprint registers rendered and XR-owned components")
	t.is_true(runtime.has_blueprint(), "runtime records the active blueprint")
	t.eq(builtin_changes.size(), 5, "XR-owned views emit one initial gate update each")
	t.is_true(runtime.component_visible("fpv"), "declared video view is initially visible")
	t.eq(runtime.component_node("fpv"), null, "XR-owned views reuse existing scene nodes")
	var visibility_options := runtime.user_visibility_options()
	t.eq(visibility_options.size(), 18, "all overridable components reach user settings")
	t.eq(visibility_options[0].get("id"), "message", "visibility options preserve blueprint order")
	t.eq(visibility_options[1].get("id"), "hand_control", "non-overridable UI is omitted")
	t.eq(visibility_options[2].get("id"), "touch", "tactile visibility is user-overridable")
	t.eq(visibility_options[3].get("id"), "fpv", "video visibility is user-overridable")

	var wrong_revision := _state(blueprint_id, 1, 1, {"robot.message": "wrong"})
	t.is_false(runtime.apply_state(wrong_revision), "state for another revision is rejected")
	t.is_false(
		runtime.apply_state(_state(blueprint_id, 2, 0, {"robot.message": "zero"})),
		"zero state sequence is rejected",
	)
	var current := _state(
		blueprint_id,
		2,
		1,
		{
			"robot.message": "Ready",
			"ui.message_visible": true,
			"robot.state": "active",
			"robot.name": "Dexterous hand",
			"hand.unlocked": false,
			"hand.available": true,
			"left.touch.normal": [0, 10, 100, 1000, 10000],
			"left.touch.tangential": [0, 20, 200, 2000, 20000],
			"left.touch.direction": [0, 45, 90, 180, 270],
			"left.touch.proximity": [0, 100, 1000, 10000, 100000],
			"left.touch.status": [0, 0, 0, 0, 0],
			"touch.sample_ns": 123456,
			"video.visible": true,
			"video.follow_camera": false,
		},
	)
	var robot_q: Array = []
	robot_q.resize(robot_joint_names.size())
	robot_q.fill(0.0)
	current["values"]["g1.joints"] = robot_q
	current["values"]["g1.base"] = [0.2, 0.8, -2.0, 0.0, 0.0, 0.0, 1.0]
	current["values"]["g1.sample"] = 1
	current["values"]["lighting.key"] = 2.0
	current["values"]["nav.path"] = [0, 0, 0, 1, 0, 0, 1, 0, 1, 2, 0]
	current["values"]["nav.goal"] = [1.0, 0.0, -2.0]
	var wire_state_v: Variant = JSON.parse_string(JSON.stringify(current))
	t.is_true(wire_state_v is Dictionary, "wire BlueprintState JSON decodes to an object")
	SessionScript._normalize_json_wire_integers(
		wire_state_v as Dictionary, ["blueprint_revision", "sequence", "timestamp_ns"]
	)
	t.is_true(
		runtime.apply_state(wire_state_v as Dictionary),
		"wire BlueprintState accepts integral JSON numbers in integer arrays",
	)
	var menu_changes_after_initial_state := menu_change_count
	var robot_node := runtime.component_node("robot_model")
	var grid := runtime.component_node("ground") as MeshInstance3D
	t.is_true(grid.mesh is PlaneMesh, "ground uses a bounded two-triangle plane")
	t.is_true(grid.material_override is ShaderMaterial, "ground uses the client-owned antialiased grid shader")
	var lights := runtime.component_node("lighting")
	var key_light := lights.get_child(0) as DirectionalLight3D
	t.almost_eq(key_light.light_energy, 2.0, 0.001, "key intensity follows Blueprint state")
	t.eq(key_light.light_cull_mask, 1 << 19, "model lights cannot affect ordinary app geometry")
	t.is_false(key_light.shadow_enabled, "model lighting has no mobile shadow-map cost")
	if t.is_true(robot_node != null, "robot_model creates an asynchronous asset view"):
		t.is_false(robot_node.is_asset_ready(), "no APK bundle is substituted for the robot-owned asset")
		var base: Transform3D = robot_node.get("_target_base")
		t.is_true(base.origin.is_equal_approx(Vector3(0.2, 0.8, -2.0)), "latest base state is retained while the asset loads")
	var route := runtime.component_node("route") as MeshInstance3D
	t.eq(
		(route.mesh as ArrayMesh).surface_get_array_len(0),
		12,
		"path draws its bound points and ignores a trailing partial point",
	)
	t.is_true(
		runtime_warnings.any(
			func(message: Variant) -> bool: return str(message).contains("partial point")
		),
		"a trailing partial path point raises a warning",
	)
	var goal_content := runtime.component_node("goal").get_child(0) as Node3D
	t.is_true(
		goal_content.position.is_equal_approx(Vector3(1.0, 0.0, -2.0)),
		"marker position follows its bound offset",
	)
	var goal_part := (goal_content.get_child(0) as Node3D).get_child(0) as MeshInstance3D
	t.is_true(goal_part.mesh is TorusMesh, "ring marker uses a torus")
	t.eq((goal_content.get_child(1) as Label3D).text, "Goal", "marker text falls back to its property")
	t.eq(builtin_changes.size(), 6, "only the changed built-in view emits another gate update")
	var video_change := builtin_changes.back() as Dictionary
	t.eq(video_change.get("type"), "video_panel", "video gate identifies its built-in view")
	t.is_false(
		bool((video_change.get("properties", {}) as Dictionary).get("follow_camera", true)),
		"built-in properties follow blueprint state bindings",
	)
	var label := runtime.component_node("message") as Label3D
	t.eq(label.text, "Ready", "label text follows its state binding")
	var status := runtime.component_node("status")
	var status_label := status.get_child(1) as Label3D
	t.eq(status_label.text, "Dexterous hand", "status label follows its text binding")
	var status_mesh := status.get_child(0) as MeshInstance3D
	var status_material := status_mesh.material_override as StandardMaterial3D
	t.almost_eq(status_material.emission.g, 1.0, 0.001, "active state updates lamp color")
	var tactile := runtime.component_node("touch")
	var tactile_samples := tactile.get("_samples") as Dictionary
	t.is_true(
		bool((tactile_samples.get("left", {}) as Dictionary).get("valid", false)),
		"fingertip tactile component receives its bound five-finger sample",
	)
	(tactile.get("_last_update_usec") as Dictionary)["left"] = 123
	t.is_false(
		runtime.apply_state(_state(blueprint_id, 2, 2, {
			"left.touch.status": [0, 0, 0, 0],
		})),
		"fingertip arrays with the wrong length are rejected from the generated spec",
	)
	var unchanged_tactile := (current.get("values", {}) as Dictionary).duplicate(true)
	unchanged_tactile["robot.message"] = "Still ready"
	t.is_true(
		runtime.apply_state(_state(blueprint_id, 2, 2, unchanged_tactile)),
		"unrelated state changes with the same tactile sample remain valid",
	)
	t.eq(
		int((tactile.get("_last_update_usec") as Dictionary)["left"]),
		123,
		"an unchanged sample token does not refresh stale tactile data",
	)
	t.eq(
		menu_change_count,
		menu_changes_after_initial_state,
		"scene and status-only changes do not invalidate the controller menu",
	)
	var refreshed_tactile := unchanged_tactile.duplicate(true)
	refreshed_tactile["touch.sample_ns"] = 123457
	t.is_true(
		runtime.apply_state(_state(blueprint_id, 2, 3, refreshed_tactile)),
		"a new tactile sample token refreshes the bound sample",
	)
	t.is_true(
		int((tactile.get("_last_update_usec") as Dictionary)["left"]) > 123,
		"a changed sample token advances tactile freshness",
	)
	t.is_false(
		BlueprintContract.parse_state({
			"schema": BlueprintContract.STATE_SCHEMA,
			"blueprint_id": blueprint_id,
			"blueprint_revision": 2,
			"sequence": 2.0,
			"timestamp_ns": 2,
			"values": {},
		}).get("errors", []).is_empty(),
		"wire envelope integers reject integral JSON floats",
	)
	t.is_false(
		runtime.apply_state(_state(blueprint_id, 2, 3, {"robot.message": "stale"})),
		"duplicate state sequence is rejected",
	)
	t.eq(label.text, "Still ready", "rejected state cannot mutate component values")

	runtime.set_user_visibility_override("message", false)
	t.is_false(runtime.component_visible("message"), "user override hides an overridable component")
	t.eq(
		runtime.user_visibility_options()[0].get("override"),
		false,
		"visibility settings report the persisted local choice",
	)
	t.is_true(
		runtime.apply_state(_state(blueprint_id, 2, 4, {"ui.message_visible": true})),
		"newer state remains accepted while overridden",
	)
	t.is_false(runtime.component_visible("message"), "robot state cannot replace user visibility")
	runtime.set_user_visibility_override("message", null)
	t.is_true(runtime.component_visible("message"), "clearing the override restores robot visibility")
	runtime.set_user_visibility_override("status", false)
	t.is_true(runtime.component_visible("status"), "non-overridable components ignore user changes")
	var builtin_override_change_count := builtin_changes.size()
	t.eq(runtime.user_overridable_component_id("video_panel"), "fpv",
		"the video panel id is resolved from the active Blueprint")
	t.eq(runtime.user_visibility_override("fpv"), null, "no override until the user minimizes")
	t.is_false(SystemMenuHostScript.video_panel_minimized(runtime),
		"Show video row stays hidden while the robot owns visibility")
	runtime.set_user_visibility_override("fpv", false)
	t.is_false(runtime.component_visible("fpv"), "user override hides an XR-owned view")
	t.is_true(SystemMenuHostScript.video_panel_minimized(runtime),
		"a minimized video panel offers the Show video row")
	t.eq(
		builtin_changes.size(),
		builtin_override_change_count + 1,
		"an XR-owned visibility override emits exactly one gate update",
	)
	runtime.set_user_visibility_override("fpv", null)
	t.is_true(runtime.component_visible("fpv"), "clearing override restores the robot video gate")
	t.is_false(SystemMenuHostScript.video_panel_minimized(runtime),
		"Show video row hides again once the override is cleared")
	runtime.set_suspended(true)
	t.is_false(runtime.component_visible("message"), "suspending the host hides Blueprint UI")
	t.is_false(runtime.component_visible("fpv"), "suspending the host closes external views")
	runtime.set_suspended(false)
	t.is_true(runtime.component_visible("message"), "resuming the host restores visible components")
	t.is_true(runtime.component_visible("fpv"), "resuming the host restores declared external views")

	var events: Array = []
	runtime.event_emitted.connect(func(event: Dictionary) -> void: events.append(event))
	t.eq(runtime.component_node("hand_control"), null, "remote palm declaration never creates a panel")
	t.eq(runtime.component_node("controller_menu"), null, "remote controller declaration never creates a panel")
	var menu_row: Dictionary = runtime.menu_entries()[0]
	t.is_true(runtime.dispatch_menu(menu_row["token"], false), "system host dispatches the original menu declaration")
	t.eq(events.size(), 1, "palm menu action emits one blueprint event")
	var event := events[0] as Dictionary
	t.eq(event.get("component_id"), "hand_control", "event identifies its component")
	t.eq(event.get("action"), "toggle_unlock", "event uses the robot-authored action")
	t.eq(event.get("value"), true, "toggle event proposes the inverse bound value")
	t.is_false(
		bool(runtime.menu_entries()[0]["value"]),
		"remote-driven palm menu waits for authoritative BlueprintState",
	)
	t.is_true(
		runtime.apply_state(_state(blueprint_id, 2, 5, {
			"hand.unlocked": true,
			"hand.available": true,
		})),
		"authoritative state accepts the requested hand transition",
	)
	runtime._process(0.0)
	t.is_true(
		bool(runtime.menu_entries()[0]["value"]),
		"remote-driven palm menu updates after authoritative BlueprintState",
	)
	t.is_true(
		runtime.apply_state(_state(blueprint_id, 2, 6, {"map.display": "world"})),
		"dense map display accepts a bound string",
	)
	var map_change := builtin_changes.back() as Dictionary
	t.eq(map_change.get("type"), "dense_map", "dense map display changes reach its host view")
	t.eq(
		(map_change.get("properties", {}) as Dictionary).get("display"),
		"world",
		"dense map display follows its state binding",
	)
	var long_path: Array = []
	long_path.resize(int(
		(BlueprintContract.primitive("path")["bindings"] as Dictionary)["points"]["max_length"]
	) + 3)
	long_path.fill(0.0)
	t.is_false(
		runtime.apply_state(_state(blueprint_id, 2, 7, {"nav.path": long_path})),
		"path points beyond the generated max_length are rejected",
	)
	_check_menu_select(t, runtime, events, blueprint_id)
	_check_menu_rows(t, runtime, events, blueprint_id)
	_check_text_input(runtime, blueprint_id, events, _menu_row(runtime, "item")["token"], t)
	var last_event_sequence := int((events.back() as Dictionary).get("sequence", 0))

	var duplicate_builtin := blueprint.duplicate(true)
	duplicate_builtin["blueprint_id"] = "%s.invalid" % blueprint_id
	var duplicate_components: Array = duplicate_builtin.get("components", [])
	duplicate_components.append({
		"id": "second_video",
		"type": "video_panel",
		"anchor": "world",
		"properties": {},
		"bindings": {},
		"user_overridable": true,
	})
	duplicate_builtin["components"] = duplicate_components
	t.is_false(
		runtime.apply_blueprint(duplicate_builtin),
		"a Blueprint cannot ambiguously declare the same XR-owned view twice",
	)
	t.eq(runtime.component_count(), 27, "invalid replacement leaves the active Blueprint intact")

	runtime.clear()
	t.is_false(bool((builtin_changes.back() as Dictionary).get("visible", true)),
		"clear closes every XR-owned view")
	t.eq(runtime.component_count(), 0, "clear removes all blueprint components")
	t.eq(runtime.user_overridable_component_id("video_panel"), "",
		"no video panel id without an active Blueprint")
	t.eq(
		(BlueprintContract.parse_blueprint(SystemMenuBlueprintScript.definition()).get("errors", []) as Array).size(),
		0,
		"the local system menu Blueprint (with Show video) stays valid",
	)
	t.is_false(runtime.has_blueprint(), "clear removes active blueprint identity")
	t.is_true(runtime.apply_blueprint({
		"schema": BlueprintContract.BLUEPRINT_SCHEMA, "blueprint_id": "%s.next" % blueprint_id, "revision": 1,
		"components": [{"id": "again", "type": "menu_action", "properties": {"action": "again"}}],
	}), "a replacement Blueprint with a momentary row applies")
	var again_row := _menu_row(runtime, "again")
	t.is_true(runtime.dispatch_menu_action(again_row.get("token", {}) as Dictionary, ""),
		"an unbound intent dispatches as the empty string")
	t.is_true(
		int((events.back() as Dictionary).get("sequence", 0)) > last_event_sequence,
		"event sequences stay monotonic across clear() and Blueprint replacement",
	)
	t.eq((events.back() as Dictionary).get("value"), "", "an unbound intent is sent as an empty string")
	runtime.clear()
	_check_input_models(t)
	origin.free()


## A headset older than the host's minor spec must drop the unknown rows and
## keep applying state for the rest, through the real Session -> runtime path.
func _check_newer_minor_through_session(newer_minor: Dictionary, t: OperatorTestAssertions) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var origin := XROrigin3D.new()
	tree.root.add_child(origin)
	var camera := XRCamera3D.new()
	origin.add_child(camera)
	var left := XRController3D.new()
	var right := XRController3D.new()
	origin.add_child(left)
	origin.add_child(right)
	var runtime := RuntimeScript.new()
	origin.add_child(runtime)
	runtime.configure(origin, camera, left, right, null)
	var session := SessionScript.new()
	origin.add_child(session)
	session.set("_blueprint_enabled", true)
	session.blueprint_received.connect(func(blueprint: Dictionary) -> void: runtime.apply_blueprint(blueprint))
	var applied: Array = []
	session.blueprint_state_received.connect(func(state: Dictionary) -> void:
		applied.append(runtime.apply_state(state)))
	session.handle_command(BlueprintPrimitiveSpec.BLUEPRINT_COMMAND, JSON.stringify(newer_minor).to_utf8_buffer())
	t.eq(runtime.component_count(), 2, "Session hands the runtime a newer minor Blueprint it can apply")
	var state := _state("newer-minor", 1, 1, {"shared": "ready", "glow": 1, "holo_on": true})
	session.handle_command(BlueprintPrimitiveSpec.STATE_COMMAND, JSON.stringify(state).to_utf8_buffer())
	t.eq(applied, [true], "state for keys only unsupported rows bind does not reject the whole BlueprintState")
	origin.free()
	await tree.process_frame


func _check_text_input(
	runtime: Node, blueprint_id: String, events: Array, toggle_token: Dictionary,
	t: OperatorTestAssertions,
) -> void:
	var prompt_row: Dictionary = {}
	for row: Dictionary in runtime.menu_entries():
		if (row["token"] as Dictionary)["component_id"] == "prompt":
			prompt_row = row
	t.eq(prompt_row.get("kind"), "text", "text_input composes a free-text menu row")
	t.eq(prompt_row.get("value"), "", "an unbound text row starts empty")
	t.eq(prompt_row.get("text"), "Type", "an empty text row shows its placeholder")
	t.eq(int(prompt_row.get("max_length", 0)), 8, "the row carries the declared max_length")
	t.eq(prompt_row.get("submit_text"), "Send", "submit_text default comes from the generated spec")
	var token: Dictionary = prompt_row.get("token", {})
	var before := events.size()
	t.is_false(runtime.dispatch_menu(token, false), "a toggle click cannot fire a text row")
	t.is_false(runtime.submit_menu_text(token, "   "), "whitespace-only text never leaves the headset")
	t.is_false(runtime.submit_menu_text(token, "123456789"), "text beyond max_length is dropped")
	t.is_false(runtime.submit_menu_text(toggle_token, "wave"), "text cannot fire a toggle row")
	t.eq(events.size(), before, "rejected submissions emit nothing")
	t.is_true(runtime.submit_menu_text(token, "wave hi"), "a valid submission is dispatched")
	t.eq(events.size(), before + 1, "a submission emits one event")
	var event := events.back() as Dictionary
	t.eq(event.get("component_id"), "prompt", "text event identifies its component")
	t.eq(event.get("action"), "prompt.submit", "text event uses the declared action")
	t.eq(event.get("value"), "wave hi", "text event carries the submitted string")
	t.is_true(
		runtime.apply_state(_state(blueprint_id, 2, 17, {"prompt.text": "wave hi"})),
		"the host echoes the accepted text",
	)
	for row: Dictionary in runtime.menu_entries():
		if (row["token"] as Dictionary)["component_id"] == "prompt":
			t.eq(row.get("text"), "wave hi", "the row shows the host-echoed text")
	t.is_false(
		runtime.apply_state(_state(blueprint_id, 2, 18, {"prompt.text": true})),
		"a text row value binding only accepts strings",
	)
	runtime.set_suspended(true)
	t.is_false(runtime.submit_menu_text(token, "wave"), "suspension invalidates a pending text submission")
	runtime.set_suspended(false)


func _menu_row(runtime: Node, component_id: String) -> Dictionary:
	for row_v: Variant in runtime.call("menu_entries") as Array:
		var row := row_v as Dictionary
		if str((row["token"] as Dictionary)["component_id"]) == component_id:
			return row
	return {}


func _check_menu_select(t: OperatorTestAssertions, runtime: Node, events: Array, blueprint_id: String) -> void:
	var row := _menu_row(runtime, "task")
	t.is_true(bool(row.get("select", false)), "menu_select contributes a choose-one row")
	t.eq(row.get("text"), "Not set", "an unset menu_select value shows empty_text")
	t.eq((row.get("options", ["x"]) as Array).size(), 0, "options wait for BlueprintState")
	t.eq(row.get("dialog_title"), "Choose a task", "the dialog title comes from dialog_title")
	t.eq(row.get("confirm_text"), "Confirm", "confirm text defaults from the generated spec")
	t.eq(row.get("cancel_text"), "Cancel", "cancel text defaults from the generated spec")
	t.is_false(
		runtime.apply_state(_state(blueprint_id, 2, 8, {"task.options": "Pick cup"})),
		"menu_select options must be a string array",
	)
	t.is_true(
		runtime.apply_state(_state(blueprint_id, 2, 9, {
			"task.options": ["Pick cup", "Open drawer"], "task.current": "Pick cup", "task.ready": true,
		})),
		"menu_select accepts string options and a string value",
	)
	row = _menu_row(runtime, "task")
	t.eq(row.get("text"), "Pick cup", "the row shows the bound value")
	t.eq(str(row.get("options")), str(["Pick cup", "Open drawer"]), "the row carries the bound options in order")
	var token: Dictionary = row["token"]
	var before := events.size()
	t.is_false(runtime.dispatch_menu(token, false), "a choose-one row never takes the toggle path")
	t.is_false(runtime.dispatch_menu_select(token, "Wipe table"), "an option not offered is not sent")
	t.is_true(runtime.dispatch_menu_select(token, "Open drawer"), "confirm dispatches the chosen option")
	t.is_true(runtime.dispatch_menu_select(token, "Pick cup"), "confirming the current value is still sent")
	t.eq(events.size(), before + 2, "each confirm emits exactly one event")
	if events.size() == before + 2:
		var event := events[before] as Dictionary
		t.eq(event.get("component_id"), "task", "menu_select event identifies its component")
		t.eq(event.get("action"), "task.select", "menu_select event uses the robot-authored action")
		t.eq(event.get("value"), "Open drawer", "menu_select event value is the chosen string")
	t.is_true(
		runtime.apply_state(_state(blueprint_id, 2, 10, {
			"task.options": ["Pick cup"], "task.current": "", "task.ready": false,
		})),
		"menu_select availability follows BlueprintState",
	)
	row = _menu_row(runtime, "task")
	t.is_false(bool(row.get("available", true)), "available=false disables the row")
	t.is_false(runtime.dispatch_menu_select(token, "Pick cup"), "an unavailable row cannot be confirmed")
	t.eq(events.size(), before + 2, "a rejected confirm emits nothing")


func _check_menu_rows(t: OperatorTestAssertions, runtime: Node, events: Array, blueprint_id: String) -> void:
	var stop := _menu_row(runtime, "stop")
	t.eq(stop.get("kind"), "action", "menu_action contributes a momentary row")
	t.eq(stop.get("style"), "danger", "menu_action carries its static style")
	t.eq(stop.get("order"), -10, "menu rows carry their order property")
	t.eq(stop.get("text"), "STOP", "unbound menu_action text falls back to its property")
	t.eq(stop.get("intent"), "", "an unbound intent is the empty string")
	t.eq(stop.get("unavailable_text"), "STOP", "an empty unavailable_text keeps the main text")
	t.is_true(bool(stop.get("available", false)), "menu_action is available by default")
	t.is_false(bool(stop.get("ack_bound", true)), "a row without ack_sequence has no pending acknowledgement")
	var record := _menu_row(runtime, "record")
	t.eq(record.get("text"), "Record", "static text shows until BlueprintState binds one")
	t.eq(record.get("subtitle"), "idle", "static detail is the row subtitle")
	t.eq(record.get("style"), "normal", "menu_action style defaults to normal")
	t.eq(_menu_row(runtime, "task").get("style"), "normal", "non-momentary rows have the normal style")
	t.is_true(runtime.apply_state(_state(blueprint_id, 2, 11, {
		"rec.text": "Stop 00:12", "rec.detail": "recording", "rec.available": true,
		"rec.highlight": true, "rec.intent": "stop",
		"item.text": "Bound", "item.title": "Bound title", "item.detail": "row detail",
		"controller.detail": "bottom detail",
		"ui.ack.sequence": 0, "ui.ack.result": "", "ui.ack.text": "",
	})), "menu text, detail, highlight, intent and ack bindings are accepted")
	record = _menu_row(runtime, "record")
	t.eq(record.get("text"), "Stop 00:12", "a bound text replaces the static menu_action text")
	t.eq(record.get("subtitle"), "recording", "a bound detail replaces the static subtitle")
	t.is_true(bool(record.get("highlight", false)), "highlight follows its binding")
	t.eq(record.get("intent"), "stop", "the row carries the bound intent it shows")
	t.eq(record.get("unavailable_text"), "Busy", "a non-empty unavailable_text replaces the text")
	var item := _menu_row(runtime, "item")
	t.eq(item.get("text"), "Bound", "a bound text overrides locked/unlocked text")
	t.eq(item.get("title"), "Bound title", "a bound title overrides the static title")
	t.eq(item.get("subtitle"), "row detail", "a bound detail is the toggle row subtitle")
	t.eq(item.get("order"), 5, "toggle rows carry their order property")
	var controller := _menu_row(runtime, "controller_menu")
	t.eq(controller.get("detail"), "bottom detail", "controller_menu detail keeps its menu-bottom meaning")
	t.eq(controller.get("subtitle"), "", "controller_menu detail is never a row subtitle")
	t.eq(controller.get("text"), "Unlock", "an unbound toggle text keeps locked_text")

	var before := events.size()
	var token: Dictionary = record["token"]
	t.is_false(runtime.dispatch_menu(token, false), "a momentary row never takes the toggle path")
	t.is_false(runtime.dispatch_menu_select(token, "stop"), "a momentary row never takes the select path")
	t.is_false(runtime.dispatch_menu_action(token, "start"), "a press that showed a stale intent emits nothing")
	t.eq(events.size(), before, "rejected presses emit nothing")
	t.is_true(runtime.dispatch_menu_action(token, "stop"), "a press that showed the current intent is sent")
	t.eq(events.size(), before + 1, "a momentary press emits exactly one event")
	var event := events.back() as Dictionary
	t.eq(event.get("component_id"), "record", "menu_action event identifies its component")
	t.eq(event.get("action"), "rec.toggle", "menu_action event uses the robot-authored action")
	t.eq(event.get("value"), "stop", "menu_action event value is the shown intent")
	var emitted := int(event.get("sequence", 0))
	record = _menu_row(runtime, "record")
	t.eq(int(record.get("ack_emitted", 0)), emitted, "the row remembers the sequence it emitted")
	t.is_true(bool(record.get("ack_bound", false)), "the row binds ack_sequence")
	t.is_false(bool(record.get("ack_match", true)), "no acknowledgement before the robot answers")
	item = _menu_row(runtime, "item")
	t.is_true(runtime.dispatch_menu(item["token"] as Dictionary, false), "the toggle row still dispatches")
	var item_sequence := int((events.back() as Dictionary).get("sequence", 0))
	t.is_true(item_sequence > emitted, "every menu event takes a fresh sequence")
	t.is_true(runtime.apply_state(_state(blueprint_id, 2, 12, {
		"rec.available": true, "rec.intent": "stop",
		"ui.ack.sequence": emitted, "ui.ack.result": "accepted", "ui.ack.text": "Stopped",
	})), "an acknowledgement for the momentary press is accepted")
	record = _menu_row(runtime, "record")
	t.is_true(bool(record.get("ack_match", false)), "the ack naming the row's emitted sequence matches")
	t.eq(record.get("ack_result"), "accepted", "the matched ack carries its result")
	t.eq(record.get("ack_text"), "Stopped", "the matched ack carries its text")
	item = _menu_row(runtime, "item")
	t.is_false(bool(item.get("ack_match", true)), "a row sharing the ack keys ignores another row's sequence")
	t.eq(item.get("ack_result"), "", "an unmatched row reports no ack result")
	t.is_false(runtime.apply_state(_state(blueprint_id, 2, 13, {
		"rec.available": true, "rec.intent": "stop",
		"ui.ack.sequence": item_sequence, "ui.ack.result": "bogus_free_text_is_invalid",
	})), "ack_result outside the generated enum is rejected")
	t.is_true(runtime.apply_state(_state(blueprint_id, 2, 14, {
		"rec.available": true, "rec.intent": "stop",
		"ui.ack.sequence": item_sequence, "ui.ack.result": "rejected", "ui.ack.text": "",
	})), "the shared ack keys can answer another row")
	t.is_true(bool(_menu_row(runtime, "item").get("ack_match", false)), "the toggle row matches its own sequence")
	t.is_false(bool(_menu_row(runtime, "record").get("ack_match", true)), "the momentary row no longer matches")
	t.is_false(RuntimeScript.menu_ack_matches(7, 7, 7), "an ack equal to the baseline at emission never matches")
	t.is_true(RuntimeScript.menu_ack_matches(7.0, 7, 3), "a JSON float ack matches an int sequence")
	t.is_true(RuntimeScript.menu_ack_matches(7, 7, null), "an unbound baseline does not block a match")
	t.is_false(RuntimeScript.menu_ack_matches(6, 7, null), "an ack for another sequence never matches")
	t.is_false(RuntimeScript.menu_ack_matches(0, 0, null), "nothing matches before a press")
	t.is_false(RuntimeScript.menu_ack_matches("7", 7, null), "a non-integer ack never matches")

	t.is_true(runtime.apply_state(_state(blueprint_id, 2, 15, {"rec.available": false, "rec.intent": "stop"})),
		"menu_action availability follows BlueprintState")
	t.is_false(runtime.dispatch_menu_action(token, "stop"), "an unavailable momentary row emits nothing")
	runtime.set_suspended(true)
	t.is_false(runtime.dispatch_menu_action(token, "stop"), "a suspended runtime emits nothing")
	runtime.set_suspended(false)
	t.is_true(runtime.apply_state(_state(blueprint_id, 2, 16, {"rec.available": true, "rec.intent": "stop"})),
		"the momentary row becomes available again")
	t.is_false(runtime.dispatch_menu_action(token, "stop"), "a token from an earlier menu generation emits nothing")
	t.eq(int(_menu_row(runtime, "record").get("ack_emitted", -1)), 0,
		"suspension drops pending acknowledgements")
	t.is_true(runtime.dispatch_menu_action(_menu_row(runtime, "record")["token"] as Dictionary, "stop"),
		"the live token dispatches again")


func _state(
	blueprint_id: String,
	blueprint_revision: int,
	sequence: int,
	values: Dictionary,
) -> Dictionary:
	return {
		"schema": BlueprintContract.STATE_SCHEMA,
		"blueprint_id": blueprint_id,
		"blueprint_revision": blueprint_revision,
		"sequence": sequence,
		"timestamp_ns": sequence * 1000,
		"values": values,
	}


func _sorted_strings(values: Array) -> Array:
	var result := values.duplicate()
	result.sort()
	return result

## Deterministic render-contract checks, run by the headset harness only.
## These do NOT establish measured runtime aim/grip or worn visual registration.
func _check_input_models(t: OperatorTestAssertions) -> void:
	var context_script := preload("res://scripts/blueprint/input_model_context.gd")
	var view_script := preload("res://scripts/blueprint/input_model_view.gd")
	var context: RefCounted = context_script.new()
	context.call("configure", null, null)
	(context.get("profiles") as Dictionary)["left"] = "/interaction_profiles/bytedance/pico4s_controller"
	var parent := Node3D.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(parent)
	for side in ["left", "right"]:
		for model in ["pico_4", "pico_4_ultra", "quest_2", "quest_3", "quest_3s", "quest_pro", "generic"]:
			var ghost: Node3D = view_script.new()
			parent.add_child(ghost)
			t.is_true(ghost.call("configure", "controller_model", {"side": side, "model": model}, context), "bundled model configured")
			t.is_true(ghost.call("update_sample", [0.2, 1.0, -1.0, 0, 0, 0, 1]), "offline left/right model loads")
			t.eq(ghost.get("selected_model"), model, "explicit model is never silently substituted")
			t.is_true(bool(ghost.get("_asset_ready")), "offline GLB imported successfully")
			ghost.free()
	var first: Node3D = view_script.new()
	var second: Node3D = view_script.new()
	parent.add_child(first)
	parent.add_child(second)
	for ghost in [first, second]:
		t.is_true(ghost.call("configure", "controller_model", {"side": "left"}, context), "same-side instance configured")
	var profile := "/interaction_profiles/bytedance/pico4_controller"
	t.is_true(first.call("update_sample", [0, 1, -1, 0, 0, 0, 1], profile), "bound profile captured")
	t.eq(first.get("selected_model"), "pico_4", "bound profile overrides current Ultra runtime profile")
	t.is_true(second.call("update_sample", [2, 1, -1, 0, 0, 0, 1], "/unknown"), "unknown profile accepted")
	t.eq(second.get("selected_model"), "generic", "unknown profiles use an offline generic model")
	var first_shown: Array = first.get("_shown")
	t.is_true((first_shown[0] as Transform3D).origin.is_equal_approx(Vector3(0, 1, -1)), "first sample snaps without origin fly-in")
	var second_target: Array = (second.get("_target") as Array).duplicate()
	t.is_true(first.call("update_sample", [1, 1, -1, 0, 0, 0, -1], profile), "new pose and antipodal quaternion accepted")
	first.call("tick", 0.016)
	first_shown = first.get("_shown")
	t.is_true((first_shown[0] as Transform3D).origin.x > 0 and (first_shown[0] as Transform3D).origin.x < 1, "render-frame interpolation advances partially")
	t.eq(second.get("_target"), second_target, "same-side instances do not share targets")
	t.is_false(first.call("update_sample", [9, 9, 9, 0, 0, 0, 0], profile), "zero quaternion is rejected")
	first.call("tick", 60.0)
	t.is_true(first.get_child(0).visible, "static ghost does not use robot_model expiry")
	(context.get("profiles") as Dictionary)["left"] = "/interaction_profiles/oculus/touch_controller"
	first.call("update_sample", [1, 1, -1, 0, 0, 0, -1], profile)
	t.eq(first.get("selected_model"), "pico_4", "live profile change cannot swap a historical mesh")
	first.visible = false
	first.call("tick", 0.016)
	t.is_false(first.visible, "interpolation cannot undo visible=false")
	for side in ["left", "right"]:
		var hand: Node3D = view_script.new()
		parent.add_child(hand)
		t.is_true(hand.call("configure", "hand_model", {"side": side, "smoothing_ms": 0}, context), "historical hand configured")
		var joints: Array = []
		for joint in range(26):
			joints.append_array([0.01 * joint, 1, -1, 0, 0, 0, 1])
		t.is_true(hand.call("update_sample", joints), "182 spatial values load a skinned hand")
		var skeleton := hand.get("_skeleton") as Skeleton3D
		if t.is_true(skeleton != null, "hand is a skin, not ball-and-stick geometry"):
			t.eq((hand.get("_bone_joints") as Dictionary).size(), 25, "all 25 non-palm joints map to skin bones")
			skeleton.force_update_all_bone_transforms()
			var bone := skeleton.find_bone("wrist")
			var world_pose := skeleton.global_transform * skeleton.get_bone_global_pose(bone)
			var space: Transform3D = context.call("hand_space_to_world")
			t.is_true(world_pose.origin.is_equal_approx((space * Vector3(0.01, 1, -1))), "spatial wrist position maps once to world")
		var bad := joints.duplicate()
		bad[6] = 0
		t.is_false(hand.call("update_sample", bad), "an invalid palm cannot poison an existing hand")
		t.eq(hand.get("_raw_target"), joints, "bad hand snapshot retains the valid historical target")
		hand.call("invalidate_space")
		t.is_false(hand.call("update_sample", joints), "invalidated coordinates require a new Blueprint generation")
	parent.free()


# Software reducer probes only. Physical tracking, OpenXR replacement and tactile
# feedback still require the real headset + wearer; never infer those from this.
class HapticProbe:
	extends "res://scripts/blueprint/controller_haptic.gd"
	var feedback_ready := true
	var pulses: Array = []
	func _controller_ready() -> bool:
		return feedback_ready
	func _play_pulse(amplitude: float, duration_seconds: float) -> void:
		pulses.append([amplitude, duration_seconds])


func _check_haptics(t: OperatorTestAssertions) -> void:
	var left := HapticProbe.new()
	var right := HapticProbe.new()
	left.update_sample(0, 0.5, 50, true, true)
	right.update_sample(0, 0.5, 50, true, true)
	t.eq(left.pulses.size(), 0, "first haptic sample is silent")
	left.update_sample(0, 0.8, 100, true, true)
	t.eq(left.pulses.size(), 0, "parameters alone do not pulse")
	left.update_sample(9, 0.6, 60, true, true)
	t.eq(left.pulses, [[0.6, 0.06]], "jump emits once with latest parameters in seconds")
	t.eq(right.pulses.size(), 0, "left does not affect right")
	left.update_sample(-1, 0, 10, true, true)
	t.eq(left.pulses.size(), 2, "decrease is a new token, zero amplitude is valid")
	left.update_sample(5, 1, 1000, false, true)
	left.update_sample(5, 1, 1000, true, true)
	t.eq(left.pulses.size(), 2, "disabled token is consumed without replay")
	left.feedback_ready = false # no controller / untracked / gesture readiness gate
	left.update_sample(6, 0.5, 50, true, true)
	left.feedback_ready = true
	left.update_sample(6, 0.5, 50, true, true)
	t.eq(left.pulses.size(), 2, "readiness recovery does not replay")
	left.update_sample(7, 0.5, 50, true, false)
	left.update_sample(7, 0.5, 50, true, true)
	t.eq(left.pulses.size(), 2, "suspension consumes without replay")
	for invalid: Variant in [null, true, "8", 1.5, NAN, INF, -INF, 9007199254740992, -9007199254740992]:
		left.update_sample(invalid, .5, 50, true, true)
	for bad: Variant in [null, true, "0.5", NAN, INF, -.01, 1.01]:
		left.update_sample(8, bad, 50, true, true)
	for bad: Variant in [null, true, "50", NAN, INF, 9.99, 1000.01]:
		left.update_sample(8, .5, bad, true, true)
	left.update_sample(8, .5, 50, 1, true)
	t.eq(left.get("_token"), 7, "invalid dynamic values do not advance baseline")
	left.update_sample(null, .5, 50, true, true)
	left.update_sample(7, .5, 50, true, true)
	t.eq(left.pulses.size(), 2, "missing pulse preserves baseline")
	for token in range(8, 23): # 15 updates, no deferred work is installed
		left.update_sample(token, 1, 1000, true, true)
	t.eq(left.pulses.size(), 17, "each of 15 changes submits once without catch-up")
	left.update_sample(9007199254740991, 1, 1000, true, true)
	left.update_sample(-9007199254740991, 1, 1000, true, true)
	t.eq(left.pulses.size(), 19, "safe integer endpoints accepted")
	t.eq(left.get_child_count(), 0, "haptic has no geometry, collision or timers")
	left.free()
	right.free()
	var fresh := HapticProbe.new()
	fresh.update_sample(22, .5, 50, true, true)
	t.eq(fresh.pulses.size(), 0, "recreated instance establishes a silent baseline")
	fresh.free()
	var runtime := RuntimeScript.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(runtime)
	var blueprint := {"schema": "operator.blueprint.v1", "blueprint_id": "haptic", "revision": 1,
		"components": [
			{"id": "left", "type": "controller_haptic", "properties": {"side": "left"}, "bindings": {"pulse": "left.pulse"}},
			{"id": "other.left", "type": "controller_haptic", "properties": {"side": "left"}, "bindings": {"pulse": "left.pulse"}},
			{"id": "right", "type": "controller_haptic", "properties": {"side": "right"}, "bindings": {"pulse": "right.pulse"}},
		]}
	blueprint["components"][0]["properties"]["amplitude"] = .3
	blueprint["components"][1]["properties"]["amplitude"] = .8
	t.is_true(runtime.apply_blueprint(blueprint), "multiple haptic instances accepted")
	var ordered_pulses: Array = []
	var entries: Dictionary = runtime.get("_components")
	for id: String in ["left", "other.left", "right"]:
		var entry: Dictionary = entries[id]
		(entry["node"] as Node).free()
		var probe := HapticProbe.new()
		probe.pulses = ordered_pulses
		runtime.add_child(probe)
		entry["node"] = probe
	runtime.apply_state(_state("haptic", 1, 1, {"left.pulse": 0, "right.pulse": 0}))
	runtime.apply_state(_state("haptic", 1, 2, {"left.pulse": 1, "right.pulse": 0}))
	t.eq(ordered_pulses, [[.3, .05], [.8, .05]], "same-side changes submit in declaration order, last replaces first")
	t.eq(runtime.component_node("left").get("_token"), 1, "left consumes changed token")
	t.eq(runtime.component_node("other.left").get("_token"), 1, "same-side baselines are independent")
	t.eq(runtime.component_node("right").get("_token"), 0, "right baseline independent")
	runtime.apply_blueprint(blueprint) # same ID + revision resend deliberately rebuilds
	t.is_false(runtime.component_node("left").get("_has_token"), "resend rebuilds baseline")
	runtime.apply_state(_state("haptic", 1, 1, {"left.pulse": 1}))
	t.eq(runtime.component_node("left").get("_token"), 1, "replayed snapshot only establishes baseline")
	runtime.clear() # disconnect / host or connection generation switch clears ownership
	t.eq(runtime.component_count(), 0, "disconnect clear removes haptic instances")
	runtime.apply_blueprint(blueprint)
	t.is_false(runtime.component_node("left").get("_has_token"), "reconnection starts without old tokens")
	runtime.clear()
	# Exercise the actual Session -> Runtime double-parse boundary for a future
	# unknown component. Known components may share keys with ignored entries.
	var session := SessionScript.new()
	session.set("_blueprint_enabled", true)
	session.blueprint_received.connect(func(source: Dictionary) -> void: runtime.apply_blueprint(source))
	var future := {"schema": "operator.blueprint.v1", "blueprint_id": "future", "revision": 1,
		"components": [
			{"id": "label", "type": "label", "bindings": {"visible": "shared"}},
			{"id": "future", "type": "future_haptic", "bindings": {"enabled": "shared", "pulse": "ignored.pulse"}},
		]}
	session.handle_command("Blueprint", JSON.stringify(future).to_utf8_buffer())
	t.eq(runtime.component_count(), 1, "Session preserves known components alongside unknown type")
	t.is_true(runtime.apply_state(_state("future", 1, 1, {"shared": true, "ignored.pulse": 10})), "ignored-only keys survive the Session Runtime boundary without rejecting shared state")
	runtime.clear()
	session.free()
	runtime.free()

# Deterministic reducer/PCM checks for the TARGET-DEVICE harness only.
# These probes do not establish audible clarity, speaker latency or hardware
# cancellation. Never run this XR project in desktop headless mode.
class AudioProbe:
	extends "res://scripts/blueprint/audio_cue.gd"
	var clock_ms := 100
	var streams: Array[AudioStreamWAV] = []
	func _now_ms() -> int:
		return clock_ms
	func _play(stream: AudioStreamWAV, _volume: float) -> void:
		streams.append(stream)


func _check_audio_cues(t: OperatorTestAssertions) -> void:
	t.is_true((SessionScript.hello_payload()["capabilities"] as Array).has("blueprint_audio_cue_v1"), "real Hello advertises independent audio capability")
	var cue := AudioProbe.new()
	cue.submit("a", 0, [], true, 1.0, true, 100)
	cue.submit("b", 0, [], true, 1.0, true, 100)
	t.eq(cue.streams.size(), 0, "first tokens establish silent baselines")
	cue.submit("a", 0, ["fa"], true, .5, true, 100)
	t.eq(cue.streams.size(), 0, "same token and parameter-only changes stay silent")
	cue.submit("a", 9, ["do", "re", "mi", "fa"], true, .7, true, 100)
	t.eq(cue.streams.size(), 1, "skipped tokens play only current complete batch")
	t.eq(cue.get("_owner"), "a", "one shared channel owns current batch")
	var pcm := cue.streams[0].data
	t.eq(pcm.size(), 18240, "four 80ms notes and three 20ms gaps equal 380ms at 24kHz")
	for offset_ms in [80, 180, 280]:
		var silent := true
		for frame in range(offset_ms * 24, (offset_ms + 20) * 24):
			silent = silent and pcm.decode_s16(frame * 2) == 0
		t.is_true(silent, "PCM contains explicit ordered 20ms gap")
	# Approximate frequencies by counting positive zero crossings in each note.
	for index in range(4):
		var crossings := 0
		var start_frame := index * 2400
		for frame in range(start_frame + 1, start_frame + 1920):
			if pcm.decode_s16((frame - 1) * 2) <= 0 and pcm.decode_s16(frame * 2) > 0:
				crossings += 1
		t.is_true(absf(float(crossings) / .08 - float([523.25, 587.33, 659.25, 698.46][index])) < 15.0, "PCM note order has intended frequency")
	cue.submit("b", 1, ["low"], true, 1.0, true, 100)
	t.eq(cue.get("_owner"), "b", "last eligible changed instance replaces global channel")
	t.eq(cue.streams.size(), 2, "replacement has no backlog")
	cue.submit("a", 10, ["do"], false, 1.0, true, 100)
	t.eq(cue.get("_owner"), "b", "unrelated disabled instance cannot cancel winner")
	cue.submit("b", 1, ["low"], false, 1.0, true, 100)
	t.eq(cue.get("_owner"), "", "same-token disable stops owner")
	cue.submit("b", 2, ["low"], true, 1.0, true, 100)
	cue.submit("b", 3, ["fa"], false, 1.0, true, 100)
	t.eq(cue.get("_owner"), "", "disable and token change in same snapshot stops current sound")
	cue.submit("b", 3, ["fa"], true, 1.0, true, 100)
	t.eq(cue.streams.size(), 3, "disabled token consumed without recovery replay")
	cue.set_muted(true)
	cue.submit("b", 4, ["do"], true, 1.0, true, 100)
	cue.set_muted(false)
	cue.submit("b", 4, ["do"], true, 1.0, true, 100)
	t.eq(cue.streams.size(), 3, "local mute consumes tokens and host cannot unmute")
	cue.submit("b", 5, ["do"], true, 1.0, false, 100)
	cue.submit("b", 5, ["do"], true, 1.0, true, 100)
	t.eq(cue.streams.size(), 3, "background/inactive token consumed")
	cue.submit("b", -1, ["re"], true, 1.0, true, 100)
	t.eq(cue.streams.size(), 4, "token decrease plays once")
	cue.submit("b", 6, ["bad"], true, 1.0, true, 100)
	t.eq((cue.get("_tokens") as Dictionary)["b"], -1, "invalid note does not consume token")
	cue.submit("b", 6, [], true, 1.0, true, 100)
	t.eq(cue.get("_owner"), "", "changed empty array cancels immediately")
	cue.clock_ms = 141
	cue.submit("b", 7, ["fa"], true, 1.0, true, 100)
	t.eq(cue.streams.size(), 4, "overdue batch drops rather than catching up")
	cue.submit("b", 7, ["fa"], true, 1.0, true, 141)
	t.eq(cue.streams.size(), 4, "expired token consumed without replay")
	cue.reset()
	cue.submit("b", 7, ["fa"], true, 1.0, true, 141)
	t.eq(cue.streams.size(), 4, "reset recreates silent baseline")
	# The planned batch onset is observed_ms, not host timestamp or note index.
	cue.reset()
	cue.clock_ms = 100
	cue.submit("a", 0, [], true, 1.0, true, 100)
	cue.clock_ms = 140
	cue.submit("a", 1, ["do"], true, 1.0, true, 100)
	t.eq(cue.streams.size(), 5, "exactly 40ms start lateness is eligible")
	t.eq(cue.get("_started_ms"), 140, "PCM note onsets are relative to actual stream start")
	cue.clock_ms = 141
	cue.submit("a", 2, ["fa"], true, 1.0, true, 100)
	t.eq(cue.streams.size(), 5, "41ms start lateness drops the changed batch")
	t.eq(cue.get("_owner"), "", "expired replacement also stops preceding sound")
	# No per-note scheduler exists: replacement overwrites the old deadline.
	cue.clock_ms = 200
	cue.submit("a", 3, ["do", "re", "mi", "fa"], true, 1.0, true, 200)
	cue.submit("b", 0, [], true, 1.0, true, 200)
	cue.clock_ms = 220
	cue.submit("b", 1, ["low"], true, 1.0, true, 220)
	t.eq(cue.get("_started_ms"), 220, "replacement installs its own onset and expiry")
	t.eq(cue.get("_duration_ms"), 80, "old four-note duration is no longer scheduled")
	cue.submit("a", 3, ["do", "re", "mi", "fa"], true, 1.0, true, 220)
	t.eq(cue.get("_owner"), "b", "old unchanged token cannot revive replaced sequence")
	var played_count := cue.streams.size()
	cue.clock_ms = 240
	cue.submit("b", 2, [], true, 1.0, true, 240)
	t.is_false(cue.is_processing(), "cancel disables the channel's processing")
	cue.clock_ms = 700 # Beyond both canceled and replaced deadlines.
	cue.submit("a", 3, ["do", "re", "mi", "fa"], true, 1.0, true, 700)
	cue.submit("b", 2, ["low"], true, 1.0, true, 700)
	t.eq(cue.streams.size(), played_count, "old batches never replay after their deadlines")
	t.eq(cue.get("_owner"), "", "canceled channel stays empty without new token")
	t.eq(cue.get_child_count(), 0, "reducer has no per-note timer or queued callback")
	cue.free()

	var runtime := RuntimeScript.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(runtime)
	var channel := AudioProbe.new()
	runtime.add_child(channel)
	runtime.set("_audio_channel", channel)
	var definition := {"schema":"operator.blueprint.v1", "blueprint_id":"audio", "revision":1,
		"components":[
			{"id":"a", "type":"audio_cue", "bindings":{"pulse":"a.p","notes":"a.n","enabled":"a.e"}},
			{"id":"b", "type":"audio_cue", "bindings":{"pulse":"b.p","notes":"b.n"}},
		]}
	t.is_true(runtime.apply_blueprint(definition), "multiple audio declarations share one runtime channel")
	channel.clock_ms = Time.get_ticks_msec()
	t.is_true(runtime.apply_state(_state("audio",1,1,{"a.p":0,"a.n":[],"b.p":0,"b.n":[]})), "baseline accepted")
	runtime.apply_state(_state("audio",1,2,{"a.p":1,"a.n":["do"],"b.p":1,"b.n":["fa"]}))
	t.eq(channel.get("_owner"), "b", "Blueprint declaration order defines last eligible changed winner")
	var count := channel.streams.size()
	t.is_false(runtime.apply_state(_state("audio",1,3,{"a.p":2,"a.n":["low"],"b.p":2})), "incomplete batch rejects entire snapshot")
	t.eq(channel.streams.size(), count, "invalid snapshot cannot partially trigger another component")
	t.eq((channel.get("_tokens") as Dictionary)["a"], 1, "invalid snapshot preserves every baseline")
	runtime.set_suspended(true)
	t.eq(channel.get("_owner"), "", "suspend immediately clears channel")
	runtime.apply_state(_state("audio",1,4,{"a.p":2,"a.n":["low"]}))
	runtime.set_suspended(false)
	t.eq(channel.streams.size(), count, "suspend recovery cannot replay consumed state")
	runtime.set_audio_cues_muted(true)
	runtime.apply_state(_state("audio",1,5,{"a.p":3,"a.n":["do"]}))
	runtime.set_audio_cues_muted(false)
	t.eq(channel.streams.size(), count, "runtime local mute never replays")
	runtime.apply_blueprint(definition)
	t.eq((channel.get("_tokens") as Dictionary).size(), 0, "identical Blueprint resend resets all baselines")
	runtime.apply_state(_state("audio",1,1,{"a.p":3,"a.n":["do"]}))
	t.eq(channel.streams.size(), count, "resend state establishes silent baseline")
	runtime.clear()
	t.eq(channel.get("_owner"), "", "disconnect/host/session generation clear stops channel")
	t.eq((channel.get("_tokens") as Dictionary).size(), 0, "disconnect clears all prior tokens")
	runtime.apply_blueprint(definition)
	runtime.apply_state(_state("audio",1,1,{"a.p":9,"a.n":["fa"]}))
	t.eq(channel.streams.size(), count, "reconnect receives baseline without replay")
	runtime.free()
