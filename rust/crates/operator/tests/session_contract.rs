use operator_xr::{BridgeConfig, XrSession};
use std::time::Duration;

#[cfg(target_os = "linux")]
#[test]
fn lifecycle_inside_tokio_releases_workers_and_validates_timeouts() {
    // No peer is simulated here; wire conformance is in tests/sdk.
    let runtime = tokio::runtime::Builder::new_current_thread()
        .build()
        .unwrap();
    let config = BridgeConfig {
        pose_port: 0,
        pose_udp_port: 0,
        telemetry_port: 0,
        discovery_port: 0,
        ..Default::default()
    };
    let session = XrSession::new(config).unwrap();
    let threads = || std::fs::read_dir("/proc/self/task").unwrap().count();
    let before = threads();
    runtime.block_on(async {
        for generation in 1..=10 {
            session.start().unwrap();
            session.start().unwrap();
            assert_eq!(session.stats().unwrap().generation, generation);
            assert!(session
                .wait_next(0, Some(Duration::ZERO))
                .unwrap()
                .is_none());
            assert!(session.wait_next(0, Some(Duration::MAX)).is_err());
            assert!(operator_xr::timeout_duration(Some(f64::MAX)).is_err());
            session.close().unwrap();
            session.close().unwrap();
            assert!(!session.is_running());
        }
    });
    // mDNS acknowledges exit immediately before its thread returns.
    for _ in 0..100 {
        if threads() <= before {
            return;
        }
        std::thread::sleep(Duration::from_millis(10));
    }
    assert!(threads() <= before, "close leaked OS threads");
}
