use super::*;

fn event(blueprint_id: &str, blueprint_revision: u64) -> BlueprintEvent {
    BlueprintEvent {
        schema: teleop_protocol::BLUEPRINT_EVENT_SCHEMA.to_string(),
        blueprint_id: blueprint_id.to_string(),
        blueprint_revision,
        sequence: 1,
        timestamp_ns: 1,
        component_id: "control".to_string(),
        action: "toggle".to_string(),
        value: serde_json::Value::Bool(true),
    }
}

#[test]
fn blueprint_event_state_drops_events_from_replaced_blueprints() {
    let old = Blueprint {
        schema: teleop_protocol::BLUEPRINT_SCHEMA.to_string(),
        blueprint_id: "old".to_string(),
        revision: 1,
        components: Vec::new(),
    };
    let new = Blueprint {
        schema: teleop_protocol::BLUEPRINT_SCHEMA.to_string(),
        blueprint_id: "new".to_string(),
        revision: 1,
        components: Vec::new(),
    };
    let mut state = BlueprintEventState::default();
    state.replace_blueprint(Some(&old));
    assert!(state.push_if_current(event("old", 1)));
    state.replace_blueprint(Some(&new));
    assert!(state.events.is_empty());
    assert!(!state.push_if_current(event("old", 1)));
    assert!(state.push_if_current(event("new", 1)));
}
