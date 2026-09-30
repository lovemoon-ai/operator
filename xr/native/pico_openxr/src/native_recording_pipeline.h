#pragma once

#include "pico_openxr_defs.h"

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>

// Android-only native recording hot path used by XR_PICO_camera_image.
//
// Camera thread:
//   OpenXR raw RGBA pointer -> GLES texture -> NDK MediaCodec input Surface.
//
// Encoded packets go to every active output: the local SpatialMP4 writer
// (libspatialmp4_writer, with frame-index and synchronized-tracking metadata)
// and/or the JVM sinks of the capture session such as live push
// (libpico_rgb_bridge). The worker starts when at least one is active.
//
// The camera runs at its negotiated rate; the pipeline delivers at most
// `max_fps` of those frames (the declared ceiling) and can lower or raise the
// delivered rate and bitrate within that ceiling while it runs (set_rate), so
// a rate change never restarts camera or encoder.
// The worker never calls Godot Object/Variant APIs.  The only raw-image copy is
// a reusable fallback staging buffer for a non-RGBA/non-contiguous runtime
// layout; the normal RGBA8888 path uploads the runtime pointer directly.
class NativeRecordingPipeline {
public:
	struct Config {
		XrSession session = nullptr;
		XrCameraCaptureSessionPICO left_camera = XR_NULL_CAMERA_CAPTURE_SESSION_PICO;
		XrCameraCaptureSessionPICO right_camera = XR_NULL_CAMERA_CAPTURE_SESSION_PICO;
		bool stereo = true;
		int eye_width = 0;
		int eye_height = 0;
		// Rate the camera delivers frames at.
		int fps = 30;
		// Delivered-rate ceiling (the declared/granted rate); 0 = camera rate.
		int max_fps = 0;
		// Bitrate at the ceiling rate.
		int bitrate = 8'000'000;
		// Initial delivered rate and bitrate; 0 = the ceiling.
		int target_fps = 0;
		int target_bitrate = 0;
			std::string codec = "hevc";
			int64_t xr_time_to_godot_ns = 0;
			bool rgb_tracking_sample_metadata = true;
			bool rgb_tracking_sample_head = true;
			bool rgb_tracking_sample_hands = true;
		std::string tracking_coordinate_space = "openxr_play_space";
		XrSpace base_space = nullptr;
		XrSpace view_space = nullptr;
		XrHandTrackerEXT left_hand_tracker = XR_NULL_HAND_TRACKER_EXT;
		XrHandTrackerEXT right_hand_tracker = XR_NULL_HAND_TRACKER_EXT;

		PFN_xrAcquireCameraImagePICO acquire_camera = nullptr;
		PFN_xrGetCameraImageDataPICO get_camera_data = nullptr;
		PFN_xrReleaseCameraImagePICO release_camera = nullptr;
		PFN_xrLocateSpace locate_space = nullptr;
		PFN_xrLocateHandJointsEXT locate_hand_joints = nullptr;
	};

	struct Metrics {
		int64_t camera_left = 0;
		int64_t camera_right = 0;
		int64_t camera_dropped = 0;
		int64_t staging_copies = 0;
		int64_t encoded_frames = 0;
		int64_t encoded_packets = 0;
		// Camera frames the delivered-rate gate skipped.
		int64_t rate_gated = 0;
		// Camera frames released before upload because the gate would drop them.
		int64_t upload_skipped = 0;
		// Packets handed to the JVM output (live push) / refused by it.
		int64_t live_packets = 0;
		int64_t live_rejected = 0;
	};

	NativeRecordingPipeline() = default;
	~NativeRecordingPipeline();

	bool start(const Config &config);
	void stop();
	bool is_running() const;
	// Delivers `fps` frames per second at `bitrate` (<= 0 keeps the ceiling
	// bitrate) without restarting. False when `fps` is outside 1..ceiling or
	// no capture runs.
	bool set_rate(int fps, int bitrate);
	// The running capture's delivered-rate ceiling (0 when idle).
	int max_delivered_fps() const;
	Metrics pop_metrics();
	std::string get_last_error() const;

private:
	void camera_loop();
	void complete_startup(bool success, const std::string &error);
	void fail_runtime(const std::string &error);

	Config config_;
	std::atomic<bool> stop_requested_{ false };
	std::atomic<bool> running_{ false };
	std::thread camera_thread_;
	mutable std::mutex state_mutex_;
	std::condition_variable startup_cv_;
	bool startup_complete_ = false;
	bool startup_success_ = false;
	std::string last_error_;

	std::atomic<int64_t> metric_camera_left_{ 0 };
	std::atomic<int64_t> metric_camera_right_{ 0 };
	std::atomic<int64_t> metric_camera_dropped_{ 0 };
	std::atomic<int64_t> metric_staging_copies_{ 0 };
	std::atomic<int64_t> metric_encoded_frames_{ 0 };
	std::atomic<int64_t> metric_encoded_packets_{ 0 };
	std::atomic<int64_t> metric_rate_gated_{ 0 };
	std::atomic<int64_t> metric_upload_skipped_{ 0 };
	std::atomic<int64_t> metric_live_packets_{ 0 };
	std::atomic<int64_t> metric_live_rejected_{ 0 };

	// Live delivered rate: written by set_rate, applied on the camera thread
	// when the generation changes.
	std::atomic<int> ceiling_fps_{ 0 };
	std::atomic<int> rate_fps_{ 0 };
	std::atomic<int> rate_bitrate_{ 0 };
	std::atomic<uint32_t> rate_generation_{ 0 };
};
