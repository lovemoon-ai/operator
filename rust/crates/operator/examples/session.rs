use operator_xr::{BridgeConfig, XrSession};
use std::time::Duration;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let session = XrSession::new(BridgeConfig::default())?;
    session.start()?;
    println!("Operator session ready; connect the headset");
    if let Some(snapshot) = session.wait_snapshot(0, Some(Duration::from_secs(5)))? {
        println!(
            "generation={} connection={} frame={}",
            snapshot.generation, snapshot.connection_generation, snapshot.frame.frame_id
        );
    }
    session.close()?;
    Ok(())
}
