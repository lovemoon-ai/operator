//! C ABI error output initialization and exception containment, without UB.
use super::*;
use std::ptr::{null, null_mut};
unsafe fn discard(v: &mut operator_bytes_t) {
    crate::operator_bytes_free(std::mem::replace(v, operator_bytes_t::empty()));
}
#[test]
fn every_session_abi_family_rejects_invalid_handles_and_arguments() {
    unsafe {
        let mut e = operator_bytes_t::empty();
        let mut out = operator_bytes_t::empty();
        for f in [
            operator_session_start,
            operator_session_close,
            operator_session_clear_blueprint,
        ] {
            assert_eq!(f(null(), &mut e), -1);
            discard(&mut e);
        }
        for f in [
            operator_session_latest_json,
            operator_session_latest_snapshot_json,
            operator_session_host_clock_json,
            operator_session_stats_json,
            operator_session_streams_status_json,
        ] {
            assert_eq!(f(null(), &mut out, &mut e), -1);
            assert_eq!(out.len, 0);
            discard(&mut e);
        }
        for f in [
            operator_session_wait_next_json,
            operator_session_wait_snapshot_json,
        ] {
            assert_eq!(f(null(), 0, 0, &mut out, &mut e), -1);
            discard(&mut e);
        }
        for f in [
            operator_session_poll_input_event_json,
            operator_session_poll_blueprint_event_json,
            operator_session_poll_blueprint_event_envelope_json,
        ] {
            assert_eq!(f(null(), 0, &mut out, &mut e), -1);
            discard(&mut e);
        }
        for f in [
            operator_session_set_blueprint_json,
            operator_session_publish_blueprint_state_json,
            operator_session_streams_control_json,
        ] {
            assert_eq!(f(null(), null(), 0, &mut e), -1);
            discard(&mut e);
        }
        let mut handle = null_mut();
        assert_eq!(
            operator_session_new(b"{}".as_ptr(), 2, null_mut(), &mut e),
            -1
        );
        discard(&mut e);
        for (data, len) in [
            (null(), 1),
            (b"\xff".as_ptr(), 1),
            (b"{".as_ptr(), 1),
            (null(), 0),
        ] {
            assert_eq!(operator_session_new(data, len, &mut handle, &mut e), -1);
            assert!(handle.is_null());
            discard(&mut e);
        }
        assert_eq!(
            operator_session_new(b"{}".as_ptr(), 2, &mut handle, &mut e),
            0
        );
        let mut age = 99;
        for (data, len, output) in [
            (null(), 1, &mut age as *mut u64),
            (b"\xff".as_ptr(), 1, &mut age as *mut u64),
            (b"{}".as_ptr(), 2, null_mut()),
            (b"{}".as_ptr(), 2, &mut age as *mut u64),
        ] {
            age = 99;
            assert_eq!(
                operator_session_frame_age_ns_json(handle, data, len, output, &mut e),
                -1
            );
            if !output.is_null() {
                assert_eq!(age, 0);
            }
            discard(&mut e);
        }
        assert_eq!(
            operator_session_frame_age_ns_json(null(), b"{}".as_ptr(), 2, &mut age, &mut e),
            -1
        );
        assert_eq!(age, 0);
        discard(&mut e);
        let mut running = true;
        assert_eq!(operator_session_is_running(handle, &mut running, &mut e), 0);
        assert!(!running);
        assert_eq!(operator_session_is_running(handle, null_mut(), &mut e), -1);
        discard(&mut e);
        running = true;
        assert_eq!(
            operator_session_is_running(null(), &mut running, &mut e),
            -1
        );
        assert!(!running);
        discard(&mut e);
        for f in [
            operator_session_set_blueprint_json,
            operator_session_publish_blueprint_state_json,
            operator_session_streams_control_json,
        ] {
            for (data, len) in [
                (null(), 1),
                (b"\xff".as_ptr(), 1),
                (b"{".as_ptr(), 1),
                (null(), 0),
            ] {
                assert_eq!(f(handle, data, len, &mut e), -1);
                discard(&mut e);
            }
        }
        let mut seq = 99;
        assert_eq!(
            operator_session_update_blueprint_values_json(
                handle,
                b"{}".as_ptr(),
                2,
                0,
                null_mut(),
                &mut e
            ),
            -1
        );
        discard(&mut e);
        assert_eq!(
            operator_session_update_blueprint_values_json(
                null(),
                b"{}".as_ptr(),
                2,
                0,
                &mut seq,
                &mut e
            ),
            -1
        );
        discard(&mut e);
        assert_eq!(seq, 0);
        assert_eq!(
            operator_session_poll_media(handle, 0, null_mut(), &mut e),
            -1
        );
        discard(&mut e);
        for len in [1, 32 * 1024 * 1024 + 1] {
            assert_eq!(
                operator_session_send_media(handle, 1, 0, 0, 0, null(), len, &mut e),
                -1
            );
            discard(&mut e);
        }
        assert_eq!(
            operator_session_send_media(handle, 1, 0, 0, 0, null(), 0, &mut e),
            -2
        );
        discard(&mut e);
        // Optional error/output pointers may be omitted; no allocation escapes.
        assert_eq!(
            operator_session_stats_json(handle, null_mut(), null_mut()),
            0
        );
        assert_eq!(operator_session_start(null(), null_mut()), -1);
        operator_session_free(handle);
    }
}
#[test]
fn panics_and_all_error_variants_remain_inside_the_abi() {
    unsafe {
        for (error, expected) in [
            (SessionError::Invalid("bad".into()), -1),
            (SessionError::Runtime("failed".into()), -2),
            (SessionError::Unsupported("old peer".into()), -3),
            (SessionError::QueueFull("backpressure".into()), -4),
        ] {
            let mut e = operator_bytes_t::empty();
            assert_eq!(result(null_mut(), &mut e, || Err(error)), expected);
            assert!(e.len > 0);
            discard(&mut e);
        }
        for payload in [
            Box::new("panic") as Box<dyn std::any::Any + Send>,
            Box::new(String::from("owned panic")),
            Box::new(42),
        ] {
            let mut e = operator_bytes_t::empty();
            assert_eq!(
                result(null_mut(), &mut e, || std::panic::resume_unwind(payload)),
                -2
            );
            assert!(e.len > 0);
            discard(&mut e);
        }
        assert_eq!(result(null_mut(), null_mut(), || panic!("contained")), -2);
    }
}
