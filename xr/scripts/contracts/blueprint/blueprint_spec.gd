class_name BlueprintPrimitiveSpec
extends RefCounted

## Generated from specs/blueprint/v1.json. Do not edit.
const SPEC_SHA256 := "b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8"
const SPEC_VERSION := 1
const BLUEPRINT_SCHEMA := "operator.blueprint.v1"
const STATE_SCHEMA := "operator.blueprint_state.v1"
const EVENT_SCHEMA := "operator.blueprint_event.v1"
const CAPABILITY := "blueprint_v1"
const SPEC_CAPABILITY := "blueprint_v1@sha256:b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8"
const SPEC_HASH_CAPABILITY := "blueprint_spec_sha256"
const BLUEPRINT_COMMAND := "Blueprint"
const STATE_COMMAND := "BlueprintState"
const EVENT_COMMAND := "BlueprintEvent"
const MAX_COMPONENTS := 256
const MAX_STATE_VALUES := 1024
const MAX_WIRE_INTEGER := 9223372036854775807
const ANCHORS := [
	"world",
	"head",
	"left_controller",
	"right_controller",
	"left_palm",
	"right_palm",
]
const ANCHOR_SPECS := {
	"world": {
		"tracking": "origin",
	},
	"head": {
		"tracking": "head",
	},
	"left_controller": {
		"tracking": "controller",
	},
	"right_controller": {
		"tracking": "controller",
	},
	"left_palm": {
		"tracking": "hand",
	},
	"right_palm": {
		"tracking": "hand",
	},
}
const TRANSFORM := {
	"position": {
		"type": "vector3",
		"default": [
			0.0,
			0.0,
			0.0,
		],
	},
	"rotation": {
		"type": "quaternion",
		"default": [
			0.0,
			0.0,
			0.0,
			1.0,
		],
	},
	"scale": {
		"type": "positive_vector3",
		"default": [
			1.0,
			1.0,
			1.0,
		],
	},
}
const VALUE_TYPE_CONFORMANCE := {
	"boolean": {
		"valid": [
			true,
			false,
		],
		"invalid": [
			0,
			1,
			"true",
			null,
		],
	},
	"string": {
		"valid": [
			"",
			"ready",
		],
		"invalid": [
			0,
			true,
			null,
			[],
		],
	},
	"integer": {
		"valid": [
			0,
			-1,
			1.0,
		],
		"invalid": [
			1.5,
			true,
			"1",
			null,
		],
	},
	"number": {
		"valid": [
			0,
			-1,
			1.5,
		],
		"invalid": [
			true,
			"1",
			null,
			[],
		],
	},
	"color": {
		"valid": [
			"#fff",
			"#ffffff",
			"#ffffffff",
			[
				1,
				0.5,
				0,
			],
			[
				1.0,
				0.5,
				0.0,
				1.0,
			],
		],
		"invalid": [
			"red",
			"#12",
			"#gggggg",
			true,
			[
				1,
				0,
			],
			[
				1,
				0,
				"blue",
			],
			null,
		],
	},
	"color_map": {
		"valid": [
			{},
			{
				"active": "#00ff00",
				"error": [
					1,
					0,
					0,
					1,
				],
			},
		],
		"invalid": [
			[],
			{
				"active": true,
			},
			null,
		],
	},
	"number_array": {
		"valid": [
			[],
			[
				0,
				1.5,
				-2,
			],
		],
		"invalid": [
			0,
			[
				1,
				true,
			],
			[
				"1",
			],
			null,
		],
	},
	"integer_array": {
		"valid": [
			[],
			[
				0,
				1.0,
				-2,
			],
		],
		"invalid": [
			0,
			[
				1.5,
			],
			[
				true,
			],
			null,
		],
	},
	"string_array": {
		"valid": [
			[],
			[
				"left_knee_joint",
				"right_knee_joint",
			],
		],
		"invalid": [
			"joint",
			[
				0,
			],
			[
				true,
			],
			null,
		],
	},
}
const WIRE_INTEGER_CONFORMANCE := {
	"valid": [
		0,
		1,
		9223372036854775807,
	],
	"invalid": [
		-1,
		1.0,
		true,
		"1",
		null,
	],
}
const PRIMITIVES := {
	"ground_grid": {
		"host": "node3d",
		"implementation": "ground_grid",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"size": {
				"type": "number",
				"default": 8,
				"minimum": 1,
				"maximum": 40,
			},
			"spacing": {
				"type": "number",
				"default": 0.5,
				"minimum": 0.1,
				"maximum": 5,
			},
			"major_every": {
				"type": "integer",
				"default": 5,
				"minimum": 2,
				"maximum": 10,
			},
			"line_width": {
				"type": "number",
				"default": 0.01,
				"minimum": 0.001,
				"maximum": 0.05,
			},
			"color": {
				"type": "color",
				"default": "#8094aa66",
			},
			"major_color": {
				"type": "color",
				"default": "#b7cee099",
			},
			"placement_target": {
				"type": "string",
				"default": "",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
		},
		"events": {},
	},
	"model_lighting": {
		"host": "node3d",
		"implementation": "model_lighting",
		"singleton": true,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"key_energy": {
				"type": "number",
				"default": 1.6,
				"minimum": 0,
				"maximum": 4,
			},
			"fill_energy": {
				"type": "number",
				"default": 0.6,
				"minimum": 0,
				"maximum": 2,
			},
			"key_color": {
				"type": "color",
				"default": "#fff4e8",
			},
			"fill_color": {
				"type": "color",
				"default": "#d7e7ff",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"key_energy": {
				"type": "number",
				"required": false,
				"minimum": 0,
				"maximum": 4,
			},
			"fill_energy": {
				"type": "number",
				"required": false,
				"minimum": 0,
				"maximum": 2,
			},
		},
		"events": {},
	},
	"audio_cue": {
		"host": "node3d",
		"implementation": "audio_cue",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": false,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"enabled": {
				"type": "boolean",
				"default": true,
			},
			"volume": {
				"type": "number",
				"default": 1,
				"minimum": 0,
				"maximum": 1,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"pulse": {
				"type": "integer",
				"required": true,
				"semantics": "refresh_token",
				"minimum": -9007199254740991,
				"maximum": 9007199254740991,
			},
			"notes": {
				"type": "string_array",
				"required": true,
				"max_length": 4,
				"items_enum": [
					"do",
					"re",
					"mi",
					"fa",
					"low",
				],
			},
			"enabled": {
				"type": "boolean",
				"required": false,
			},
			"volume": {
				"type": "number",
				"required": false,
				"minimum": 0,
				"maximum": 1,
			},
		},
		"binding_groups": {
			"batch": [
				"pulse",
				"notes",
			],
		},
		"constraints": {
			"atomic_binding_groups": true,
		},
		"events": {},
		"peer_capability": "blueprint_audio_cue_v1",
	},
	"text_input": {
		"host": "system_menu",
		"implementation": "text_input",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"title": {
				"type": "string",
				"required": true,
			},
			"action": {
				"type": "string",
				"required": true,
			},
			"item_key": {
				"type": "string",
				"default": "",
			},
			"placeholder": {
				"type": "string",
				"default": "",
			},
			"max_length": {
				"type": "integer",
				"default": 200,
				"minimum": 1,
				"maximum": 4000,
			},
			"submit_text": {
				"type": "string",
				"default": "Send",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"value": {
				"type": "string",
				"required": true,
			},
			"available": {
				"type": "boolean",
				"required": false,
			},
		},
		"events": {
			"action": {
				"action_property": "action",
				"value_type": "string",
			},
		},
		"peer_capability": "blueprint_text_input_v1",
	},
	"choice_dialog": {
		"host": "node3d",
		"implementation": "choice_dialog",
		"singleton": true,
		"default_anchor": "head",
		"anchors": [
			"head",
		],
		"user_visibility_override": false,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": false,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"title": {
				"type": "string",
				"default": "Choose a result",
			},
			"text": {
				"type": "string",
				"default": "",
			},
			"action": {
				"type": "string",
				"required": true,
			},
			"choices": {
				"type": "string_array",
				"default": [],
				"max_length": 3,
			},
			"button_labels": {
				"type": "string_array",
				"default": [],
				"max_length": 3,
			},
			"ack_timeout_s": {
				"type": "number",
				"default": 10.0,
				"minimum": 1,
				"maximum": 30,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"text": {
				"type": "string",
				"required": false,
			},
			"request_id": {
				"type": "string",
				"required": true,
			},
			"available": {
				"type": "boolean",
				"required": false,
			},
			"acknowledged_request": {
				"type": "string",
				"required": false,
			},
			"message": {
				"type": "string",
				"required": false,
			},
		},
		"events": {
			"action": {
				"action_property": "action",
				"value_type": "string",
			},
		},
	},
	"controller_haptic": {
		"host": "node3d",
		"implementation": "controller_haptic",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": false,
		"peer_capability": "blueprint_controller_haptic_v1",
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"side": {
				"type": "string",
				"required": true,
				"enum": [
					"left",
					"right",
				],
			},
			"amplitude": {
				"type": "number",
				"default": 0.5,
				"minimum": 0,
				"maximum": 1,
			},
			"duration_ms": {
				"type": "number",
				"default": 50,
				"minimum": 10,
				"maximum": 1000,
			},
			"enabled": {
				"type": "boolean",
				"default": true,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"pulse": {
				"type": "integer",
				"required": true,
				"semantics": "refresh_token",
				"minimum": -9007199254740991,
				"maximum": 9007199254740991,
			},
			"amplitude": {
				"type": "number",
				"required": false,
				"minimum": 0,
				"maximum": 1,
			},
			"duration_ms": {
				"type": "number",
				"required": false,
				"minimum": 10,
				"maximum": 1000,
			},
			"enabled": {
				"type": "boolean",
				"required": false,
			},
		},
		"events": {},
	},
	"controller_model": {
		"host": "node3d",
		"implementation": "controller_model",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"side": {
				"type": "string",
				"required": true,
			},
			"opacity": {
				"type": "number",
				"default": 0.4,
				"minimum": 0,
				"maximum": 1,
			},
			"smoothing_ms": {
				"type": "number",
				"default": 40,
				"minimum": 0,
				"maximum": 1000,
			},
			"model": {
				"type": "string",
				"default": "auto",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"pose": {
				"type": "number_array",
				"required": true,
				"length": 7,
				"pose_array": true,
			},
			"color": {
				"type": "color",
				"required": false,
			},
			"profile": {
				"type": "string",
				"required": false,
			},
		},
		"events": {},
	},
	"hand_model": {
		"host": "node3d",
		"implementation": "hand_model",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"side": {
				"type": "string",
				"required": true,
			},
			"opacity": {
				"type": "number",
				"default": 0.4,
				"minimum": 0,
				"maximum": 1,
			},
			"smoothing_ms": {
				"type": "number",
				"default": 40,
				"minimum": 0,
				"maximum": 1000,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"joints": {
				"type": "number_array",
				"required": true,
				"length": 182,
				"pose_array": true,
			},
			"color": {
				"type": "color",
				"required": false,
			},
		},
		"events": {},
	},
	"robot_model": {
		"host": "node3d",
		"implementation": "robot_model",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"asset_sha256": {
				"type": "string",
				"required": true,
			},
			"asset_size": {
				"type": "integer",
				"required": true,
				"minimum": 20,
				"maximum": 67108864,
			},
			"asset_port": {
				"type": "integer",
				"required": true,
				"minimum": 1,
				"maximum": 65535,
			},
			"joint_names": {
				"type": "string_array",
				"required": true,
			},
			"smoothing_ms": {
				"type": "number",
				"default": 40,
				"minimum": 0,
				"maximum": 1000,
			},
			"stale_after_ms": {
				"type": "number",
				"default": 500,
				"minimum": 50,
				"maximum": 10000,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"joint_positions": {
				"type": "number_array",
				"required": true,
			},
			"base_pose": {
				"type": "number_array",
				"length": 7,
				"required": true,
			},
			"sample": {
				"type": "integer",
				"minimum": 0,
				"required": true,
				"semantics": "refresh_token",
			},
		},
		"events": {},
	},
	"label": {
		"host": "node3d",
		"implementation": "label",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
			"head",
			"left_controller",
			"right_controller",
			"left_palm",
			"right_palm",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"text": {
				"type": "string",
				"default": "",
			},
			"font_size": {
				"type": "integer",
				"default": 32,
				"minimum": 8,
				"maximum": 96,
			},
			"pixel_size": {
				"type": "number",
				"default": 0.0015,
				"minimum": 0.0002,
				"maximum": 0.01,
			},
			"outline_size": {
				"type": "integer",
				"default": 6,
				"minimum": 0,
				"maximum": 24,
			},
			"no_depth_test": {
				"type": "boolean",
				"default": true,
			},
			"color": {
				"type": "color",
				"default": "#ffffff",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"text": {
				"type": "string",
				"required": false,
			},
			"color": {
				"type": "color",
				"required": false,
			},
		},
		"events": {},
	},
	"status_lamp": {
		"host": "node3d",
		"implementation": "status_lamp",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
			"head",
			"left_controller",
			"right_controller",
			"left_palm",
			"right_palm",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"text": {
				"type": "string",
				"default": "",
			},
			"font_size": {
				"type": "integer",
				"default": 24,
				"minimum": 8,
				"maximum": 72,
			},
			"pixel_size": {
				"type": "number",
				"default": 0.001,
				"minimum": 0.0002,
				"maximum": 0.01,
			},
			"radius": {
				"type": "number",
				"default": 0.012,
				"minimum": 0.003,
				"maximum": 0.05,
			},
			"colors": {
				"type": "color_map",
				"default": {},
			},
			"pulse_states": {
				"type": "string_array",
				"default": [],
			},
			"pulse_hz": {
				"type": "number",
				"default": 2,
				"minimum": 0.5,
				"maximum": 8,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"state": {
				"type": "string",
				"required": true,
			},
			"text": {
				"type": "string",
				"required": false,
			},
		},
		"events": {},
	},
	"path": {
		"host": "node3d",
		"implementation": "path",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"points": {
				"type": "number_array",
				"default": [],
				"max_length": 6144,
			},
			"color": {
				"type": "color",
				"default": "#33ccff",
			},
			"width": {
				"type": "number",
				"default": 0.05,
				"minimum": 0.005,
				"maximum": 0.5,
			},
			"closed": {
				"type": "boolean",
				"default": false,
			},
			"no_depth_test": {
				"type": "boolean",
				"default": false,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"points": {
				"type": "number_array",
				"max_length": 6144,
				"required": false,
			},
			"color": {
				"type": "color",
				"required": false,
			},
		},
		"events": {},
	},
	"marker": {
		"host": "node3d",
		"implementation": "marker",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
			"head",
			"left_controller",
			"right_controller",
			"left_palm",
			"right_palm",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"shape": {
				"type": "string",
				"default": "sphere",
			},
			"color": {
				"type": "color",
				"default": "#ffc233",
			},
			"size": {
				"type": "number",
				"default": 0.15,
				"minimum": 0.01,
				"maximum": 2,
			},
			"text": {
				"type": "string",
				"default": "",
			},
			"pulse": {
				"type": "boolean",
				"default": false,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"position": {
				"type": "number_array",
				"length": 3,
				"required": false,
			},
			"color": {
				"type": "color",
				"required": false,
			},
			"text": {
				"type": "string",
				"required": false,
			},
		},
		"events": {},
	},
	"menu_item": {
		"host": "system_menu",
		"implementation": "menu_item",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"title": {
				"type": "string",
				"required": true,
			},
			"action": {
				"type": "string",
				"required": true,
			},
			"item_key": {
				"type": "string",
				"default": "",
			},
			"locked_text": {
				"type": "string",
				"default": "Enable",
			},
			"unlocked_text": {
				"type": "string",
				"default": "Disable",
			},
			"unavailable_text": {
				"type": "string",
				"default": "Unavailable",
			},
			"order": {
				"type": "integer",
				"default": 0,
				"minimum": -100,
				"maximum": 100,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"value": {
				"type": "boolean",
				"required": true,
			},
			"available": {
				"type": "boolean",
				"required": false,
			},
			"text": {
				"type": "string",
				"required": false,
			},
			"title": {
				"type": "string",
				"required": false,
			},
			"detail": {
				"type": "string",
				"required": false,
			},
			"ack_sequence": {
				"type": "integer",
				"required": false,
				"minimum": 0,
			},
			"ack_result": {
				"type": "string",
				"required": false,
				"enum": [
					"",
					"accepted",
					"rejected",
					"deferred",
				],
			},
			"ack_text": {
				"type": "string",
				"required": false,
			},
		},
		"events": {
			"action": {
				"action_property": "action",
				"value_type": "boolean",
			},
		},
	},
	"menu_action": {
		"host": "system_menu",
		"implementation": "menu_action",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": false,
		"peer_capability": "blueprint_hand_ops_v1",
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"action": {
				"type": "string",
				"required": true,
			},
			"text": {
				"type": "string",
				"default": "",
			},
			"detail": {
				"type": "string",
				"default": "",
			},
			"unavailable_text": {
				"type": "string",
				"default": "",
			},
			"style": {
				"type": "string",
				"default": "normal",
				"enum": [
					"normal",
					"primary",
					"danger",
				],
			},
			"order": {
				"type": "integer",
				"default": 0,
				"minimum": -100,
				"maximum": 100,
			},
			"item_key": {
				"type": "string",
				"default": "",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"text": {
				"type": "string",
				"required": false,
			},
			"detail": {
				"type": "string",
				"required": false,
			},
			"available": {
				"type": "boolean",
				"required": false,
			},
			"highlight": {
				"type": "boolean",
				"required": false,
			},
			"intent": {
				"type": "string",
				"required": false,
			},
			"ack_sequence": {
				"type": "integer",
				"required": false,
				"minimum": 0,
			},
			"ack_result": {
				"type": "string",
				"required": false,
				"enum": [
					"",
					"accepted",
					"rejected",
					"deferred",
				],
			},
			"ack_text": {
				"type": "string",
				"required": false,
			},
		},
		"events": {
			"action": {
				"action_property": "action",
				"value_type": "string",
			},
		},
	},
	"menu_select": {
		"host": "system_menu",
		"implementation": "menu_select",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"title": {
				"type": "string",
				"required": true,
			},
			"action": {
				"type": "string",
				"required": true,
			},
			"item_key": {
				"type": "string",
				"default": "",
			},
			"dialog_title": {
				"type": "string",
				"default": "",
			},
			"confirm_text": {
				"type": "string",
				"default": "Confirm",
			},
			"cancel_text": {
				"type": "string",
				"default": "Cancel",
			},
			"empty_text": {
				"type": "string",
				"default": "Not set",
			},
			"unavailable_text": {
				"type": "string",
				"default": "Unavailable",
			},
			"order": {
				"type": "integer",
				"default": 0,
				"minimum": -100,
				"maximum": 100,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"options": {
				"type": "string_array",
				"required": true,
			},
			"value": {
				"type": "string",
				"required": true,
			},
			"available": {
				"type": "boolean",
				"required": false,
			},
			"title": {
				"type": "string",
				"required": false,
			},
			"detail": {
				"type": "string",
				"required": false,
			},
			"ack_sequence": {
				"type": "integer",
				"required": false,
				"minimum": 0,
			},
			"ack_result": {
				"type": "string",
				"required": false,
				"enum": [
					"",
					"accepted",
					"rejected",
					"deferred",
				],
			},
			"ack_text": {
				"type": "string",
				"required": false,
			},
		},
		"events": {
			"action": {
				"action_property": "action",
				"value_type": "string",
			},
		},
	},
	"controller_menu": {
		"host": "system_menu",
		"implementation": "controller_menu",
		"singleton": true,
		"default_anchor": "left_controller",
		"anchors": [
			"left_controller",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"title": {
				"type": "string",
				"required": true,
			},
			"action": {
				"type": "string",
				"required": true,
			},
			"locked_text": {
				"type": "string",
				"default": "Unlock",
			},
			"unlocked_text": {
				"type": "string",
				"default": "Lock",
			},
			"unavailable_text": {
				"type": "string",
				"default": "Unavailable",
			},
			"secondary_action": {
				"type": "string",
				"default": "",
			},
			"secondary_text": {
				"type": "string",
				"default": "",
			},
			"item_key": {
				"type": "string",
				"default": "",
			},
			"secondary_item_key": {
				"type": "string",
				"default": "",
			},
			"order": {
				"type": "integer",
				"default": 0,
				"minimum": -100,
				"maximum": 100,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"value": {
				"type": "boolean",
				"required": true,
			},
			"available": {
				"type": "boolean",
				"required": false,
			},
			"secondary_available": {
				"type": "boolean",
				"required": false,
			},
			"detail": {
				"type": "string",
				"required": false,
			},
			"text": {
				"type": "string",
				"required": false,
			},
			"title": {
				"type": "string",
				"required": false,
			},
			"ack_sequence": {
				"type": "integer",
				"required": false,
				"minimum": 0,
			},
			"ack_result": {
				"type": "string",
				"required": false,
				"enum": [
					"",
					"accepted",
					"rejected",
					"deferred",
				],
			},
			"ack_text": {
				"type": "string",
				"required": false,
			},
		},
		"events": {
			"action": {
				"action_property": "action",
				"value_type": "boolean",
			},
			"secondary_action": {
				"action_property": "secondary_action",
				"value_type": "boolean",
			},
		},
	},
	"input_binding": {
		"host": "node3d",
		"implementation": "input_binding",
		"singleton": true,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": false,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"gesture": {
				"type": "string",
				"default": "dual_trigger_hold",
			},
			"action": {
				"type": "string",
				"required": true,
			},
			"hold_seconds": {
				"type": "number",
				"default": 1,
				"minimum": 0.5,
				"maximum": 5,
			},
			"ack_timeout_seconds": {
				"type": "number",
				"default": 3,
				"minimum": 0.5,
				"maximum": 10,
			},
			"target_component": {
				"type": "string",
				"default": "",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"available": {
				"type": "boolean",
				"required": true,
			},
			"required": {
				"type": "boolean",
				"required": true,
			},
			"acknowledged_request": {
				"type": "string",
				"required": true,
			},
			"success": {
				"type": "boolean",
				"required": true,
			},
			"message": {
				"type": "string",
				"required": false,
			},
		},
		"events": {
			"action": {
				"action_property": "action",
				"value_type": "string",
			},
		},
	},
	"palm_menu": {
		"host": "system_menu",
		"implementation": "palm_menu",
		"singleton": false,
		"default_anchor": "left_palm",
		"anchors": [
			"left_palm",
			"right_palm",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"title": {
				"type": "string",
				"required": true,
			},
			"action": {
				"type": "string",
				"required": true,
			},
			"item_key": {
				"type": "string",
				"default": "",
			},
			"locked_text": {
				"type": "string",
				"default": "Unlock",
			},
			"unlocked_text": {
				"type": "string",
				"default": "Lock",
			},
			"unavailable_text": {
				"type": "string",
				"default": "Unavailable",
			},
			"order": {
				"type": "integer",
				"default": 0,
				"minimum": -100,
				"maximum": 100,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"value": {
				"type": "boolean",
				"required": true,
			},
			"available": {
				"type": "boolean",
				"required": false,
			},
			"text": {
				"type": "string",
				"required": false,
			},
			"title": {
				"type": "string",
				"required": false,
			},
			"detail": {
				"type": "string",
				"required": false,
			},
			"ack_sequence": {
				"type": "integer",
				"required": false,
				"minimum": 0,
			},
			"ack_result": {
				"type": "string",
				"required": false,
				"enum": [
					"",
					"accepted",
					"rejected",
					"deferred",
				],
			},
			"ack_text": {
				"type": "string",
				"required": false,
			},
		},
		"events": {
			"action": {
				"action_property": "action",
				"value_type": "boolean",
			},
		},
	},
	"countdown": {
		"host": "node3d",
		"implementation": "countdown",
		"singleton": true,
		"default_anchor": "head",
		"anchors": [
			"head",
		],
		"user_visibility_override": false,
		"peer_capability": "blueprint_hand_ops_v1",
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"stale_after_ms": {
				"type": "number",
				"default": 500,
				"minimum": 100,
				"maximum": 5000,
			},
			"outcome_ms": {
				"type": "number",
				"default": 1200,
				"minimum": 0,
				"maximum": 3000,
			},
			"text": {
				"type": "string",
				"default": "",
			},
			"cancel_hint": {
				"type": "string",
				"default": "",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"active": {
				"type": "boolean",
				"required": true,
			},
			"remaining_ms": {
				"type": "number",
				"required": true,
				"minimum": 0,
				"maximum": 60000,
			},
			"total_ms": {
				"type": "number",
				"required": false,
				"minimum": 0,
				"maximum": 60000,
			},
			"sample": {
				"type": "integer",
				"minimum": 0,
				"required": true,
				"semantics": "refresh_token",
			},
			"text": {
				"type": "string",
				"required": false,
			},
			"cancel_hint": {
				"type": "string",
				"required": false,
			},
			"outcome": {
				"type": "string",
				"required": false,
				"enum": [
					"",
					"started",
					"cancelled",
				],
			},
			"outcome_text": {
				"type": "string",
				"required": false,
			},
		},
		"events": {},
	},
	"hand_joystick": {
		"host": "node3d",
		"implementation": "hand_joystick",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"peer_capability": "blueprint_hand_ops_v1",
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"side": {
				"type": "string",
				"required": true,
				"enum": [
					"left",
					"right",
				],
			},
			"mode": {
				"type": "string",
				"default": "planar",
				"enum": [
					"planar",
					"lateral",
				],
			},
			"dead_zone_m": {
				"type": "number",
				"default": 0.02,
				"minimum": 0,
				"maximum": 0.1,
			},
			"saturation_m": {
				"type": "number",
				"default": 0.1,
				"minimum": 0.02,
				"maximum": 0.3,
			},
			"stale_after_ms": {
				"type": "number",
				"default": 300,
				"minimum": 50,
				"maximum": 2000,
			},
			"color": {
				"type": "color",
				"default": "#4fc3f7",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"active": {
				"type": "boolean",
				"required": true,
			},
			"origin": {
				"type": "number_array",
				"length": 3,
				"required": true,
			},
			"frame": {
				"type": "number_array",
				"length": 4,
				"required": true,
			},
			"displacement": {
				"type": "number_array",
				"length": 3,
				"required": false,
			},
			"axes": {
				"type": "number_array",
				"length": 2,
				"required": true,
			},
			"dead_zone_m": {
				"type": "number",
				"required": false,
				"minimum": 0,
				"maximum": 0.1,
			},
			"saturation_m": {
				"type": "number",
				"required": false,
				"minimum": 0.02,
				"maximum": 0.3,
			},
			"text": {
				"type": "string",
				"required": false,
			},
			"sample": {
				"type": "integer",
				"minimum": 0,
				"required": true,
				"semantics": "refresh_token",
			},
		},
		"events": {},
	},
	"fingertip_tactile": {
		"host": "node3d",
		"implementation": "fingertip_tactile",
		"singleton": false,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"left_normal": {
				"type": "number_array",
				"length": 5,
				"required": false,
			},
			"left_tangential": {
				"type": "number_array",
				"length": 5,
				"required": false,
			},
			"left_direction": {
				"type": "number_array",
				"length": 5,
				"required": false,
			},
			"left_proximity": {
				"type": "number_array",
				"length": 5,
				"required": false,
			},
			"left_status": {
				"type": "integer_array",
				"length": 5,
				"required": false,
			},
			"right_normal": {
				"type": "number_array",
				"length": 5,
				"required": false,
			},
			"right_tangential": {
				"type": "number_array",
				"length": 5,
				"required": false,
			},
			"right_direction": {
				"type": "number_array",
				"length": 5,
				"required": false,
			},
			"right_proximity": {
				"type": "number_array",
				"length": 5,
				"required": false,
			},
			"right_status": {
				"type": "integer_array",
				"length": 5,
				"required": false,
			},
			"sample": {
				"type": "integer",
				"minimum": 0,
				"required": false,
				"semantics": "refresh_token",
			},
		},
		"binding_groups": {
			"left_hand": [
				"left_normal",
				"left_tangential",
				"left_direction",
				"left_proximity",
				"left_status",
			],
			"right_hand": [
				"right_normal",
				"right_tangential",
				"right_direction",
				"right_proximity",
				"right_status",
			],
		},
		"constraints": {
			"at_least_one_complete_binding_group": true,
		},
		"events": {},
	},
	"video_panel": {
		"host": "external_view",
		"implementation": "video_panel",
		"singleton": true,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"follow_camera": {
				"type": "boolean",
				"default": true,
			},
			"distance": {
				"type": "number",
				"default": 3.0,
				"minimum": 0.1,
				"maximum": 20.0,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"follow_camera": {
				"type": "boolean",
				"required": false,
			},
			"system_performance_text": {
				"type": "string",
				"required": false,
			},
			"status_state": {
				"type": "string",
				"required": false,
			},
			"status_text": {
				"type": "string",
				"required": false,
			},
		},
		"events": {},
	},
	"controller_help": {
		"host": "external_view",
		"implementation": "controller_help",
		"singleton": true,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
		},
		"events": {},
	},
	"control_frame": {
		"host": "external_view",
		"implementation": "control_frame",
		"singleton": true,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
		},
		"events": {},
	},
	"operation_trajectory": {
		"host": "external_view",
		"implementation": "operation_trajectory",
		"singleton": true,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
		},
		"events": {},
	},
	"dense_map": {
		"host": "external_view",
		"implementation": "dense_map",
		"singleton": true,
		"default_anchor": "world",
		"anchors": [
			"world",
		],
		"user_visibility_override": true,
		"properties": {
			"visible": {
				"type": "boolean",
				"default": true,
			},
			"settings_label": {
				"type": "string",
				"default": "",
			},
			"display": {
				"type": "string",
				"default": "world",
			},
			"scale": {
				"type": "number",
				"default": 0.2,
				"minimum": 0.01,
				"maximum": 1,
			},
			"distance": {
				"type": "number",
				"default": 1.0,
				"minimum": 0.2,
				"maximum": 5,
			},
			"height_below_head": {
				"type": "number",
				"default": 0.3,
				"minimum": -1,
				"maximum": 2,
			},
		},
		"bindings": {
			"visible": {
				"type": "boolean",
				"required": false,
			},
			"display": {
				"type": "string",
				"required": false,
			},
		},
		"events": {},
	},
}
