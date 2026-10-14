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
    publisher.update_values_json(&json!({
        "light.key": 2.0
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "robot.q": [0.35, -0.7, 0.35],
        "robot.base": [0.0, 0.8, -2.0, 0.0, 0.0, 0.0, 1.0],
        "robot.sample": 1024
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "robot.battery_text": "Battery 87%"
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "robot.status": "active",
        "robot.status_text": "Ready"
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "nav.route": [0.0, 0.02, 0.0, 0.8, 0.02, -1.5, 2.4, 0.02, -2.6, 3.0, 0.02, -4.5]
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "nav.goal": [3.0, 0.0, -4.5]
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "gripper.enabled": false,
        "gripper.ready": true
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "task.options": ["Pick cup", "Open drawer", "Wipe table"],
        "task.current": "",
        "task.ready": true
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "arm.powered": true,
        "arm.detail": "Joint 3 warm (61 °C)"
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "reset.available": true,
        "reset.required": false,
        "reset.ack": "req-7f3a",
        "reset.ok": true
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "teleop.unlocked": false
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "tactile.left.normal": [0.9, 0.6, 0.3, 0.1, 0.0],
        "tactile.left.tangential": [0.4, 0.2, 0.0, 0.0, 0.0],
        "tactile.left.direction": [0.0, 90.0, 0.0, 0.0, 0.0],
        "tactile.left.proximity": [0.0, 0.0, 0.2, 0.5, 0.8],
        "tactile.left.status": [1, 1, 1, 1, 1],
        "tactile.seq": 5812
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "video.visible": false,
        "rec.state": "recording",
        "rec.text": "REC 00:42",
        "perf.text": "Control loop 72 Hz · 18 ms"
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "ui.show_help": true
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "ui.show_trail": true
    }).to_string(), now_ns)?;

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
    publisher.update_values_json(&json!({
        "map.display": "minimap"
    }).to_string(), now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}

    #[test]
    fn runs() {
        main().unwrap();
    }
}
