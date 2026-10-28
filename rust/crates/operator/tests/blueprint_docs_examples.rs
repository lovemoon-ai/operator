//! Generated from scripts/blueprint_docs by scripts/generate_blueprint_docs.py. Do not edit.
//! Every Rust snippet on the Blueprint docs site, compiled and run.

mod quickstart {
use operator_xr::BlueprintPublisher;
use serde_json::{json, Value};

/// `send` writes one adapter message to the xr-bridge link; `incoming` is one line it received.
pub fn run(send: impl Fn(String), incoming: &str) -> Result<(), Box<dyn std::error::Error>> {
    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({                          // structure: send rarely
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [
            {"id": "status", "type": "status_lamp", "anchor": "right_controller",
             "bindings": {"state": "robot.status"}},
            {"id": "gripper", "type": "menu_item",
             "properties": {"title": "Gripper", "action": "gripper.toggle"},
             "bindings": {"value": "gripper.enabled"}}
        ]
    }).to_string())?;
    send(publisher.definition_message_json()?);
    publisher.update_values_json(                                   // state: latest wins
        &json!({"robot.status": "active", "gripper.enabled": false}).to_string(), 0)?;
    send(publisher.state_message_json()?);

    let event: Value = serde_json::from_str(&publisher.parse_event_message_json(incoming)?)?;
    if event["action"] == "gripper.toggle" {                        // interactions
        let enabled = event["value"].as_bool().unwrap_or(false);
        publisher.update_values_json(&json!({"gripper.enabled": enabled}).to_string(), 1)?;
        send(publisher.state_message_json()?);
    }
    Ok(())
}

    #[test]
    fn runs() {
        run(|_message| {}, "{\"type\":\"BlueprintEvent\",\"event\":{\"schema\":\"operator.blueprint_event.v1\",\"blueprint_id\":\"demo\",\"blueprint_revision\":1,\"sequence\":1,\"timestamp_ns\":1,\"component_id\":\"gripper\",\"action\":\"gripper.toggle\",\"value\":true}}").unwrap();
    }
}

mod ground_grid {
use operator_xr::BlueprintPublisher;
use serde_json::json;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "floor",
        "type": "ground_grid",
        "properties": {
            "size": 6.0,
            "spacing": 0.5,
            "major_every": 4,
            "placement_target": "robot"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod model_lighting {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "lighting",
        "type": "model_lighting",
        "properties": {
            "key_energy": 1.6,
            "key_color": "#fff4e8",
            "fill_energy": 0.6,
            "fill_color": "#d7e7ff"
        },
        "bindings": {"key_energy": "light.key"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "light.key": 2.0
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod audio_cue {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "align.sound",
        "type": "audio_cue",
        "bindings": {
            "pulse": "align.pulse",
            "notes": "align.notes",
            "enabled": "align.enabled",
            "volume": "align.volume"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "align.pulse": 0,
        "align.notes": [],
        "align.enabled": true,
        "align.volume": 0.7
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod text_input {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "prompt",
        "type": "text_input",
        "properties": {
            "title": "Prompt",
            "action": "prompt.submit",
            "placeholder": "Type a prompt",
            "max_length": 200
        },
        "bindings": {"value": "prompt.text", "available": "prompt.ready"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "prompt.ready": true,
        "prompt.text": "walk forward two steps"
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod choice_dialog {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "result",
        "type": "choice_dialog",
        "properties": {
            "action": "episode.resolve",
            "title": "Recording stopped",
            "choices": ["success", "failure", "discarded"],
            "button_labels": ["Success + save", "Failure + save", "Discard + delete"]
        },
        "bindings": {
            "visible": "result.visible",
            "available": "result.available",
            "request_id": "result.id",
            "text": "result.text",
            "acknowledged_request": "result.ack",
            "message": "result.message"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "result.id": "episode-42",
        "result.visible": true,
        "result.available": true,
        "result.text": "Choose the result",
        "result.ack": "",
        "result.message": ""
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod controller_haptic {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "align.left.haptic",
        "type": "controller_haptic",
        "properties": {"side": "left"},
        "bindings": {
            "pulse": "align.left.pulse",
            "amplitude": "align.amplitude",
            "duration_ms": "align.duration_ms",
            "enabled": "align.enabled"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "align.left.pulse": 0,
        "align.amplitude": 0.6,
        "align.duration_ms": 60,
        "align.enabled": true
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod controller_model {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "pause.left.controller",
        "type": "controller_model",
        "properties": {"side": "left", "model": "auto"},
        "bindings": {
            "pose": "pause.left.pose",
            "profile": "pause.left.profile",
            "color": "pause.color",
            "visible": "pause.visible"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r##"{
        "pause.left.pose": [-0.25, 1.2, -0.4, 0, 0, 0, 1],
        "pause.left.profile": "/interaction_profiles/bytedance/pico4_controller",
        "pause.color": "#99ccff",
        "pause.visible": true
    }"##, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod hand_model {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "pause.left.hand",
        "type": "hand_model",
        "properties": {"side": "left"},
        "bindings": {
            "joints": "pause.left.joints",
            "color": "pause.color",
            "visible": "pause.visible"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r##"{
        "pause.left.joints": [-0.25, 1.2, -0.4, 0, 0, 0, 1, -0.25, 1.16, -0.4, 0, 0, 0, 1, -0.29, 1.19, -0.4, 0, 0, 0, 1, -0.29, 1.2049999999999998, -0.4, 0, 0, 0, 1, -0.29, 1.22, -0.4, 0, 0, 0, 1, -0.29, 1.2349999999999999, -0.4, 0, 0, 0, 1, -0.28, 1.2, -0.4, 0, 0, 0, 1, -0.28, 1.22, -0.4, 0, 0, 0, 1, -0.28, 1.24, -0.4, 0, 0, 0, 1, -0.28, 1.26, -0.4, 0, 0, 0, 1, -0.28, 1.28, -0.4, 0, 0, 0, 1, -0.26, 1.2, -0.4, 0, 0, 0, 1, -0.26, 1.22, -0.4, 0, 0, 0, 1, -0.26, 1.24, -0.4, 0, 0, 0, 1, -0.26, 1.26, -0.4, 0, 0, 0, 1, -0.26, 1.28, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.2, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.22, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.24, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.26, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.28, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.2, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.22, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.24, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.26, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.28, -0.4, 0, 0, 0, 1],
        "pause.color": "#99ccff",
        "pause.visible": true
    }"##, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod robot_model {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "robot",
        "type": "robot_model",
        "properties": {
            "asset_sha256": "9f2c4e7a1b3d5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8",
            "asset_size": 1482112,
            "asset_port": 8765,
            "joint_names": ["hip", "knee", "ankle"]
        },
        "bindings": {
            "joint_positions": "robot.q",
            "base_pose": "robot.base",
            "sample": "robot.sample"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "robot.q": [0.35, -0.7, 0.35],
        "robot.base": [0.0, 0.8, -2.0, 0.0, 0.0, 0.0, 1.0],
        "robot.sample": 1024
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod label {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "battery",
        "type": "label",
        "anchor": "world",
        "transform": {"position": [0.0, 1.6, -2.0]},
        "properties": {"font_size": 40, "color": "#ffffff"},
        "bindings": {"text": "robot.battery_text"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "robot.battery_text": "Battery 87%"
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod status_lamp {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "robot_status",
        "type": "status_lamp",
        "anchor": "right_controller",
        "properties": {
            "colors": {"connecting": "#3b82f6"},
            "pulse_states": ["connecting", "warning"],
            "text": "Robot"
        },
        "bindings": {"state": "robot.status", "text": "robot.status_text"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "robot.status": "active",
        "robot.status_text": "Ready"
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod path {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "route",
        "type": "path",
        "properties": {"width": 0.08, "color": "#33ccff"},
        "bindings": {"points": "nav.route"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "nav.route": [0.0, 0.02, 0.0, 0.8, 0.02, -1.5, 2.4, 0.02, -2.6, 3.0, 0.02, -4.5]
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod marker {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "goal",
        "type": "marker",
        "properties": {
            "size": 0.3,
            "pulse": true,
            "shape": "pin",
            "text": "Goal A"
        },
        "bindings": {"position": "nav.goal"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "nav.goal": [3.0, 0.0, -4.5]
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod menu_item {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "gripper_toggle",
        "type": "menu_item",
        "properties": {
            "title": "Gripper",
            "action": "gripper.toggle",
            "locked_text": "Enable",
            "unlocked_text": "Disable"
        },
        "bindings": {"value": "gripper.enabled", "available": "gripper.ready"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "gripper.enabled": false,
        "gripper.ready": true
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod menu_action {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "rec.toggle",
        "type": "menu_action",
        "properties": {
            "action": "rec.toggle",
            "text": "Start recording",
            "style": "primary",
            "order": 10
        },
        "bindings": {
            "text": "rec.text",
            "highlight": "rec.active",
            "intent": "rec.intent",
            "ack_sequence": "ui.ack.sequence",
            "ack_result": "ui.ack.result",
            "ack_text": "ui.ack.text"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "rec.text": "Start recording",
        "rec.intent": "start",
        "rec.active": false
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod menu_select {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "task",
        "type": "menu_select",
        "properties": {
            "title": "Task",
            "action": "task.select",
            "dialog_title": "Choose a task"
        },
        "bindings": {
            "options": "task.options",
            "value": "task.current",
            "available": "task.ready"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "task.options": ["Pick cup", "Open drawer", "Wipe table"],
        "task.current": "",
        "task.ready": true
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod controller_menu {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "arm_menu",
        "type": "controller_menu",
        "properties": {
            "title": "Arm power",
            "action": "arm.power",
            "secondary_action": "arm.reset",
            "secondary_text": "Reset"
        },
        "bindings": {"value": "arm.powered", "detail": "arm.detail"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "arm.powered": true,
        "arm.detail": "Joint 3 warm (61 °C)"
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod input_binding {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "reset_hold",
        "type": "input_binding",
        "properties": {
            "action": "robot.reset",
            "hold_seconds": 1.0,
            "target_component": "robot"
        },
        "bindings": {
            "available": "reset.available",
            "required": "reset.required",
            "acknowledged_request": "reset.ack",
            "success": "reset.ok"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "reset.available": true,
        "reset.required": false,
        "reset.ack": "req-7f3a",
        "reset.ok": true
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod palm_menu {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "teleop_lock",
        "type": "palm_menu",
        "anchor": "left_palm",
        "properties": {"title": "Teleop", "action": "teleop.lock"},
        "bindings": {"value": "teleop.unlocked"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "teleop.unlocked": false
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod countdown {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "rec.countdown",
        "type": "countdown",
        "bindings": {
            "active": "cd.active",
            "remaining_ms": "cd.remaining_ms",
            "sample": "cd.sample",
            "total_ms": "cd.total_ms",
            "text": "cd.text",
            "cancel_hint": "cd.hint",
            "outcome": "cd.outcome",
            "outcome_text": "cd.outcome_text"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "cd.active": true,
        "cd.remaining_ms": 1800,
        "cd.total_ms": 3000,
        "cd.sample": 17,
        "cd.text": "Start recording",
        "cd.hint": "Press again to cancel"
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod hand_joystick {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "walk",
        "type": "hand_joystick",
        "properties": {"side": "left"},
        "bindings": {
            "active": "walk.active",
            "origin": "walk.origin",
            "frame": "walk.frame",
            "axes": "walk.axes",
            "sample": "walk.sample",
            "displacement": "walk.displacement",
            "text": "walk.text"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "walk.active": true,
        "walk.origin": [0.12, 1.05, -0.32],
        "walk.frame": [0.0, 0.0, 0.0, 1.0],
        "walk.displacement": [0.02, 0.0, -0.05],
        "walk.axes": [0.0, 0.42],
        "walk.sample": 31,
        "walk.text": "0.42 m/s"
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod fingertip_tactile {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "touch",
        "type": "fingertip_tactile",
        "bindings": {
            "left_normal": "tactile.left.normal",
            "left_tangential": "tactile.left.tangential",
            "left_direction": "tactile.left.direction",
            "left_proximity": "tactile.left.proximity",
            "left_status": "tactile.left.status",
            "sample": "tactile.seq"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "tactile.left.normal": [65535, 4000, 100, 0, 0],
        "tactile.left.tangential": [1200, 200, 0, 0, 0],
        "tactile.left.direction": [0.0, 90.0, 0.0, 0.0, 0.0],
        "tactile.left.proximity": [0.0, 0.0, 0.2, 0.5, 0.8],
        "tactile.left.status": [0, 0, 0, 0, 0],
        "tactile.seq": 5812
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod video_panel {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "video_panel",
        "type": "video_panel",
        "properties": {"distance": 2.5, "follow_camera": true},
        "bindings": {
            "visible": "video.visible",
            "system_performance_text": "perf.text",
            "status_state": "rec.state",
            "status_text": "rec.text"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "video.visible": false,
        "rec.state": "recording",
        "rec.text": "REC 00:42",
        "perf.text": "Control loop 72 Hz · 18 ms"
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod controller_help {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "controller_help",
        "type": "controller_help",
        "properties": {"settings_label": "Controller help"},
        "bindings": {"visible": "ui.show_help"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "ui.show_help": true
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod control_frame {
use operator_xr::BlueprintPublisher;
use serde_json::json;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "control_frame",
        "type": "control_frame",
        "properties": {"settings_label": "Control frame"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod operation_trajectory {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "operation_trajectory",
        "type": "operation_trajectory",
        "properties": {"settings_label": "Operation trajectory"},
        "bindings": {"visible": "ui.show_trail"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "ui.show_trail": true
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}

mod dense_map {
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "dense_map",
        "type": "dense_map",
        "properties": {
            "scale": 0.2,
            "distance": 1.0,
            "height_below_head": 0.3,
            "display": "minimap"
        },
        "bindings": {"display": "map.display"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r#"{
        "map.display": "minimap"
    }"#, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}
