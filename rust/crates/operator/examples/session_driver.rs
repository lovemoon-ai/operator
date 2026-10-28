//! Host conformance driver. Uses only the public SDK; wire peers live in tests/sdk.
use operator_xr::{BridgeConfig, MediaFrame, SessionError, XrSession};
use std::{
    io::{self, BufRead, Write},
    sync::{Arc, Mutex},
    time::Duration,
};
fn run(s: &XrSession, fields: &[&str]) -> Result<Option<String>, SessionError> {
    let method = fields[1];
    let a: u64 = fields[2].parse().unwrap();
    let ms: i64 = fields[3].parse().unwrap();
    let timeout = match ms {
        -1 => None,
        n if n >= 0 => Some(Duration::from_millis(n as u64)),
        _ => return Err(SessionError::Invalid("invalid timeout".into())),
    };
    let body = fields[4];
    let serialize = |v: serde_json::Value| Ok(Some(v.to_string()));
    match method {
        "start" => {
            s.start()?;
            Ok(Some(String::new()))
        }
        "close" => {
            s.close()?;
            Ok(Some(String::new()))
        }
        "is_running" => Ok(Some(s.is_running().to_string())),
        "spec_hash" => Ok(Some(s.blueprint_spec_sha256().into())),
        "spec_version" => Ok(Some(s.blueprint_spec_version().to_string())),
        "host_clock_json" => s.host_clock_json(),
        "frame_age_ns_json" => s.frame_age_ns_json(body).map(|age| Some(age.to_string())),
        "latest_snapshot_json" => s
            .latest_snapshot()?
            .map(|f| serialize(serde_json::to_value(f).unwrap()))
            .unwrap_or(Ok(None)),
        "latest_json" => s.latest_json(),
        "stats_json" => s.stats_json().map(Some),
        "wait_next_json" => s
            .wait_next(a, timeout)?
            .map(|f| serialize(serde_json::to_value(f).unwrap()))
            .unwrap_or(Ok(None)),
        "wait_snapshot_json" => s
            .wait_snapshot(a, timeout)?
            .map(|f| serialize(serde_json::to_value(f).unwrap()))
            .unwrap_or(Ok(None)),
        "poll_input_event_json" => s
            .poll_input_event(timeout)?
            .map(|e| serialize(serde_json::to_value(e).unwrap()))
            .unwrap_or(Ok(None)),
        "poll_blueprint_event_json" => s
            .poll_blueprint_event(timeout)?
            .map(|e| serialize(serde_json::to_value(e).unwrap()))
            .unwrap_or(Ok(None)),
        "poll_blueprint_event_envelope_json" => s
            .poll_blueprint_event_envelope(timeout)?
            .map(|e| serialize(serde_json::to_value(e).unwrap()))
            .unwrap_or(Ok(None)),
        "set_blueprint_json" => {
            s.set_blueprint(
                &serde_json::from_str(body).map_err(|e| SessionError::Invalid(e.to_string()))?,
            )?;
            Ok(Some(String::new()))
        }
        "clear_blueprint" => {
            s.clear_blueprint()?;
            Ok(Some(String::new()))
        }
        "publish_blueprint_state_json" => {
            s.publish_blueprint_state(
                &serde_json::from_str(body).map_err(|e| SessionError::Invalid(e.to_string()))?,
            )?;
            Ok(Some(String::new()))
        }
        "update_blueprint_values_json" => s
            .update_blueprint_values_json(body, a)
            .map(|n| Some(n.to_string())),
        "streams_status_json" => s
            .streams_status()?
            .map(|v| serialize(serde_json::to_value(v).unwrap()))
            .unwrap_or(Ok(None)),
        "send_streams_control_json" => {
            s.streams_control(
                &serde_json::from_str(body).map_err(|e| SessionError::Invalid(e.to_string()))?,
            )?;
            Ok(Some(String::new()))
        }
        "poll_media_frame" => s
            .poll_media_frame(timeout)?
            .map(|f| {
                serialize(serde_json::json!([
                    f.frame_type,
                    f.flags,
                    f.pts_ns,
                    f.duration_ns,
                    f.payload.to_vec()
                ]))
            })
            .unwrap_or(Ok(None)),
        "send_media_down_frame" => {
            let v: serde_json::Value = serde_json::from_str(body).unwrap();
            let payload: Vec<u8> = serde_json::from_value(v[4].clone()).unwrap();
            s.send_media_down_frame(MediaFrame::new(
                v[0].as_u64().unwrap() as u8,
                v[1].as_u64().unwrap() as u16,
                v[2].as_u64().unwrap(),
                v[3].as_u64().unwrap(),
                payload,
            ))?;
            Ok(Some(String::new()))
        }
        _ => Err(SessionError::Unsupported(method.into())),
    }
}
fn main() {
    let built = serde_json::from_str::<BridgeConfig>(&std::env::args().nth(1).unwrap())
        .map_err(|e| SessionError::Invalid(e.to_string()))
        .and_then(XrSession::new);
    let s = match built {
        Ok(s) => Arc::new(s),
        Err(e) => {
            println!("ERROR\t-1\t{e}");
            return;
        }
    };
    println!("READY");
    let output = Arc::new(Mutex::new(io::stdout()));
    let mut workers = vec![];
    for line in io::stdin().lock().lines() {
        let line = line.unwrap();
        let s = s.clone();
        let output = output.clone();
        workers.push(std::thread::spawn(move || {
            let fields: Vec<_> = line.splitn(5, '\t').collect();
            let result = run(&s, &fields);
            let (code, value) = match result {
                Ok(Some(v)) => (0, v),
                Ok(None) => (1, String::new()),
                Err(e) => (
                    match e {
                        SessionError::Invalid(_) => -1,
                        SessionError::Unsupported(_) => -3,
                        SessionError::QueueFull(_) => -4,
                        _ => -2,
                    },
                    e.to_string(),
                ),
            };
            let mut output = output.lock().unwrap();
            writeln!(
                output,
                "{}\t{}\t{}",
                fields[0],
                code,
                value.replace('\n', " ")
            )
            .unwrap();
            output.flush().unwrap();
        }));
    }
    s.close().unwrap();
    for worker in workers {
        worker.join().unwrap();
    }
}
