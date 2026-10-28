use operator_xr::{BridgeConfig, FrameAgeToken, XrSession};

fn main() {
    // Compile the exact pre-review wire literal used by downstream consumers.
    let input = operator_xr::xr_state::ControllerInput {
        sample_timestamp_ns: 7,
        values: std::collections::HashMap::new(),
    };
    assert_eq!(input.sample_timestamp_ns, 7);
    let config = BridgeConfig {
        pose_port: 0,
        pose_udp_port: 0,
        discovery_port: 0,
        telemetry_port: 0,
        ..Default::default()
    };
    let session = XrSession::new(config).unwrap();
    assert!(session.host_clock().unwrap().is_none());
    session.start().unwrap();
    let clock = session.host_clock().unwrap().unwrap();
    assert!(clock.running && !clock.time_domain_id.is_empty());
    assert!(session.latest_snapshot().unwrap().is_none());
    let token = FrameAgeToken {
        time_domain_id: clock.time_domain_id.clone(),
        generation: clock.generation,
        receive_sequence: 0,
        received_timestamp_ns: 0,
    };
    assert!(session.frame_age_ns(&token).is_err());
    session.close().unwrap();
    let closed = session.host_clock().unwrap().unwrap();
    assert!(!closed.running && closed.host_now_ns >= clock.host_now_ns);
    session.start().unwrap();
    assert_ne!(
        session.host_clock().unwrap().unwrap().time_domain_id,
        clock.time_domain_id
    );
    session.close().unwrap();
    println!("operator-xr candidate consumer: PASS");
}
