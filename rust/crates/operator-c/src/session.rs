//! Session ABI: handles are shared-read safe until free; returned buffers own
//! their storage. Free requires exclusive ownership, close does not.
use super::{initialize_bytes, input, operator_bytes_t, panic_message};
use operator_core::{BridgeConfig, MediaFrame, SessionError, XrSession};
use std::panic::{catch_unwind, AssertUnwindSafe};

#[allow(non_camel_case_types)]
pub struct operator_session_t(XrSession);
// 0 success; 1 empty/timeout/stopped; negatives are errors.
fn code(error: &SessionError) -> i32 {
    match error {
        SessionError::Invalid(_) => -1,
        SessionError::Runtime(_) => -2,
        SessionError::Unsupported(_) => -3,
        SessionError::QueueFull(_) => -4,
    }
}
unsafe fn session<'a>(p: *const operator_session_t) -> Result<&'a XrSession, SessionError> {
    p.as_ref()
        .map(|s| &s.0)
        .ok_or_else(|| SessionError::Invalid("null session".into()))
}
unsafe fn result<F>(out: *mut operator_bytes_t, error: *mut operator_bytes_t, f: F) -> i32
where
    F: FnOnce() -> Result<Option<String>, SessionError>,
{
    initialize_bytes(out);
    initialize_bytes(error);
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(value)) => match value {
            Some(value) => {
                if let Some(out) = out.as_mut() {
                    *out = operator_bytes_t::from_string(value);
                }
                0
            }
            None => 1,
        },
        Ok(Err(e)) => {
            if let Some(out) = error.as_mut() {
                *out = operator_bytes_t::from_string(e.to_string());
            }
            code(&e)
        }
        Err(panic) => {
            if let Some(out) = error.as_mut() {
                *out = operator_bytes_t::from_string(panic_message(panic));
            }
            -2
        }
    }
}
fn timeout(ms: i64) -> Result<Option<std::time::Duration>, SessionError> {
    match ms {
        -1 => Ok(None),
        n if n >= 0 => Ok(Some(std::time::Duration::from_millis(n as u64))),
        _ => Err(SessionError::Invalid(
            "timeout_ms must be -1 (infinite) or non-negative".into(),
        )),
    }
}
fn json<T: serde::Serialize>(value: &T) -> Result<String, SessionError> {
    serde_json::to_string(value).map_err(|e| SessionError::Runtime(e.to_string()))
}

/// # Safety
/// All non-null pointers must be valid for their documented size; output/error
/// storage must be distinct and empty. On success the caller owns `*out`.
#[no_mangle]
pub unsafe extern "C" fn operator_session_new(
    data: *const u8,
    len: usize,
    out: *mut *mut operator_session_t,
    error: *mut operator_bytes_t,
) -> i32 {
    if !out.is_null() {
        *out = std::ptr::null_mut();
    }
    result(std::ptr::null_mut(), error, || {
        if out.is_null() {
            return Err(SessionError::Invalid("null output handle".into()));
        }
        let data = input(data, len).map_err(SessionError::Invalid)?;
        let config: BridgeConfig =
            serde_json::from_str(data).map_err(|e| SessionError::Invalid(e.to_string()))?;
        *out = Box::into_raw(Box::new(operator_session_t(XrSession::new(config)?)));
        Ok(Some(String::new()))
    })
}
/// # Safety
/// Exclusive ownership of a live handle, or null. No concurrent call/free.
#[no_mangle]
pub unsafe extern "C" fn operator_session_free(p: *mut operator_session_t) {
    if !p.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| drop(Box::from_raw(p))));
    }
}
macro_rules! action {
    ($name:ident, $method:ident) => {
        /// # Safety
        /// Live handle and empty writable error buffer; handle must outlive call.
        #[no_mangle]
        pub unsafe extern "C" fn $name(
            p: *const operator_session_t,
            error: *mut operator_bytes_t,
        ) -> i32 {
            result(std::ptr::null_mut(), error, || {
                session(p)?.$method()?;
                Ok(Some(String::new()))
            })
        }
    };
}
action!(operator_session_start, start);
action!(operator_session_close, close);
action!(operator_session_clear_blueprint, clear_blueprint);
macro_rules! read {
    ($name:ident, $method:ident) => {
        /// # Safety
        /// Live handle; distinct empty output/error buffers, valid until return.
        #[no_mangle]
        pub unsafe extern "C" fn $name(
            p: *const operator_session_t,
            out: *mut operator_bytes_t,
            error: *mut operator_bytes_t,
        ) -> i32 {
            result(out, error, || session(p)?.$method())
        }
    };
}
read!(operator_session_latest_json, latest_json);
read!(operator_session_streams_status_json, streams_status_json);
/// # Safety
/// Live handle and distinct empty writable buffers.
#[no_mangle]
pub unsafe extern "C" fn operator_session_stats_json(
    p: *const operator_session_t,
    out: *mut operator_bytes_t,
    error: *mut operator_bytes_t,
) -> i32 {
    result(out, error, || session(p)?.stats_json().map(Some))
}
/// # Safety
/// Live handle and distinct empty writable buffers. Concurrent close is allowed.
#[no_mangle]
pub unsafe extern "C" fn operator_session_wait_next_json(
    p: *const operator_session_t,
    after: u64,
    timeout_ms: i64,
    out: *mut operator_bytes_t,
    error: *mut operator_bytes_t,
) -> i32 {
    result(out, error, || {
        session(p)?
            .wait_next(after, timeout(timeout_ms)?)?
            .map(|f| json(f.as_ref()))
            .transpose()
    })
}
/// # Safety
/// Live handle and distinct empty writable buffers. Cursor is host receive_sequence.
#[no_mangle]
pub unsafe extern "C" fn operator_session_wait_snapshot_json(
    p: *const operator_session_t,
    after: u64,
    timeout_ms: i64,
    out: *mut operator_bytes_t,
    error: *mut operator_bytes_t,
) -> i32 {
    result(out, error, || {
        session(p)?
            .wait_snapshot(after, timeout(timeout_ms)?)?
            .map(|f| json(&f))
            .transpose()
    })
}
macro_rules! poll {
    ($name:ident, $method:ident) => {
        /// # Safety
        /// Live handle and distinct empty writable buffers. Concurrent close is allowed.
        #[no_mangle]
        pub unsafe extern "C" fn $name(
            p: *const operator_session_t,
            timeout_ms: i64,
            out: *mut operator_bytes_t,
            error: *mut operator_bytes_t,
        ) -> i32 {
            result(out, error, || {
                session(p)?
                    .$method(timeout(timeout_ms)?)?
                    .map(|e| json(&e))
                    .transpose()
            })
        }
    };
}
poll!(
    operator_session_poll_blueprint_event_json,
    poll_blueprint_event
);
poll!(operator_session_poll_input_event_json, poll_input_event);
macro_rules! write {
    ($name:ident, $method:ident) => {
        /// # Safety
        /// Live handle, readable UTF-8 payload of len bytes, empty writable error.
        #[no_mangle]
        pub unsafe extern "C" fn $name(
            p: *const operator_session_t,
            data: *const u8,
            len: usize,
            error: *mut operator_bytes_t,
        ) -> i32 {
            result(std::ptr::null_mut(), error, || {
                session(p)?.$method(input(data, len).map_err(SessionError::Invalid)?)?;
                Ok(Some(String::new()))
            })
        }
    };
}
write!(operator_session_set_blueprint_json, set_blueprint_json);
write!(
    operator_session_publish_blueprint_state_json,
    publish_blueprint_state_json
);
write!(
    operator_session_streams_control_json,
    send_streams_control_json
);
/// # Safety
/// Live handle, readable UTF-8 payload; distinct writable sequence/error buffers.
#[no_mangle]
pub unsafe extern "C" fn operator_session_update_blueprint_values_json(
    p: *const operator_session_t,
    data: *const u8,
    len: usize,
    timestamp_ns: u64,
    sequence: *mut u64,
    error: *mut operator_bytes_t,
) -> i32 {
    result(std::ptr::null_mut(), error, || {
        if sequence.is_null() {
            return Err(SessionError::Invalid("null sequence output".into()));
        }
        *sequence = session(p)?.update_blueprint_values_json(
            input(data, len).map_err(SessionError::Invalid)?,
            timestamp_ns,
        )?;
        Ok(Some(String::new()))
    })
}
#[repr(C)]
pub struct operator_media_frame_t {
    pub frame_type: u8,
    pub flags: u16,
    pub pts_ns: u64,
    pub duration_ns: u64,
    pub payload: operator_bytes_t,
}
/// # Safety
/// Live handle; distinct writable frame/error outputs. Free payload with operator_bytes_free.
#[no_mangle]
pub unsafe extern "C" fn operator_session_poll_media(
    p: *const operator_session_t,
    timeout_ms: i64,
    out: *mut operator_media_frame_t,
    error: *mut operator_bytes_t,
) -> i32 {
    if let Some(out) = out.as_mut() {
        *out = operator_media_frame_t {
            frame_type: 0,
            flags: 0,
            pts_ns: 0,
            duration_ns: 0,
            payload: operator_bytes_t::empty(),
        };
    }
    result(std::ptr::null_mut(), error, || {
        let out = out
            .as_mut()
            .ok_or_else(|| SessionError::Invalid("null media output".into()))?;
        let Some(frame) = session(p)?.poll_media_frame(timeout(timeout_ms)?)? else {
            return Ok(None);
        };
        let mut payload = frame.payload.to_vec();
        out.frame_type = frame.frame_type;
        out.flags = frame.flags;
        out.pts_ns = frame.pts_ns;
        out.duration_ns = frame.duration_ns;
        out.payload = operator_bytes_t {
            data: payload.as_mut_ptr(),
            len: payload.len(),
            capacity: payload.capacity(),
        };
        std::mem::forget(payload);
        Ok(Some(String::new()))
    })
}
/// # Safety
/// Live handle; readable payload until return, empty writable error buffer.
#[no_mangle]
pub unsafe extern "C" fn operator_session_send_media(
    p: *const operator_session_t,
    frame_type: u8,
    flags: u16,
    pts_ns: u64,
    duration_ns: u64,
    data: *const u8,
    len: usize,
    error: *mut operator_bytes_t,
) -> i32 {
    result(std::ptr::null_mut(), error, || {
        if len > 32 * 1024 * 1024 {
            return Err(SessionError::Invalid("media payload exceeds 32 MiB".into()));
        }
        if len > 0 && data.is_null() {
            return Err(SessionError::Invalid("null media payload".into()));
        }
        let payload = if len == 0 {
            vec![]
        } else {
            std::slice::from_raw_parts(data, len).to_vec()
        };
        session(p)?.send_media_down_frame(MediaFrame::new(
            frame_type,
            flags,
            pts_ns,
            duration_ns,
            payload,
        ))?;
        Ok(Some(String::new()))
    })
}

poll!(
    operator_session_poll_blueprint_event_envelope_json,
    poll_blueprint_event_envelope
);

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn abi_owns_buffers_and_rejects_invalid_arguments() {
        unsafe {
            let mut error = operator_bytes_t::empty();
            let mut out = operator_bytes_t::empty();
            assert_eq!(operator_session_start(std::ptr::null(), &mut error), -1);
            crate::operator_bytes_free(std::mem::replace(&mut error, operator_bytes_t::empty()));
            let mut handle = std::ptr::null_mut();
            assert_eq!(
                operator_session_new(b"{}".as_ptr(), 2, &mut handle, &mut error),
                0
            );
            assert_eq!(
                operator_session_wait_next_json(handle, 0, -2, &mut out, &mut error),
                -1
            );
            crate::operator_bytes_free(std::mem::replace(&mut error, operator_bytes_t::empty()));
            assert_eq!(operator_session_stats_json(handle, &mut out, &mut error), 0);
            operator_session_free(handle);
            // This storage belongs to the caller, not to the session.
            let text = std::str::from_utf8(std::slice::from_raw_parts(out.data, out.len)).unwrap();
            assert!(text.contains("\"running\":false"));
            crate::operator_bytes_free(out);
            operator_session_free(std::ptr::null_mut());
        }
    }
}

/// # Safety
/// Live handle and distinct writable running/error outputs.
#[no_mangle]
pub unsafe extern "C" fn operator_session_is_running(p: *const operator_session_t, running: *mut bool, error: *mut operator_bytes_t) -> i32 {
    result(std::ptr::null_mut(), error, || {
        let out = running.as_mut().ok_or_else(|| SessionError::Invalid("null running output".into()))?;
        *out = session(p)?.is_running(); Ok(Some(String::new()))
    })
}
