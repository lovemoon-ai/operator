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
