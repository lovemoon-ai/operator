//! Host contract/publisher coverage, not XR playback acceptance.
use operator_xr::BlueprintPublisher;
use serde_json::{json, Value};
fn definition() -> Value {
    json!({"schema":"operator.blueprint.v1","blueprint_id":"sound","revision":1,
        "components":[{"id":"sound","type":"audio_cue",
            "bindings":{"pulse":"p","notes":"n","enabled":"e","volume":"v"}},
            {"id":"left","type":"controller_haptic","properties":{"side":"left"},"bindings":{"pulse":"p"}}]})
}
#[test]
fn atomic_snapshot_validation_and_publisher_retention() {
    let p = BlueprintPublisher::new();
    p.set_blueprint_json(&definition().to_string()).unwrap();
    assert!(p.update_values_json(r#"{"p":1}"#, 0).is_err());
    for token in [-9007199254740991_i64, -1, 0, 9007199254740991] {
        for notes in [json!([]), json!(["low"]), json!(["do", "re", "mi", "fa"])] {
            p.update_values_json(
                &json!({"p":token,"n":notes,"e":true,"v":0.7}).to_string(),
                1,
            )
            .unwrap();
        }
    }
    let previous = p.state_message_json().unwrap();
    for patch in [
        json!({"p":true}),
        json!({"p":1.5}),
        json!({"p":9007199254740992_i64}),
        json!({"p":null}),
        json!({"n":null}),
        json!({"n":"do"}),
        json!({"n":[true]}),
        json!({"n":["DO"]}),
        json!({"n":["do","re","mi","fa","low"]}),
        json!({"v":true}),
        json!({"v":-0.1}),
        json!({"v":1.1}),
        json!({"e":1}),
    ] {
        assert!(
            p.update_values_json(&patch.to_string(), 2).is_err(),
            "{patch}"
        );
        assert_eq!(p.state_message_json().unwrap(), previous);
    }
    // Full snapshots require both pair members; omission of both is valid.
    for values in [json!({"p":2}), json!({"n":[]})] {
        let state = json!({"schema":"operator.blueprint_state.v1","blueprint_id":"sound",
            "blueprint_revision":1,"sequence":100,"timestamp_ns":1,"values":values});
        assert!(p.publish_state_json(&state.to_string()).is_err());
        assert_eq!(p.state_message_json().unwrap(), previous);
    }
    p.publish_state_json(
        &json!({"schema":"operator.blueprint_state.v1","blueprint_id":"sound",
        "blueprint_revision":1,"sequence":100,"timestamp_ns":1,"values":{"e":false}})
        .to_string(),
    )
    .unwrap();
    p.set_blueprint_json(&definition().to_string()).unwrap();
    assert!(p.update_values_json(r#"{"p":2}"#, 1).is_err()); // resend resets publisher values too
    let mut bad = definition();
    bad["components"][0]["bindings"]
        .as_object_mut()
        .unwrap()
        .remove("notes");
    assert!(p.set_blueprint_json(&bad.to_string()).is_err());
}
