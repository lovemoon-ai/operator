use super::*;

const BLUEPRINT: &str = r#"{"schema":"operator.blueprint.v1","blueprint_id":"test","revision":1,"components":[{"id":"status","type":"status_lamp","bindings":{"state":"status"}}]}"#;

fn take(value: operator_bytes_t) -> String {
    if value.len == 0 {
        return String::new();
    }
    unsafe {
        String::from_utf8_unchecked(Vec::from_raw_parts(value.data, value.len, value.capacity))
    }
}

#[test]
fn c_api_reports_metadata_and_handles_clear() {
    let hash = operator_blueprint_spec_sha256();
    let hash = unsafe { str::from_utf8_unchecked(slice::from_raw_parts(hash.data, hash.len)) };
    assert_eq!(hash, operator_core::SPEC_SHA256);
    assert_eq!(
        operator_blueprint_spec_version(),
        operator_core::SPEC_VERSION
    );
    let version = operator_version();
    let version =
        unsafe { str::from_utf8_unchecked(slice::from_raw_parts(version.data, version.len)) };
    assert_eq!(version, include_str!("../../../../../VERSION").trim());

    let publisher = operator_blueprint_publisher_new();
    assert!(!publisher.is_null());
    let mut error = operator_bytes_t::empty();
    assert!(unsafe {
        operator_blueprint_set_json(publisher, BLUEPRINT.as_ptr(), BLUEPRINT.len(), &mut error)
    });
    assert_eq!(error.len, 0);
    assert!(unsafe { operator_blueprint_clear(publisher, &mut error) });
    assert_eq!(error.len, 0);
    unsafe { operator_blueprint_publisher_free(publisher) };
}

#[test]
fn c_api_rejects_null_publishers_and_initializes_outputs() {
    let mut error = operator_bytes_t::empty();
    let mut sequence = 99;
    assert!(!unsafe {
        operator_blueprint_update_values_json(
            std::ptr::null_mut(),
            std::ptr::null(),
            0,
            0,
            &mut sequence,
            &mut error,
        )
    });
    assert_eq!(sequence, 0);
    assert!(take(error).contains("null Blueprint publisher pointer"));
}

#[test]
fn optional_outputs_and_error_buffers_do_not_change_publication() {
    unsafe {
        let p = operator_blueprint_publisher_new();
        assert!(operator_blueprint_set_json(
            p,
            BLUEPRINT.as_ptr(),
            BLUEPRINT.len(),
            std::ptr::null_mut()
        ));
        let patch = br#"{"status":"active"}"#;
        assert!(operator_blueprint_update_values_json(
            p,
            patch.as_ptr(),
            patch.len(),
            0,
            std::ptr::null_mut(),
            std::ptr::null_mut()
        ));
        assert!(operator_blueprint_definition_message_json(
            p,
            std::ptr::null_mut(),
            std::ptr::null_mut()
        ));
        assert!(operator_blueprint_state_message_json(
            p,
            std::ptr::null_mut(),
            std::ptr::null_mut()
        ));
        assert!(!operator_blueprint_set_json(
            p,
            b"{".as_ptr(),
            1,
            std::ptr::null_mut()
        ));
        operator_blueprint_publisher_free(p);
        operator_blueprint_publisher_free(std::ptr::null_mut());
        operator_bytes_free(operator_bytes_t::empty());
    }
}
