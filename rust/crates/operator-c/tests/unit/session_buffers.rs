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
