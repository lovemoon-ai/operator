use operator_xr::BlueprintPublisher;
use serde_json::{json, Value};

#[test]
fn historical_ghost_arrays_share_keys_and_reject_bad_samples_atomically() {
    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1", "blueprint_id": "pause", "revision": 1,
        "components": [
            {"id": "left.a", "type": "controller_model", "properties": {"side": "left"},
             "bindings": {"pose": "pose", "visible": "show", "color": "color", "profile": "profile"}},
            {"id": "left.b", "type": "controller_model", "properties": {"side": "left", "model": "pico_4"},
             "bindings": {"pose": "pose", "visible": "show"}},
            {"id": "right", "type": "hand_model", "properties": {"side": "right"},
             "bindings": {"joints": "joints", "visible": "show"}}
        ]
    }).to_string()).unwrap();
    let pose = vec![1.0, 2.0, 3.0, 0.0, 0.0, 0.0, 1.0];
    let joints: Vec<f64> = pose.iter().copied().cycle().take(182).collect();
    publisher
        .update_values_json(
            &json!({
                "pose": pose, "joints": joints, "show": true, "color": "#99ccff66",
                "profile": "/interaction_profiles/bytedance/pico4_controller"
            })
            .to_string(),
            1,
        )
        .unwrap();
    let previous = publisher.state_message_json().unwrap();
    for joint in 0..26 {
        let mut bad = joints.clone();
        bad[joint * 7 + 6] = 0.0;
        assert!(publisher
            .update_values_json(&json!({"joints":bad}).to_string(), 2)
            .is_err());
        assert_eq!(publisher.state_message_json().unwrap(), previous);
    }
    for (key, value) in [
        ("pose", json!([0, 0, 0, 0, 0, 0, 0])),
        ("pose", json!([0, 0, 0, 0, 0, 1])),
        ("joints", json!(vec![1; 181])),
        ("joints", json!(vec![1; 183])),
        ("pose", json!([1e308, 0, 0, 0, 0, 0, 1])),
        ("show", json!(1)),
        ("profile", json!(1)),
    ] {
        let patch = Value::Object([(key.to_owned(), value)].into_iter().collect());
        assert!(publisher.update_values_json(&patch.to_string(), 2).is_err());
        assert_eq!(publisher.state_message_json().unwrap(), previous);
    }
    publisher
        .update_values_json(&json!({"show":false}).to_string(), 3)
        .unwrap();
    // A static target is legal after an arbitrarily large timestamp gap; no sample token.
    publisher
        .update_values_json(
            &json!({"pose":pose, "show":true}).to_string(),
            1_000_000_000_000,
        )
        .unwrap();
}
