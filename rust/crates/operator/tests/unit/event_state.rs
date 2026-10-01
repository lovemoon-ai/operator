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

#[test]
fn input_context_storage_is_bounded_and_batches_are_detectable() {
    use xr_bridge::sdk::XrStateObserver;
    let shared = SharedState::default();
    shared.connection(true);
    let frame = |count: usize, level: f64| {
        let mut f = XrStateFrame::default();
        let mut c = crate::xr_state::ControllerState::default();
        for n in 0..count {
            c.input.values.insert(format!("{n}_button"), level);
        }
        f.controllers.left = Some(c);
        Arc::new(f)
    };
    shared.frame(frame(4, 1.0));
    let weak = Arc::downgrade(
        shared.latest.lock().unwrap().input_events[0]
            .context
            .as_ref()
            .unwrap(),
    );
    // Simulate a consumer holding the first edge while its remaining batch is
    // evicted. Index/count plus drops make that incomplete group rejectable.
    let first = shared
        .latest
        .lock()
        .unwrap()
        .input_events
        .pop_front()
        .unwrap();
    assert_eq!((first.event_index, first.event_count), (0, 4));
    for i in 0..10_000 {
        shared.frame(frame(4, (i % 2) as f64));
    }
    let state = shared.latest.lock().unwrap();
    assert!(state.input_events.len() <= 256);
    assert!(state.input_events_dropped > 0);
    assert_eq!(state.input_events.front().unwrap().event_index, 0);
    drop(state);
    drop(first);
    assert!(weak.upgrade().is_none()); // no hidden history retains contexts
    shared.frame(frame(300, 1.0));
    let state = shared.latest.lock().unwrap();
    assert!(state.input_events.len() <= 256);
    assert!(!state
        .input_events
        .iter()
        .any(|e| e.receive_sequence == state.receive_sequence));
}

#[test]
fn receipt_age_checks_domain_and_future_without_retaining_history() {
    use xr_bridge::sdk::XrStateObserver;
    let s = XrSession::new(BridgeConfig::default()).unwrap();
    assert!(s.host_clock().unwrap().is_none());
    {
        let mut state = s.shared.latest.lock().unwrap();
        state.origin = Some(std::time::Instant::now());
        state.generation = 1;
        state.time_domain_id = "unit-test-domain".into();
        state.running = true;
    }
    s.shared.connection(true);
    s.shared.frame(Arc::new(XrStateFrame::default()));
    let snap = s.latest_snapshot().unwrap().unwrap();
    let token = snap.age_token();
    assert!(s.snapshot_age_ns(&snap).unwrap() >= snap.age_ns);
    assert!(s
        .frame_age_ns_json(&serde_json::to_string(&token).unwrap())
        .is_ok());
    assert!(s.frame_age_ns_json("{}").is_err());
    let mut invalid = token.clone();
    invalid.received_timestamp_ns = u64::MAX;
    assert!(s.frame_age_ns(&invalid).is_err());
    invalid = token.clone();
    invalid.receive_sequence = 0;
    assert!(s.frame_age_ns(&invalid).is_err());
    invalid = token.clone();
    invalid.generation = 2;
    assert!(s.frame_age_ns(&invalid).is_err());
    let other = XrSession::new(BridgeConfig::default()).unwrap();
    assert!(other.frame_age_ns(&token).is_err());
    s.shared.connection(false);
    assert!(s.frame_age_ns(&token).is_ok());
    s.shared.latest.lock().unwrap().running = false;
    assert!(s.frame_age_ns(&token).is_ok());
}
