use pyo3::exceptions::{PyRuntimeError, PyValueError};
use pyo3::prelude::*;
use pyo3::types::PyBytes;
use std::net::IpAddr;

use operator_xr::bridge_config::{
    default_xr_streams, validate_video_feeds, validate_xr_streams, BridgeConfig, VideoConfig,
    VideoFeedConfig,
};
use operator_xr::BlueprintPublisher;
use operator_xr::MediaFrame;
use teleop_protocol::CaptureStreamsConfig;
#[pyclass]
struct NativeBlueprintPublisher {
    publisher: BlueprintPublisher,
}

#[pymethods]
impl NativeBlueprintPublisher {
    #[new]
    fn new() -> Self {
        Self {
            publisher: BlueprintPublisher::new(),
        }
    }

    fn blueprint_spec_sha256(&self) -> &'static str {
        operator_xr::SPEC_SHA256
    }

    fn blueprint_spec_version(&self) -> u32 {
        operator_xr::SPEC_VERSION
    }

    fn set_blueprint_json(&self, payload: &str) -> PyResult<()> {
        self.publisher
            .set_blueprint_json(payload)
            .map_err(|error| PyValueError::new_err(error.to_string()))
    }

    fn clear_blueprint(&self) -> PyResult<()> {
        self.publisher
            .clear()
            .map_err(|error| PyRuntimeError::new_err(error.to_string()))
    }

    fn publish_blueprint_state_json(&self, payload: &str) -> PyResult<()> {
        self.publisher
            .publish_state_json(payload)
            .map(|_| ())
            .map_err(|error| PyValueError::new_err(error.to_string()))
    }

    fn update_blueprint_values_json(&self, payload: &str, timestamp_ns: u64) -> PyResult<u64> {
        self.publisher
            .update_values_json(payload, timestamp_ns)
            .map_err(|error| PyValueError::new_err(error.to_string()))
    }

    fn definition_message_json(&self) -> PyResult<String> {
        self.publisher
            .definition_message_json()
            .map_err(|error| PyRuntimeError::new_err(error.to_string()))
    }

    fn state_message_json(&self) -> PyResult<String> {
        self.publisher
            .state_message_json()
            .map_err(|error| PyRuntimeError::new_err(error.to_string()))
    }

    fn descriptor_message_json(&self, payload: &str) -> PyResult<String> {
        self.publisher
            .descriptor_message_json(payload)
            .map_err(|error| PyValueError::new_err(error.to_string()))
    }

    fn parse_event_message_json(&self, payload: &str) -> PyResult<String> {
        self.publisher
            .parse_event_message_json(payload)
            .map_err(|error| PyValueError::new_err(error.to_string()))
    }
}

fn session_error(error: operator_xr::SessionError) -> PyErr {
    match error {
        operator_xr::SessionError::Invalid(_) => PyValueError::new_err(error.to_string()),
        _ => PyRuntimeError::new_err(error.to_string()),
    }
}
#[pyclass]
struct NativeSession {
    inner: operator_xr::XrSession,
}
#[pymethods]
impl NativeSession {
    #[new]
    #[pyo3(signature = (
        name = "pyoperator".to_string(),
        pose_port = 63901,
        discovery_port = 63900,
        pose_udp_port = 63902,
        telemetry_port = 63903,
        discovery_unicast_targets = Vec::new(),
        streams = None,
        video_feeds_json = "[]".to_string(),
        capture_streams_json = None,
        media_up_port = 63905,
        media_down_port = 63906
    ))]
    fn new(
        name: String,
        pose_port: u16,
        discovery_port: u16,
        pose_udp_port: u16,
        telemetry_port: u16,
        discovery_unicast_targets: Vec<String>,
        streams: Option<Vec<String>>,
        video_feeds_json: String,
        capture_streams_json: Option<String>,
        media_up_port: u16,
        media_down_port: u16,
    ) -> PyResult<Self> {
        let streams = streams.unwrap_or_else(default_xr_streams);
        validate_xr_streams(&streams).map_err(|error| PyValueError::new_err(error.to_string()))?;
        let targets = discovery_unicast_targets
            .iter()
            .map(|value| {
                value.parse::<IpAddr>().map_err(|error| {
                    PyValueError::new_err(format!("invalid discovery target {value:?}: {error}"))
                })
            })
            .collect::<PyResult<Vec<_>>>()?;
        let video_feeds: Vec<VideoFeedConfig> = serde_json::from_str(&video_feeds_json)
            .map_err(|error| PyValueError::new_err(format!("invalid video_feeds_json: {error}")))?;
        validate_video_feeds(&video_feeds)
            .map_err(|error| PyValueError::new_err(error.to_string()))?;
        let config = BridgeConfig {
            name,
            pose_port,
            discovery_port,
            pose_udp_port,
            telemetry_port,
            discovery_unicast_targets: targets,
            xr_streams: streams,
            capture_streams: capture_streams_json
                .as_deref()
                .map(parse_capture_streams)
                .transpose()?,
            media_up_port,
            media_down_port,
            video: VideoConfig { feeds: video_feeds },
            ..BridgeConfig::default()
        };
        Ok(Self {
            inner: operator_xr::XrSession::new(operator_xr::BridgeConfig {
                name: config.name,
                pose_port: config.pose_port,
                discovery_port: config.discovery_port,
                pose_udp_port: config.pose_udp_port,
                telemetry_port: config.telemetry_port,
                discovery_unicast_targets: config.discovery_unicast_targets,
                streams: config.xr_streams,
                video_feeds: config.video.feeds,
                capture_streams: config.capture_streams,
                media_up_port: config.media_up_port,
                media_down_port: config.media_down_port,
            })
            .map_err(session_error)?,
        })
    }

    fn start(&self, py: Python<'_>) -> PyResult<()> {
        py.allow_threads(|| self.inner.start())
            .map_err(session_error)
    }
    fn close(&self, py: Python<'_>) -> PyResult<()> {
        py.allow_threads(|| self.inner.close())
            .map_err(session_error)
    }
    fn is_running(&self) -> bool {
        self.inner.is_running()
    }
    fn blueprint_spec_sha256(&self) -> &'static str {
        operator_xr::SPEC_SHA256
    }
    fn blueprint_spec_version(&self) -> u32 {
        operator_xr::SPEC_VERSION
    }
    fn latest_json(&self) -> PyResult<Option<String>> {
        self.inner.latest_json().map_err(session_error)
    }
    fn host_clock_json(&self) -> PyResult<Option<String>> {
        self.inner.host_clock_json().map_err(session_error)
    }
    fn latest_snapshot_json(&self) -> PyResult<Option<String>> {
        self.inner.latest_snapshot_json().map_err(session_error)
    }
    fn frame_age_ns_json(&self, payload: &str) -> PyResult<u64> {
        self.inner.frame_age_ns_json(payload).map_err(session_error)
    }
    fn stats_json(&self) -> PyResult<String> {
        self.inner.stats_json().map_err(session_error)
    }
    fn streams_status_json(&self) -> PyResult<Option<String>> {
        self.inner.streams_status_json().map_err(session_error)
    }
    fn clear_blueprint(&self) -> PyResult<()> {
        self.inner.clear_blueprint().map_err(session_error)
    }
    fn set_blueprint_json(&self, payload: &str) -> PyResult<()> {
        self.inner
            .set_blueprint_json(payload)
            .map_err(session_error)
    }
    fn publish_blueprint_state_json(&self, payload: &str) -> PyResult<()> {
        self.inner
            .publish_blueprint_state_json(payload)
            .map_err(session_error)
    }
    fn send_streams_control_json(&self, payload: &str) -> PyResult<()> {
        self.inner
            .send_streams_control_json(payload)
            .map_err(session_error)
    }
    fn update_blueprint_values_json(&self, payload: &str, timestamp_ns: u64) -> PyResult<u64> {
        self.inner
            .update_blueprint_values_json(payload, timestamp_ns)
            .map_err(session_error)
    }
    #[pyo3(signature = (after_frame_id = 0, timeout_seconds = None))]
    fn wait_next_json(
        &self,
        py: Python<'_>,
        after_frame_id: u64,
        timeout_seconds: Option<f64>,
    ) -> PyResult<Option<String>> {
        py.allow_threads(|| self.inner.wait_next_json(after_frame_id, timeout_seconds))
            .map_err(session_error)
    }
    #[pyo3(signature = (timeout_seconds = None))]
    fn poll_blueprint_event_json(
        &self,
        py: Python<'_>,
        timeout_seconds: Option<f64>,
    ) -> PyResult<Option<String>> {
        py.allow_threads(|| self.inner.poll_blueprint_event_json(timeout_seconds))
            .map_err(session_error)
    }
    #[pyo3(signature = (timeout_seconds = None))]
    fn poll_media_frame<'py>(
        &self,
        py: Python<'py>,
        timeout_seconds: Option<f64>,
    ) -> PyResult<Option<(u8, u16, u64, u64, Bound<'py, PyBytes>)>> {
        let timeout = operator_xr::timeout_duration(timeout_seconds).map_err(session_error)?;
        let frame = py
            .allow_threads(|| self.inner.poll_media_frame(timeout))
            .map_err(session_error)?;
        Ok(frame.map(|f| {
            (
                f.frame_type,
                f.flags,
                f.pts_ns,
                f.duration_ns,
                PyBytes::new(py, &f.payload),
            )
        }))
    }
    #[pyo3(signature = (timeout_seconds = None))]
    fn poll_input_event_json(
        &self,
        py: Python<'_>,
        timeout_seconds: Option<f64>,
    ) -> PyResult<Option<String>> {
        py.allow_threads(|| self.inner.poll_input_event_json(timeout_seconds))
            .map_err(session_error)
    }
    #[pyo3(signature = (after_sequence = 0, timeout_seconds = None))]
    fn wait_snapshot_json(
        &self,
        py: Python<'_>,
        after_sequence: u64,
        timeout_seconds: Option<f64>,
    ) -> PyResult<Option<String>> {
        let timeout = operator_xr::timeout_duration(timeout_seconds).map_err(session_error)?;
        let frame = py
            .allow_threads(|| self.inner.wait_snapshot(after_sequence, timeout))
            .map_err(session_error)?;
        frame
            .map(|f| serde_json::to_string(&f).map_err(|e| PyRuntimeError::new_err(e.to_string())))
            .transpose()
    }
    #[pyo3(signature = (timeout_seconds = None))]
    fn poll_blueprint_event_envelope_json(
        &self,
        py: Python<'_>,
        timeout_seconds: Option<f64>,
    ) -> PyResult<Option<String>> {
        let timeout = operator_xr::timeout_duration(timeout_seconds).map_err(session_error)?;
        let event = py
            .allow_threads(|| self.inner.poll_blueprint_event_envelope(timeout))
            .map_err(session_error)?;
        event
            .map(|e| serde_json::to_string(&e).map_err(|e| PyRuntimeError::new_err(e.to_string())))
            .transpose()
    }
    fn send_media_down_frame(
        &self,
        py: Python<'_>,
        frame_type: u8,
        flags: u16,
        pts_ns: u64,
        duration_ns: u64,
        payload: &[u8],
    ) -> PyResult<()> {
        let frame = MediaFrame::new(frame_type, flags, pts_ns, duration_ns, payload.to_vec());
        py.allow_threads(|| self.inner.send_media_down_frame(frame))
            .map_err(session_error)
    }
}
fn parse_capture_streams(payload: &str) -> PyResult<CaptureStreamsConfig> {
    let capture_streams: CaptureStreamsConfig = serde_json::from_str(payload)
        .map_err(|error| PyValueError::new_err(format!("invalid capture_streams_json: {error}")))?;
    capture_streams
        .validate()
        .map_err(|error| PyValueError::new_err(format!("invalid capture_streams: {error}")))?;
    Ok(capture_streams)
}

#[pymodule]
fn _native(module: &Bound<'_, PyModule>) -> PyResult<()> {
    module.add_class::<NativeBlueprintPublisher>()?;
    module.add_class::<NativeSession>()?;
    module.add("BLUEPRINT_SPEC_SHA256", operator_xr::SPEC_SHA256)?;
    module.add("BLUEPRINT_SPEC_VERSION", operator_xr::SPEC_VERSION)?;
    module.add(
        "XR_STATE_SCHEMA_VERSION",
        teleop_protocol::XR_STATE_SCHEMA_VERSION,
    )?;
    Ok(())
}
