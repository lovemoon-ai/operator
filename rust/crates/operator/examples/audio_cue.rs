//! Real Hello-gated host demo. No robot control or APK installation.
//! cargo run -p operator-xr --example audio_cue -- [--once]
//! Each new connection gets a silent baseline. Target wearer acceptance needed.
use operator_xr::{BridgeConfig, SessionStats, XrSession};
use serde_json::json;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
const AUDIO: &str = "blueprint_audio_cue_v1";
const HAPTIC: &str = "blueprint_controller_haptic_v1";
fn supported(s: &SessionStats) -> bool {
    s.connected && s.blueprint_supported && s.peer_capabilities.iter().any(|c| c == AUDIO)
}
fn generation(s: &SessionStats) -> (u64, u64) {
    (s.generation, s.connection_generation)
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let once = std::env::args().any(|a| a == "--once");
    let session = XrSession::new(BridgeConfig::default())?;
    session.start()?;
    let now = || {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos() as u64
    };
    let mut completed = None;
    loop {
        let initial = session.stats()?;
        if !supported(&initial) || completed == Some(generation(&initial)) {
            std::thread::sleep(Duration::from_millis(100));
            continue;
        }
        let current = generation(&initial);
        let mut components = vec![json!({"id":"sound", "type":"audio_cue",
            "bindings":{"pulse":"p","notes":"notes","enabled":"enabled","volume":"volume"}})];
        let haptics = initial.peer_capabilities.iter().any(|c| c == HAPTIC);
        if haptics {
            for side in ["left", "right"] {
                components.push(json!({"id":side, "type":"controller_haptic",
                    "properties":{"side":side,"amplitude":0.6,"duration_ms":60},
                    "bindings":{"pulse":format!("{side}.pulse")}}));
            }
        }
        session.set_blueprint_json(
            &json!({"schema":"operator.blueprint.v1",
            "blueprint_id":"audio.demo","revision":1,"components":components})
            .to_string(),
        )?;
        let mut values = json!({"p":0,"notes":[],"enabled":true,"volume":0.7});
        if haptics {
            values["left.pulse"] = json!(0);
            values["right.pulse"] = json!(0);
        }
        session.update_blueprint_values_json(&values.to_string(), now())?; // SILENT baseline
        let batches = [
            (vec!["do"], true, 0.7),
            (vec!["do", "re", "mi", "fa"], true, 0.7),
            (vec![], true, 0.7),
            (vec!["low"], true, 0.7),
            (vec!["fa"], false, 0.7),
            (vec!["mi"], true, 0.0),
            (vec!["re"], true, 0.7),
        ];
        let mut interrupted = false;
        for (i, (notes, enabled, volume)) in batches.iter().enumerate() {
            for _ in 0..50 {
                let stats = session.stats()?;
                if !supported(&stats) || generation(&stats) != current {
                    interrupted = true;
                    break;
                }
                std::thread::sleep(Duration::from_millis(20));
            }
            if interrupted {
                break;
            }
            values["p"] = json!(i + 1);
            values["notes"] = json!(notes);
            values["enabled"] = json!(enabled);
            values["volume"] = json!(volume);
            if haptics {
                values["left.pulse"] = json!(i + 1);
                values["right.pulse"] = json!(i + 1);
            }
            session.update_blueprint_values_json(&values.to_string(), now())?;
            println!("Requested {notes:?}, enabled={enabled}, volume={volume}; local mute wins");
        }
        if interrupted {
            println!("New connection: wait for Hello and silent baseline");
            continue;
        }
        std::thread::sleep(Duration::from_millis(500));
        session.clear_blueprint()?;
        completed = Some(current);
        if once {
            break;
        }
        println!("Demo complete; waiting for reconnect. Ctrl-C exits.");
    }
    session.close()?;
    Ok(())
}
