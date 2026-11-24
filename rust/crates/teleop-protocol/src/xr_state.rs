//! Atomic XR device-state snapshots.
//!
//! A snapshot is sampled by the headset during one render tick and transported
//! as one wire message.  Consumers must replace the complete frame; fields are
//! never merged across frames.  Sub-samples retain their own timestamps because
//! hands, body tracking, and external trackers can update more slowly than the
//! headset pose.

use std::collections::HashMap;

use serde::{Deserialize, Serialize};

pub const XR_STATE_SCHEMA_VERSION: u16 = 1;
/// Hello capability of a headset that sends [`XrStateFrame::ui_capture`] in
/// every `xr_state` frame.
pub const XR_STATE_UI_CAPTURE_CAPABILITY: &str = "xr_state_ui_capture_v1";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct XrStateFrame {
    pub schema_version: u16,
    pub frame_id: u64,
    /// Headset monotonic timestamp captured once at the start of the sample.
    pub timestamp_ns: u64,
    #[serde(default = "default_coordinate_space")]
    pub coordinate_space: String,
    #[serde(default)]
    pub head: Option<TrackedPose>,
    #[serde(default)]
    pub controllers: ControllerPair,
    #[serde(default)]
    pub hands: HandPair,
    #[serde(default)]
    pub body: Option<BodyState>,
    #[serde(default)]
    pub motion_trackers: Vec<MotionTrackerState>,
    /// Which hands the headset's own UI is currently using (palm menu,
    /// fingertip near a menu button). Always sent by headsets advertising
    /// [`XR_STATE_UI_CAPTURE_CAPABILITY`]; `None` from older headsets means
    /// unknown, not "not captured".
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ui_capture: Option<UiCapture>,
}

/// Per-hand UI occupancy reported by the headset. Facts only: whether to
/// freeze arm following or trim recordings is the host's decision.
#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct UiCapture {
    #[serde(default)]
    pub left: UiCaptureSide,
    #[serde(default)]
    pub right: UiCaptureSide,
}

#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct UiCaptureSide {
    /// The headset UI is using this hand in this frame.
    #[serde(default)]
    pub active: bool,
    /// Start of the current capture in headset `godot_ticks_ns`, the same
    /// domain as [`XrStateFrame::timestamp_ns`] and Blueprint event
    /// timestamps. 0 when never active.
    #[serde(default)]
    pub since_ns: u64,
}

impl Default for XrStateFrame {
    fn default() -> Self {
        Self {
            schema_version: XR_STATE_SCHEMA_VERSION,
            frame_id: 0,
            timestamp_ns: 0,
            coordinate_space: default_coordinate_space(),
            head: None,
            controllers: ControllerPair::default(),
            hands: HandPair::default(),
            body: None,
            motion_trackers: Vec::new(),
            ui_capture: None,
        }
    }
}

fn default_coordinate_space() -> String {
    "openxr_stage".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct TrackedPose {
    #[serde(default)]
    pub valid: bool,
    #[serde(default)]
    pub sample_timestamp_ns: u64,
    #[serde(default)]
    pub position: [f64; 3],
    /// Quaternion in `[x, y, z, w]` order.
    #[serde(default = "identity_rotation")]
    pub rotation: [f64; 4],
    #[serde(default)]
    pub linear_velocity: Option<[f64; 3]>,
    #[serde(default)]
    pub angular_velocity: Option<[f64; 3]>,
    #[serde(default)]
    pub confidence: Option<f64>,
}

impl Default for TrackedPose {
    fn default() -> Self {
        Self {
            valid: false,
            sample_timestamp_ns: 0,
            position: [0.0; 3],
            rotation: identity_rotation(),
            linear_velocity: None,
            angular_velocity: None,
            confidence: None,
        }
    }
}

fn identity_rotation() -> [f64; 4] {
    [0.0, 0.0, 0.0, 1.0]
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
pub struct ControllerPair {
    #[serde(default)]
    pub left: Option<ControllerState>,
    #[serde(default)]
    pub right: Option<ControllerState>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
pub struct ControllerState {
    #[serde(default)]
    pub pose: TrackedPose,
    #[serde(default)]
    pub input: ControllerInput,
    #[serde(default)]
    pub interaction_profile: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
pub struct ControllerInput {
    #[serde(default)]
    pub sample_timestamp_ns: u64,
    /// OpenXR action name to its normalized scalar value. Vector actions use
    /// `<name>_x` and `<name>_y` keys.
    #[serde(default)]
    pub values: HashMap<String, f64>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
pub struct HandPair {
    #[serde(default)]
    pub left: Option<HandState>,
    #[serde(default)]
    pub right: Option<HandState>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
pub struct HandState {
    #[serde(default)]
    pub active: bool,
    #[serde(default)]
    pub sample_timestamp_ns: u64,
    #[serde(default)]
    pub joints: Vec<TrackedJoint>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct TrackedJoint {
    pub joint: u16,
    #[serde(default)]
    pub flags: u64,
    #[serde(default)]
    pub tracked: bool,
    #[serde(default)]
    pub radius_m: f64,
    #[serde(default)]
    pub pose: TrackedPose,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
pub struct BodyState {
    #[serde(default)]
    pub active: bool,
    #[serde(default)]
    pub sample_timestamp_ns: u64,
    #[serde(default)]
    pub joint_set: String,
    #[serde(default)]
    pub body_flags: u64,
    #[serde(default)]
    pub joints: Vec<TrackedJoint>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct MotionTrackerState {
    pub id: String,
    #[serde(default)]
    pub tracker_index: u16,
    #[serde(default)]
    pub pose: TrackedPose,
    #[serde(default)]
    pub battery_level: Option<f64>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn state_frame_json_round_trip_preserves_atomic_identity() {
        let frame = XrStateFrame {
            frame_id: 42,
            timestamp_ns: 1_000,
            head: Some(TrackedPose {
                valid: true,
                sample_timestamp_ns: 999,
                position: [1.0, 2.0, 3.0],
                ..TrackedPose::default()
            }),
            ..XrStateFrame::default()
        };

        let json = serde_json::to_vec(&frame).unwrap();
        let decoded: XrStateFrame = serde_json::from_slice(&json).unwrap();

        assert_eq!(decoded, frame);
        assert_eq!(decoded.frame_id, 42);
        assert_eq!(decoded.head.unwrap().sample_timestamp_ns, 999);
    }

    #[test]
    fn ui_capture_round_trips_and_is_absent_for_old_headsets() {
        let wire = serde_json::json!({
            "schema_version": 1, "frame_id": 7, "timestamp_ns": 500,
            "ui_capture": {"left": {"active": true, "since_ns": 123},
                           "right": {"active": false, "since_ns": 0}},
        });
        let frame: XrStateFrame = serde_json::from_value(wire.clone()).unwrap();
        let capture = frame.ui_capture.clone().unwrap();
        assert!(capture.left.active && capture.left.since_ns == 123);
        assert!(!capture.right.active && capture.right.since_ns == 0);
        let encoded = serde_json::to_value(&frame).unwrap();
        assert_eq!(encoded["ui_capture"], wire["ui_capture"]);
        assert_eq!(
            serde_json::from_value::<XrStateFrame>(encoded).unwrap(),
            frame
        );

        // Old APK: no field means unknown, and it is not invented on re-encode.
        let old: XrStateFrame = serde_json::from_value(
            serde_json::json!({"schema_version": 1, "frame_id": 8, "timestamp_ns": 600}),
        )
        .unwrap();
        assert_eq!(old.ui_capture, None);
        assert!(serde_json::to_value(&old)
            .unwrap()
            .get("ui_capture")
            .is_none());

        // Partial sides default rather than failing the whole frame.
        let partial: XrStateFrame = serde_json::from_value(serde_json::json!({
            "schema_version": 1, "frame_id": 9, "timestamp_ns": 700,
            "ui_capture": {"right": {"active": true}},
        }))
        .unwrap();
        assert_eq!(
            partial.ui_capture,
            Some(UiCapture {
                left: UiCaptureSide::default(),
                right: UiCaptureSide {
                    active: true,
                    since_ns: 0
                },
            })
        );
    }
}
