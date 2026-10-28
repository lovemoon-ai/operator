//! Host schema/publisher tests. No device or tactile coverage is implied.
use operator_xr::BlueprintPublisher;
use serde_json::{json, Value};

fn blueprint() -> Value {
    json!({"schema":"operator.blueprint.v1", "blueprint_id":"haptic", "revision":1,
    "components":[
        {"id":"left", "type":"controller_haptic", "properties":{"side":"left"},
         "bindings":{"pulse":"p", "amplitude":"a", "duration_ms":"d", "enabled":"e"}},
        {"id":"same.side", "type":"controller_haptic", "properties":{"side":"left"}, "bindings":{"pulse":"p"}},
        {"id":"right", "type":"controller_haptic", "properties":{"side":"right"}, "bindings":{"pulse":"r"}}
    ]})
}

#[test]
fn schema_and_atomic_publisher_accept_safe_integers_and_boundaries() {
    let p = BlueprintPublisher::new();
    p.set_blueprint_json(&blueprint().to_string()).unwrap();
    for token in [-9007199254740991_i64, -1, 0, 9007199254740991] {
        for (amplitude, duration) in [(0, 10), (1, 1000)] {
            p.update_values_json(
                &json!({"p": token, "a": amplitude, "d": duration, "e": true}).to_string(),
                1,
            )
            .unwrap();
        }
    }
    let previous = p.state_message_json().unwrap();
    for (key, value) in [
        ("p", json!(9007199254740992_i64)),
        ("p", json!(-9007199254740992_i64)),
        ("p", json!(i64::MAX)),
        ("p", json!(true)),
        ("p", json!("1")),
        ("p", Value::Null),
        ("p", json!(1.5)),
        ("p", json!([])),
        ("a", json!(true)),
        ("a", json!(-0.01)),
        ("a", json!(1.01)),
        ("d", json!(true)),
        ("d", json!(9.99)),
        ("d", json!(1000.01)),
        ("e", json!(1)),
        ("e", json!("true")),
    ] {
        let patch = Value::Object([(key.to_owned(), value)].into_iter().collect());
        assert!(
            p.update_values_json(&patch.to_string(), 2).is_err(),
            "{patch}"
        );
        assert_eq!(p.state_message_json().unwrap(), previous);
    }
    for bad in [r#"{"p":NaN}"#, r#"{"p":Infinity}"#, r#"{"a":1e400}"#] {
        assert!(p.update_values_json(bad, 2).is_err());
        assert_eq!(p.state_message_json().unwrap(), previous);
    }
    for (key, value) in [
        ("side", json!("center")),
        ("side", json!(true)),
        ("amplitude", json!(-1)),
        ("duration_ms", json!(1001)),
        ("enabled", json!(0)),
    ] {
        let mut bad = blueprint();
        bad["components"][0]["properties"][key] = value;
        assert!(p.set_blueprint_json(&bad.to_string()).is_err());
    }
    let mut bad = blueprint();
    bad["components"][0]["bindings"]
        .as_object_mut()
        .unwrap()
        .remove("pulse");
    assert!(p.set_blueprint_json(&bad.to_string()).is_err());
}
