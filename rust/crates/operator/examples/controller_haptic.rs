//! Requires a real idle headset with the capability and a wearer to confirm.
//! cargo run -p operator-xr --example controller_haptic
use operator_xr::{BridgeConfig, XrSession};
use serde_json::json;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let session = XrSession::new(BridgeConfig::default())?;
    session.start()?;
    let supported = |stats: &operator_xr::SessionStats| {
        stats.connected
            && stats.blueprint_supported
            && stats
                .peer_capabilities
                .iter()
                .any(|c| c == operator_xr::BLUEPRINT_CONTROLLER_HAPTIC_CAPABILITY)
    };
    println!("Waiting for current peer Hello with blueprint_controller_haptic_v1");
    let initial = loop {
        let stats = session.stats()?;
        if supported(&stats) {
            break stats;
        }
        std::thread::sleep(Duration::from_millis(100));
    };
    let components: Vec<_> = ["left", "right"].into_iter().map(|side| json!({
        "id":side, "type":"controller_haptic", "properties":{"side":side, "amplitude":0.6, "duration_ms":60},
        "bindings":{"pulse":format!("{side}.pulse")}
    })).collect();
    session.set_blueprint_json(&json!({"schema":"operator.blueprint.v1", "blueprint_id":"haptic.demo", "revision":1, "components":components}).to_string())?;
    let mut values = json!({"left.pulse":0, "right.pulse":0});
    let now = || {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos() as u64
    };
    session.update_blueprint_values_json(&values.to_string(), now())?; // silent baseline
    for side in ["left", "right", "both"] {
        std::thread::sleep(Duration::from_secs(1));
        let stats = session.stats()?;
        if !supported(&stats)
            || (stats.generation, stats.connection_generation)
                != (initial.generation, initial.connection_generation)
        {
            println!("Connection changed; restart to establish a fresh baseline");
            break;
        }
        for hand in ["left", "right"] {
            if side == "both" || side == hand {
                let key = format!("{hand}.pulse");
                values[&key] = json!(values[&key].as_i64().unwrap() + 1);
            }
        }
        session.update_blueprint_values_json(&values.to_string(), now())?;
        println!("Requested {side}; wearer confirmation required");
    }
    std::thread::sleep(Duration::from_secs(1));
    session.close()?;
    Ok(())
}
