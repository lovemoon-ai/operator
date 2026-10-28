use operator_xr::{
    Blueprint, BlueprintPublisher, BlueprintState, BridgeConfig, MediaFrame, StreamsControl,
    XrSession,
};
use std::time::Duration;
const BP: &str = r#"{"schema":"operator.blueprint.v1","blueprint_id":"surface","revision":1,"components":[{"id":"status","type":"status_lamp","bindings":{"state":"status"}}]}"#;
const STATE: &str = r#"{"schema":"operator.blueprint_state.v1","blueprint_id":"surface","blueprint_revision":1,"sequence":1,"timestamp_ns":10,"values":{"status":"active"}}"#;
#[test]
fn stopped_session_all_readers_and_typed_mutators() {
    let config: BridgeConfig =
        serde_json::from_str(r#"{"discovery_unicast_targets":["127.0.0.1","::1"]}"#).unwrap();
    config.validate().unwrap();
    let s = XrSession::new(config).unwrap();
    assert!(!s.is_running());
    assert_eq!(s.blueprint_spec_version(), 1);
    assert_eq!(s.blueprint_spec_sha256(), operator_xr::SPEC_SHA256);
    for t in [None, Some(Duration::ZERO), Some(Duration::from_millis(1))] {
        assert!(s.latest().unwrap().is_none());
        assert!(s.latest_snapshot().unwrap().is_none());
        assert!(s.wait_next(0, t).unwrap().is_none());
        assert!(s.wait_snapshot(0, t).unwrap().is_none());
        assert!(s.poll_input_event(t).unwrap().is_none());
        assert!(s.poll_blueprint_event(t).unwrap().is_none());
        assert!(s.poll_blueprint_event_envelope(t).unwrap().is_none());
        assert!(s.poll_media_frame(t).unwrap().is_none());
    }
    for t in [None, Some(0.0), Some(0.001)] {
        assert!(s.wait_next_json(0, t).unwrap().is_none());
        assert!(s.poll_input_event_json(t).unwrap().is_none());
        assert!(s.poll_blueprint_event_json(t).unwrap().is_none());
    }
    for t in [-1.0, f64::NAN, f64::INFINITY, f64::MAX] {
        assert!(s.wait_next_json(0, Some(t)).is_err());
        assert!(s.poll_input_event_json(Some(t)).is_err());
        assert!(s.poll_blueprint_event_json(Some(t)).is_err());
    }
    assert!(s.latest_json().unwrap().is_none());
    assert!(s.streams_status().unwrap().is_none());
    assert!(!s.stats().unwrap().connected);
    assert!(s
        .send_media_down_frame(MediaFrame::new(1, 0, 1, 0, vec![]))
        .is_err());
    let control: StreamsControl = serde_json::from_str(
        r#"{"schema":"operator.streams_control.v1","streams":{},"local_tasks":{}}"#,
    )
    .unwrap();
    assert!(s.streams_control(&control).is_err());
    let bp: Blueprint = serde_json::from_str(BP).unwrap();
    let state: BlueprintState = serde_json::from_str(STATE).unwrap();
    assert!(s.publish_blueprint_state(&state).is_err());
    s.set_blueprint(&bp).unwrap();
    s.publish_blueprint_state(&state).unwrap();
    assert_eq!(
        s.update_blueprint_values_json(r#"{"status":"idle"}"#, 11)
            .unwrap(),
        2
    );
    s.clear_blueprint().unwrap();
    s.close().unwrap();
}
#[test]
fn publisher_rejects_invalid_state_without_losing_previous_publication() {
    let p = BlueprintPublisher::default();
    assert!(p.active_blueprint().unwrap().is_none());
    assert!(p.definition_message_json().is_err());
    assert!(p.state_message_json().is_err());
    assert!(p.publish_state_json(STATE).is_err());
    assert!(p.update_values_json("{}", 0).is_err());
    for malformed in ["", "[]", "null", "{"] {
        assert!(p.set_blueprint_json(malformed).is_err());
        assert!(p.publish_state_json(malformed).is_err());
        assert!(p.update_values_json(malformed, 0).is_err());
        assert!(p.descriptor_message_json(malformed).is_err());
        assert!(p.parse_event_message_json(malformed).is_err());
    }
    assert!(p
        .set_blueprint_json(&BP.replace("status_lamp", "not_a_component"))
        .is_err());
    p.set_blueprint_json(BP).unwrap();
    assert!(p
        .publish_state_json(&STATE.replace("surface", "wrong"))
        .is_err());
    p.publish_state_json(STATE).unwrap();
    assert!(p.publish_state_json(STATE).is_err());
    let max = STATE.replace("\"sequence\":1", &format!("\"sequence\":{}", i64::MAX));
    p.publish_state_json(&max).unwrap();
    assert!(matches!(
        p.update_values_json("{}", 1),
        Err(operator_xr::OperatorError::BlueprintState(_))
    ));
    p.clear().unwrap();
    assert!(p.active_blueprint().unwrap().is_none());
    assert!(p.blueprint_receiver().borrow().is_none());
    assert!(p.state_receiver().borrow().is_none());
}
#[test]
fn typed_and_json_configuration_reject_invalid_requests() {
    for value in [
        r#"{"discovery_unicast_targets":["hostname"]}"#,
        r#"{"discovery_unicast_targets":[4]}"#,
        r#"{"extra":true}"#,
    ] {
        assert!(serde_json::from_str::<BridgeConfig>(value).is_err());
    }
    for value in [
        r#"{"streams":[]}"#,
        r#"{"streams":["head","head"]}"#,
        r#"{"streams":["invalid"]}"#,
        r#"{"capture_streams":{"streams":[{"name":"","required":true}]}}"#,
    ] {
        let config: BridgeConfig = serde_json::from_str(value).unwrap();
        assert!(XrSession::new(config).is_err());
    }
}
