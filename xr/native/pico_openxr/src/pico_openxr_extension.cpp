#include "pico_openxr_extension.h"

#include <chrono>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <algorithm>
#include <cstring>
#include <cmath>
#include <limits>
#include <thread>
#include <vector>

#if defined(__ANDROID__)
#include <android/log.h>
#include <sys/system_properties.h>
#define PROBE_LOG(...) __android_log_print(ANDROID_LOG_INFO, "Operator-PROBE", __VA_ARGS__)
#define PICO_BOUNDARY_LOG(...) __android_log_print(ANDROID_LOG_WARN, "Operator-PicoBoundary", __VA_ARGS__)
#define PICO_BODY_LOG(...) __android_log_print(ANDROID_LOG_INFO, "Operator-PicoBody", __VA_ARGS__)
#else
#include <cstdio>
#define PROBE_LOG(...) do { fprintf(stderr, "[Operator-PROBE] "); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); } while (0)
#define PICO_BOUNDARY_LOG(...) do { fprintf(stderr, "[Operator-PicoBoundary] "); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); } while (0)
#define PICO_BODY_LOG(...) do { fprintf(stderr, "[Operator-PicoBody] "); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); } while (0)
#endif

using namespace godot;

namespace {

// Core OpenXR enumeration ABI, kept local to this diagnostic (no poses).
struct RuntimeExtensionProperty {
	XrStructureType type = 2; // XR_TYPE_EXTENSION_PROPERTIES
	void *next = nullptr;
	char name[128] = {};
	uint32_t version = 0;
};

void log_runtime_tracking_extensions(const Ref<OpenXRAPIExtension> &api) {
	if (api.is_null()) {
		return;
	}
	using EnumerateExtensions = XrResult (*)(const char *, uint32_t, uint32_t *, RuntimeExtensionProperty *);
	const auto enumerate = reinterpret_cast<EnumerateExtensions>(api->get_instance_proc_addr("xrEnumerateInstanceExtensionProperties"));
	if (!enumerate) {
		return;
	}
	uint32_t count = 0;
	XrResult result = enumerate(nullptr, 0, &count, nullptr);
	if (XR_FAILED(result) || count == 0 || count > 4096) {
		PICO_BODY_LOG("runtime_extension_enumeration result=%d count=%u", result, count);
		return;
	}
	std::vector<RuntimeExtensionProperty> properties(count);
	result = enumerate(nullptr, count, &count, properties.data());
	if (XR_FAILED(result)) {
		PICO_BODY_LOG("runtime_extension_enumeration result=%d", result);
		return;
	}
	String names;
	for (const auto &property : properties) {
		const String name(property.name);
		if (name.begins_with("XR_BD_") || name.begins_with("XR_PICO_") || name.contains("body_tracking")) {
			names += name + String(" ");
		}
	}
	PICO_BODY_LOG("runtime_advertised_extensions count=%u tracking_vendor=[%s]", count, names.utf8().get_data());
}

bool dict_bool(const Dictionary &dict, const String &key, bool fallback = false) {
	return dict.has(key) ? bool(dict[key]) : fallback;
}

float dict_float(const Dictionary &dict, const String &key, float fallback = 0.0f) {
	return dict.has(key) ? float(dict[key]) : fallback;
}

int64_t tracker_id_to_variant(XrMotionTrackerIdPICO tracker_id) {
	return static_cast<int64_t>(tracker_id);
}

Quaternion quaternion_from_xr(const XrQuaternionf &value) {
	const double length_sq =
			double(value.x) * double(value.x) +
			double(value.y) * double(value.y) +
			double(value.z) * double(value.z) +
			double(value.w) * double(value.w);
	if (!std::isfinite(length_sq) || length_sq <= 1e-8) {
		return Quaternion(0.0, 0.0, 0.0, 1.0);
	}
	const double inv_length = 1.0 / std::sqrt(length_sq);
	return Quaternion(
			real_t(double(value.x) * inv_length),
			real_t(double(value.y) * inv_length),
			real_t(double(value.z) * inv_length),
			real_t(double(value.w) * inv_length));
}

template <typename T>
bool contains_value(const std::vector<T> &values, T target) {
	return std::find(values.begin(), values.end(), target) != values.end();
}

int camera_fps_to_int(XrCameraImageFpsPICO fps) {
	return fps == XR_CAMERA_IMAGE_FPS_60_PICO ? 60 : 30;
}

} // namespace

PicoOpenXRExtension::PicoOpenXRExtension() :
		OpenXRExtensionWrapperExtension() {
	request_extensions[XR_EXT_FUTURE_EXTENSION_NAME] = &future_ext;
	request_extensions[XR_PICO_CAMERA_IMAGE_EXTENSION_NAME] = &camera_image_ext;
	request_extensions[XR_PICO_MOTION_TRACKING_EXTENSION_NAME] = &motion_tracking_ext;
	request_extensions[XR_PICO_BODY_TRACKING2_EXTENSION_NAME] = &pico_body_tracking2_ext;
	request_extensions[XR_BD_BODY_TRACKING_EXTENSION_NAME] = &bd_body_tracking_ext;
	request_extensions[XR_EXT_HAND_TRACKING_EXTENSION_NAME] = &hand_tracking_ext;
	request_extensions[XR_PICO_VIRTUAL_BOUNDARY_EXTENSION_NAME] = &virtual_boundary_ext;
}

PicoOpenXRExtension::~PicoOpenXRExtension() {
	stop_tracker_calibration_monitor();
	stop_camera_image_capture();
	destroy_hand_trackers();
	destroy_body_tracker();
}

void PicoOpenXRExtension::_bind_methods() {
	ClassDB::bind_method(D_METHOD("get_status"), &PicoOpenXRExtension::get_status);
	ClassDB::bind_method(D_METHOD("get_os_version"), &PicoOpenXRExtension::get_os_version);
	ClassDB::bind_method(D_METHOD("get_external_camera_info"), &PicoOpenXRExtension::get_external_camera_info);
	ClassDB::bind_method(D_METHOD("get_camera_image_capabilities"), &PicoOpenXRExtension::get_camera_image_capabilities);
	ClassDB::bind_method(D_METHOD("start_camera_image_capture", "stereo", "width", "height", "fps"), &PicoOpenXRExtension::start_camera_image_capture, DEFVAL(true), DEFVAL(640), DEFVAL(480), DEFVAL(30));
	ClassDB::bind_method(D_METHOD("poll_camera_image_frames"), &PicoOpenXRExtension::poll_camera_image_frames);
	ClassDB::bind_method(D_METHOD("bind_camera_frame_sink", "sink"), &PicoOpenXRExtension::bind_camera_frame_sink);
	ClassDB::bind_method(D_METHOD("pump_camera_frames_to_sink"), &PicoOpenXRExtension::pump_camera_frames_to_sink);
	ClassDB::bind_method(D_METHOD("start_native_recording_pipeline", "codec", "bitrate", "xr_time_to_godot_ns", "rgb_tracking_sample_metadata", "rgb_tracking_sample_head", "rgb_tracking_sample_hands", "tracking_coordinate_space", "max_fps", "target_fps", "target_bitrate"),
			&PicoOpenXRExtension::start_native_recording_pipeline, DEFVAL("hevc"), DEFVAL(8000000), DEFVAL(0), DEFVAL(true), DEFVAL(true), DEFVAL(true), DEFVAL("openxr_play_space"), DEFVAL(0), DEFVAL(0), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("set_native_recording_rate", "fps", "bitrate"), &PicoOpenXRExtension::set_native_recording_rate);
	ClassDB::bind_method(D_METHOD("get_native_recording_max_fps"), &PicoOpenXRExtension::get_native_recording_max_fps);
	ClassDB::bind_method(D_METHOD("is_native_recording_pipeline_running"), &PicoOpenXRExtension::is_native_recording_pipeline_running);
	ClassDB::bind_method(D_METHOD("get_native_recording_pipeline_error"), &PicoOpenXRExtension::get_native_recording_pipeline_error);
	ClassDB::bind_method(D_METHOD("pop_native_recording_metrics"), &PicoOpenXRExtension::pop_native_recording_metrics);
	ClassDB::bind_method(D_METHOD("stop_camera_image_capture"), &PicoOpenXRExtension::stop_camera_image_capture);
	ClassDB::bind_method(D_METHOD("get_camera_image_info"), &PicoOpenXRExtension::get_camera_image_info);
	ClassDB::bind_method(D_METHOD("request_motion_trackers", "count"), &PicoOpenXRExtension::request_motion_trackers);
	ClassDB::bind_method(D_METHOD("sample_motion_trackers", "max_count"), &PicoOpenXRExtension::sample_motion_trackers);
	ClassDB::bind_method(D_METHOD("start_body_tracking", "bone_lengths"), &PicoOpenXRExtension::start_body_tracking, DEFVAL(Dictionary()));
	ClassDB::bind_method(D_METHOD("stop_body_tracking"), &PicoOpenXRExtension::stop_body_tracking);
	ClassDB::bind_method(D_METHOD("start_body_tracking_calibration_app"), &PicoOpenXRExtension::start_body_tracking_calibration_app);
	ClassDB::bind_method(D_METHOD("get_body_tracking_state"), &PicoOpenXRExtension::get_body_tracking_state);
	ClassDB::bind_method(D_METHOD("get_tracking_continuity_state", "refresh"), &PicoOpenXRExtension::get_tracking_continuity_state, DEFVAL(true));
	ClassDB::bind_method(D_METHOD("set_tracking_monitor_enabled", "enabled"), &PicoOpenXRExtension::set_tracking_monitor_enabled);
	ClassDB::bind_method(D_METHOD("sample_body_joints"), &PicoOpenXRExtension::sample_body_joints);
	ClassDB::bind_method(D_METHOD("get_predicted_display_time_ns"), &PicoOpenXRExtension::get_predicted_display_time_ns);
	ClassDB::bind_method(D_METHOD("set_boundary_visible", "visible"), &PicoOpenXRExtension::set_boundary_visible);
	ClassDB::bind_method(D_METHOD("get_boundary_status"), &PicoOpenXRExtension::get_boundary_status);
	ClassDB::bind_method(D_METHOD("probe_view_space_pose"), &PicoOpenXRExtension::probe_view_space_pose);
	ClassDB::bind_method(D_METHOD("log_head_pose_comparison", "godot_head_transform"), &PicoOpenXRExtension::log_head_pose_comparison);
}

Dictionary PicoOpenXRExtension::_get_requested_extensions() {
	Dictionary result;
	for (auto ext : request_extensions) {
		result[ext.key] = Variant(reinterpret_cast<uint64_t>(ext.value));
	}
	UtilityFunctions::print("PicoOpenXRExtension requested OpenXR extensions: ", result.keys());
	return result;
}

uint64_t PicoOpenXRExtension::_set_system_properties_and_get_next_pointer(void *next_pointer) {
	if (bd_body_tracking_ext) {
		system_body_tracking_properties.next = next_pointer;
		next_pointer = &system_body_tracking_properties;
	}
	return reinterpret_cast<uint64_t>(next_pointer);
}

void PicoOpenXRExtension::_on_instance_created(uint64_t p_instance) {
	instance = reinterpret_cast<XrInstance>(p_instance);
	function_resolution_attempted = false;
	resolve_functions();
	PICO_BODY_LOG("instance_created bd_extension=%d body2_extension=%d motion_extension=%d", bd_body_tracking_ext, pico_body_tracking2_ext, motion_tracking_ext);
	log_runtime_tracking_extensions(get_openxr_api());
	UtilityFunctions::print("PicoOpenXRExtension instance created; XR_EXT_future=", future_ext,
				" XR_PICO_camera_image=", camera_image_ext,
				" XR_PICO_motion_tracking=", motion_tracking_ext,
				" XR_PICO_body_tracking2=", pico_body_tracking2_ext,
				" XR_BD_body_tracking=", bd_body_tracking_ext,
				" XR_EXT_hand_tracking=", hand_tracking_ext,
				" XR_PICO_virtual_boundary=", virtual_boundary_ext);
}

void PicoOpenXRExtension::_on_instance_destroyed() {
	stop_tracker_calibration_monitor();
	stop_camera_image_capture();
	destroy_hand_trackers();
	destroy_body_tracker();
	instance = nullptr;
	session = nullptr;
	function_resolution_attempted = false;
	xrGetExternalCameraInfoPICO_ptr = nullptr;
	xrPollFutureEXT_ptr = nullptr;
	xrEnumerateAvailableCamerasPICO_ptr = nullptr;
	xrEnumerateCameraPropertyTypesPICO_ptr = nullptr;
	xrGetCameraPropertiesPICO_ptr = nullptr;
	xrEnumerateCameraCapabilityTypesPICO_ptr = nullptr;
	xrGetCameraSupportedCapabilitiesPICO_ptr = nullptr;
	xrCreateCameraDeviceAsyncPICO_ptr = nullptr;
	xrCreateCameraDeviceCompletePICO_ptr = nullptr;
	xrDestroyCameraDevicePICO_ptr = nullptr;
	xrCreateCameraCaptureSessionAsyncPICO_ptr = nullptr;
	xrCreateCameraCaptureSessionCompletePICO_ptr = nullptr;
	xrDestroyCameraCaptureSessionPICO_ptr = nullptr;
	xrGetCameraIntrinsicsPICO_ptr = nullptr;
	xrGetCameraExtrinsicsPICO_ptr = nullptr;
	xrBeginCameraCapturePICO_ptr = nullptr;
	xrEndCameraCapturePICO_ptr = nullptr;
	xrAcquireCameraImagePICO_ptr = nullptr;
	xrGetCameraImageDataPICO_ptr = nullptr;
	xrReleaseCameraImagePICO_ptr = nullptr;
	xrRequestMotionTrackerDevicePICO_ptr = nullptr;
	xrGetMotionTrackerBatteryStatePICO_ptr = nullptr;
	xrLocateMotionTrackerPICO_ptr = nullptr;
	xrCreateBodyTrackerBD_ptr = nullptr;
	xrDestroyBodyTrackerBD_ptr = nullptr;
	xrLocateBodyJointsBD_ptr = nullptr;
	xrStartBodyTrackingCalibrationAppPICO_ptr = nullptr;
	xrGetBodyTrackingStatePICO_ptr = nullptr;
	xrCreateHandTrackerEXT_ptr = nullptr;
	xrDestroyHandTrackerEXT_ptr = nullptr;
	xrLocateHandJointsEXT_ptr = nullptr;
	xrSetVirtualBoundaryEnablePICO_ptr = nullptr;
	xrSetVirtualBoundaryVisiblePICO_ptr = nullptr;
	xrSetVirtualBoundarySeeThroughVisiblePICO_ptr = nullptr;
	boundary_enable_applied = false;
	boundary_visible_applied = false;
	boundary_see_through_applied = false;
}

void PicoOpenXRExtension::_on_session_created(uint64_t p_session) {
	tracking_session_epoch++;
	session = reinterpret_cast<XrSession>(p_session);
	PICO_BODY_LOG("session_created body_supported=%d bd_extension=%d", system_body_tracking_properties.supportsBodyTracking == XR_TRUE, bd_body_tracking_ext);
	UtilityFunctions::print("PicoOpenXRExtension session created");
	if (!set_boundary_visible(false)) {
		PICO_BOUNDARY_LOG("failed to suppress the PICO safety boundary; continuing without it");
	}
	refresh_external_camera_info();
	if (motion_tracking_ext && requested_motion_tracker_count > 0) {
		request_motion_trackers(requested_motion_tracker_count);
	}
}

void PicoOpenXRExtension::_on_session_destroyed() {
	stop_tracker_calibration_monitor();
	tracking_session_epoch++;
	stop_camera_image_capture();
	destroy_hand_trackers();
	destroy_body_tracker();
	session = nullptr;
	motion_tracker_ids.clear();
	motion_request_sent = false;
	// The boundary policy is re-applied per session; do not report the previous
	// session's outcome once this one is gone.
	boundary_enable_applied = false;
	boundary_visible_applied = false;
	boundary_see_through_applied = false;
}

bool PicoOpenXRExtension::_on_event_polled(const void *event) {
	if (!event || !motion_tracking_ext) {
		return false;
	}
	const XrStructureType type = *reinterpret_cast<const XrStructureType *>(event);
	if (type == XR_TYPE_EVENT_DATA_REQUEST_MOTION_TRACKER_COMPLETE_PICO) {
		const auto *complete = reinterpret_cast<const XrEventDataRequestMotionTrackerCompletePICO *>(event);
		last_motion_request_result = complete->result;
		if (XR_SUCCEEDED(complete->result)) {
			motion_tracker_ids.clear();
			const uint32_t count = std::min<uint32_t>(complete->trackerCount, XR_MOTION_TRACKER_MAX_SIZE_PICO);
			for (uint32_t i = 0; i < count; ++i) {
				add_motion_tracker_id(complete->trackerIds[i]);
			}
		}
		return true;
	}
	if (type == XR_TYPE_EVENT_DATA_MOTION_TRACKER_CONNECTION_STATE_CHANGED_PICO) {
		const auto *changed = reinterpret_cast<const XrEventDataMotionTrackerConnectionStateChangedPICO *>(event);
		if (changed->state == XR_MOTION_TRACKER_CONNECTION_STATE_CONNECTED_PICO) {
			add_motion_tracker_id(changed->trackerId);
		} else {
			tracker_disconnect_epoch++;
			remove_motion_tracker_id(changed->trackerId);
		}
		return true;
	}
	if (type == XR_TYPE_EVENT_DATA_MOTION_TRACKER_POWER_KEY_EVENT_PICO) {
		const auto *power_key = reinterpret_cast<const XrEventDataMotionTrackerPowerKeyEventPICO *>(event);
		Dictionary record;
		record["id"] = tracker_id_to_variant(power_key->trackerId);
		record["is_long_click"] = power_key->isLongClick == XR_TRUE;
		last_motion_power_key_event = record;
		return true;
	}
	return false;
}

String PicoOpenXRExtension::get_os_version() const {
#if defined(__ANDROID__)
	// PICO OS version, not Android's release/API level. Available before XR
	// initialization and without storage, shell, or privileged permissions.
	char version[PROP_VALUE_MAX] = {};
	if (__system_property_get("ro.build.display.id", version) > 0) {
		return String::utf8(version);
	}
#endif
	return String();
}

Dictionary PicoOpenXRExtension::get_status() const {
	Dictionary status;
	status["external_camera_extension"] = external_camera_ext;
	status["future_extension"] = future_ext;
	status["camera_image_extension"] = camera_image_ext;
	status["motion_tracking_extension"] = motion_tracking_ext;
	status["pico_body_tracking2_extension"] = pico_body_tracking2_ext;
	status["tracking_state_query_available"] = xrGetBodyTrackingStatePICO_ptr != nullptr;
	status["bd_body_tracking_extension"] = bd_body_tracking_ext;
	status["bd_body_tracking_supported"] = system_body_tracking_properties.supportsBodyTracking == XR_TRUE;
	status["session_created"] = session != nullptr;
	status["tracking_session_epoch"] = tracking_session_epoch;
	status["tracker_disconnect_epoch"] = tracker_disconnect_epoch;
	status["camera_image_active"] = camera_image_capture_active;
	status["camera_image_stereo"] = camera_image_stereo;
	status["camera_image_width"] = camera_image_width;
	status["camera_image_height"] = camera_image_height;
	status["camera_image_fps"] = camera_image_fps;
	status["body_tracker_created"] = body_tracker != XR_NULL_BODY_TRACKER_BD;
	status["motion_tracker_count"] = motion_tracker_ids.size();
	status["motion_request_sent"] = motion_request_sent;
	status["requested_motion_tracker_count"] = requested_motion_tracker_count;
	status["last_external_camera_result"] = last_external_camera_result;
	status["last_camera_image_result"] = last_camera_image_result;
	status["last_motion_request_result"] = last_motion_request_result;
	status["last_body_create_result"] = last_body_create_result;
	status["last_body_state_result"] = last_body_state_result;
	status["last_body_locate_result"] = last_body_locate_result;
	status["last_motion_power_key_event"] = last_motion_power_key_event;
	return status;
}

Dictionary PicoOpenXRExtension::get_external_camera_info() {
	if (cached_external_camera_info.is_empty()) {
		refresh_external_camera_info();
	}
	return cached_external_camera_info.duplicate(true);
}

Dictionary PicoOpenXRExtension::get_camera_image_capabilities() {
	Dictionary result;
	result["extension"] = XR_PICO_CAMERA_IMAGE_EXTENSION_NAME;
	result["supported"] = camera_image_ext;
	result["available"] = false;
	result["stereo_available"] = false;
	result["resolutions"] = Array();
	result["fps"] = PackedInt32Array();

	if (!resolve_functions() || !instance || !has_camera_image_functions()) {
		last_camera_image_result = XR_ERROR_HANDLE_INVALID;
		result["result"] = last_camera_image_result;
		return result;
	}

	// Camera ids and capability lists come from the runtime. The fallback ids
	// retained by refresh_camera_image_camera_ids() are vendor API defaults,
	// not product/model mappings, so this remains usable on future PICO models.
	refresh_camera_image_camera_ids();
	CameraImageCapabilitySet left_capabilities;
	CameraImageCapabilitySet right_capabilities;
	const bool left_ok = query_camera_image_capabilities(camera_left.camera_id, left_capabilities);
	const bool right_ok = query_camera_image_capabilities(camera_right.camera_id, right_capabilities);
	if (left_ok) {
		result["left"] = camera_image_capability_record(camera_left.camera_id, left_capabilities);
	}
	if (right_ok) {
		result["right"] = camera_image_capability_record(camera_right.camera_id, right_capabilities);
	}

	auto supports_capture_format = [](const CameraImageCapabilitySet &capabilities) {
		const bool rgba_ok = capabilities.formats.empty() ||
				contains_value(capabilities.formats, XR_CAMERA_IMAGE_FORMAT_RGBA_8888_PICO);
		const bool raw_ok = capabilities.transfer_types.empty() ||
				contains_value(capabilities.transfer_types, XR_CAMERA_DATA_TRANSFER_TYPE_RAW_BUFFER_PICO);
		return rgba_ok && raw_ok && !capabilities.resolutions.empty();
	};
	const bool left_usable = left_ok && supports_capture_format(left_capabilities);
	const bool right_usable = right_ok && supports_capture_format(right_capabilities);

	Array mono_resolutions;
	if (left_usable) {
		std::vector<XrExtent2Di> sorted = left_capabilities.resolutions;
		std::sort(sorted.begin(), sorted.end(), [](const XrExtent2Di &a, const XrExtent2Di &b) {
			const int64_t area_a = static_cast<int64_t>(a.width) * a.height;
			const int64_t area_b = static_cast<int64_t>(b.width) * b.height;
			return area_a == area_b ? a.width > b.width : area_a > area_b;
		});
		for (const XrExtent2Di &resolution : sorted) {
			if (resolution.width <= 0 || resolution.height <= 0) {
				continue;
			}
			Dictionary entry;
			entry["width"] = resolution.width;
			entry["height"] = resolution.height;
			mono_resolutions.push_back(entry);
		}
	}

	Array stereo_resolutions;
	if (left_usable && right_usable) {
		for (int i = 0; i < mono_resolutions.size(); ++i) {
			const Dictionary entry = mono_resolutions[i];
			const int width = int(entry["width"]);
			const int height = int(entry["height"]);
			const bool right_has_match = std::any_of(
					right_capabilities.resolutions.begin(), right_capabilities.resolutions.end(),
					[width, height](const XrExtent2Di &candidate) {
						return candidate.width == width && candidate.height == height;
					});
			if (right_has_match) {
				stereo_resolutions.push_back(entry);
			}
		}
	}

	PackedInt32Array common_fps;
	if (left_usable) {
		for (XrCameraImageFpsPICO fps : left_capabilities.fps_values) {
			if (right_usable && !contains_value(right_capabilities.fps_values, fps)) {
				continue;
			}
			const int value = camera_fps_to_int(fps);
			if (!common_fps.has(value)) {
				common_fps.push_back(value);
			}
		}
	}
	common_fps.sort();

	result["available"] = left_usable;
	result["stereo_available"] = left_usable && right_usable && !stereo_resolutions.is_empty();
	result["mono_resolutions"] = mono_resolutions;
	result["stereo_resolutions"] = stereo_resolutions;
	result["resolutions"] = !stereo_resolutions.is_empty() ? stereo_resolutions : mono_resolutions;
	result["fps"] = common_fps;
	result["result"] = last_camera_image_result;
	return result;
}

Dictionary PicoOpenXRExtension::start_camera_image_capture(bool stereo, int width, int height, int fps) {
	stop_camera_image_capture();
	last_camera_image_result = XR_SUCCESS;
	cached_camera_image_info.clear();
	camera_image_stereo = stereo;
	const int preferred_width = width > 0 ? std::clamp(width, 2, 4096) : 0;
	const int preferred_height = height > 0 ? std::clamp(height, 2, 4096) : 0;
	const int preferred_fps = fps >= 60 ? 60 : 30;
	camera_image_width = preferred_width;
	camera_image_height = preferred_height;
	camera_image_fps = preferred_fps;

	Dictionary result;
	result["extension"] = XR_PICO_CAMERA_IMAGE_EXTENSION_NAME;
	result["supported"] = camera_image_ext;
	result["future_supported"] = future_ext;
	result["session_created"] = current_session() != nullptr;
	result["active"] = false;
	result["requested_width"] = preferred_width;
	result["requested_height"] = preferred_height;
	result["requested_fps"] = preferred_fps;
	result["stereo"] = camera_image_stereo;

	if (!resolve_functions() || !current_session() || !instance || !has_camera_image_functions()) {
		last_camera_image_result = XR_ERROR_HANDLE_INVALID;
		result["result"] = last_camera_image_result;
		cached_camera_image_info = result;
		return result;
	}
	refresh_camera_image_camera_ids();

	CameraImageCaptureConfig left_config;
	if (!select_camera_image_config(camera_left.camera_id, preferred_width, preferred_height, preferred_fps, left_config)) {
		result["result"] = last_camera_image_result;
		cached_camera_image_info = result;
		return result;
	}
	camera_image_width = left_config.resolution.width;
	camera_image_height = left_config.resolution.height;
	camera_image_fps = camera_fps_to_int(left_config.fps);
	result["width"] = camera_image_width;
	result["height"] = camera_image_height;
	result["fps"] = camera_image_fps;

	if (!start_camera_image_eye(camera_left, left_config)) {
		stop_camera_image_capture();
		result["result"] = last_camera_image_result;
		cached_camera_image_info = result;
		return result;
	}
	if (camera_image_stereo) {
		CameraImageCaptureConfig right_config;
		if (!select_camera_image_config(camera_right.camera_id, camera_image_width, camera_image_height, camera_image_fps, right_config)) {
			stop_camera_image_capture();
			result["result"] = last_camera_image_result;
			cached_camera_image_info = result;
			return result;
		}
		if (right_config.resolution.width != camera_image_width || right_config.resolution.height != camera_image_height) {
			last_camera_image_result = XR_ERROR_VALIDATION_FAILURE;
			stop_camera_image_capture();
			result["result"] = last_camera_image_result;
			cached_camera_image_info = result;
			return result;
		}
		if (!start_camera_image_eye(camera_right, right_config)) {
			stop_camera_image_capture();
			result["result"] = last_camera_image_result;
			cached_camera_image_info = result;
			return result;
		}
	}

	camera_image_capture_active = true;
	refresh_camera_image_info();
	return cached_camera_image_info.duplicate(true);
}

PicoOpenXRExtension::CameraAcquire PicoOpenXRExtension::acquire_camera_frame(CameraImageEyeState &eye_state, AcquiredCameraFrame &out) {
	if (!eye_state.active || !eye_state.capture_session) {
		return CameraAcquire::NONE;
	}

	XrCameraImageAcquireInfoPICO acquire_info{
		XR_TYPE_CAMERA_IMAGE_ACQUIRE_INFO_PICO,
		nullptr,
		eye_state.last_capture_time,
	};
	XrCameraImagePICO image{
		XR_TYPE_CAMERA_IMAGE_PICO,
		nullptr,
		0,
		0,
	};
	const XrResult acquire_result = xrAcquireCameraImagePICO_ptr(eye_state.capture_session, &acquire_info, &image);
	eye_state.last_result = acquire_result;
	last_camera_image_result = acquire_result;
	if (acquire_result == XR_CAMERA_IMAGE_NO_UPDATE_PICO || XR_FAILED(acquire_result)) {
		return CameraAcquire::NONE;
	}

	CameraAcquire outcome = CameraAcquire::NONE;
	XrCameraImageDataRawBufferPICO raw_buffer{
		XR_TYPE_CAMERA_IMAGE_DATA_RAW_BUFFER_PICO,
		nullptr,
		0,
		0,
		0,
		0,
		0,
		0,
		nullptr,
	};
	auto *base = reinterpret_cast<XrCameraImageDataBaseHeaderPICO *>(&raw_buffer);
	const XrResult data_result = xrGetCameraImageDataPICO_ptr(eye_state.capture_session, image.imageId, base);
	eye_state.last_result = data_result;
	last_camera_image_result = data_result;
	if (XR_SUCCEEDED(data_result) && raw_buffer.buffer && raw_buffer.bufferSize > 0 &&
			(raw_buffer.width == 0 || raw_buffer.height == 0)) {
		// Zero-dim frame with a non-empty buffer: unusable. The legacy
		// GDScript pump filtered these before submit; drop + count here.
		outcome = CameraAcquire::DROPPED;
	} else if (XR_SUCCEEDED(data_result) && raw_buffer.buffer && raw_buffer.bufferSize > 0) {
		uint32_t pixel_stride = raw_buffer.pixelStride > 0 ? raw_buffer.pixelStride : raw_buffer.bytesPerPixel;
		if (pixel_stride == 0) {
			pixel_stride = 4;
		}
		uint32_t source_bytes_per_pixel = raw_buffer.bytesPerPixel > 0 ? raw_buffer.bytesPerPixel : std::min(pixel_stride, 4u);
		uint32_t row_stride = raw_buffer.stride > 0 ? raw_buffer.stride : raw_buffer.width * pixel_stride;
		const uint64_t min_row_stride = static_cast<uint64_t>(raw_buffer.width) * pixel_stride;
		if (row_stride < min_row_stride) {
			row_stride = static_cast<uint32_t>(min_row_stride);
		}
		uint64_t required_size = 0;
		if (raw_buffer.width > 0 && raw_buffer.height > 0) {
			required_size = (static_cast<uint64_t>(raw_buffer.height) - 1) * row_stride +
					(static_cast<uint64_t>(raw_buffer.width) - 1) * pixel_stride +
					std::min(source_bytes_per_pixel, 4u);
		}
		bool layout_ok = true;
		if (required_size > raw_buffer.bufferSize) {
			const uint32_t compact_stride = raw_buffer.width * source_bytes_per_pixel;
			const uint64_t compact_required_size = raw_buffer.width > 0 && raw_buffer.height > 0 ?
					(static_cast<uint64_t>(raw_buffer.height) - 1) * compact_stride +
							(static_cast<uint64_t>(raw_buffer.width) - 1) * source_bytes_per_pixel +
							std::min(source_bytes_per_pixel, 4u) :
					0;
			if (compact_required_size <= raw_buffer.bufferSize) {
				row_stride = compact_stride;
				pixel_stride = source_bytes_per_pixel;
			} else {
				layout_ok = false;
			}
		}
		if (layout_ok) {
			out.bytes.resize(raw_buffer.bufferSize);
			uint8_t *dst = out.bytes.ptrw();
			if (dst) {
				std::memcpy(dst, raw_buffer.buffer, raw_buffer.bufferSize);
				out.capture_time = static_cast<int64_t>(image.captureTime);
				out.camera_id = static_cast<int64_t>(eye_state.camera_id);
				out.width = raw_buffer.width;
				out.height = raw_buffer.height;
				out.row_stride = row_stride;
				out.pixel_stride = pixel_stride;
				out.source_bytes_per_pixel = source_bytes_per_pixel;
				out.source_stride = raw_buffer.stride;
				out.source_pixel_stride = raw_buffer.pixelStride;
				out.buffer_size = raw_buffer.bufferSize;
				eye_state.last_capture_time = image.captureTime;
				outcome = CameraAcquire::FRAME;
			}
		} else {
			outcome = CameraAcquire::DROPPED;
		}
	}
	xrReleaseCameraImagePICO_ptr(eye_state.capture_session, image.imageId);
	return outcome;
}

Array PicoOpenXRExtension::poll_camera_image_frames() {
	Array frames;
	if (!camera_image_capture_active || !resolve_functions() || !has_camera_image_functions()) {
		return frames;
	}

	CameraImageEyeState *eyes[] = { &camera_left, &camera_right };
	for (CameraImageEyeState *eye_state : eyes) {
		AcquiredCameraFrame acquired;
		if (acquire_camera_frame(*eye_state, acquired) != CameraAcquire::FRAME) {
			continue;
		}
		Dictionary frame;
		frame["eye"] = String(eye_state->eye);
		frame["camera_id"] = acquired.camera_id;
		frame["xr_time_ns"] = acquired.capture_time;
		frame["width"] = static_cast<int>(acquired.width);
		frame["height"] = static_cast<int>(acquired.height);
		frame["stride"] = static_cast<int>(acquired.row_stride);
		frame["bytes_per_pixel"] = static_cast<int>(acquired.source_bytes_per_pixel);
		frame["pixel_stride"] = static_cast<int>(acquired.source_pixel_stride);
		frame["effective_pixel_stride"] = static_cast<int>(acquired.pixel_stride);
		frame["source_stride"] = static_cast<int>(acquired.source_stride);
		frame["buffer_size"] = static_cast<int>(acquired.buffer_size);
		frame["format"] = "rgba8888";
		frame["data"] = acquired.bytes;
		frames.append(frame);
	}
	return frames;
}

void PicoOpenXRExtension::bind_camera_frame_sink(Object *p_sink) {
	camera_sink_instance_id = p_sink != nullptr ? uint64_t(p_sink->get_instance_id()) : 0;
}

PackedInt32Array PicoOpenXRExtension::pump_camera_frames_to_sink() {
	// Kotlin-direct path: submit each pending frame straight to the capture
	// plugin (submitOpenXrRgbaFrame) with the exact argument list the legacy
	// GDScript pump used — but without materializing per-frame Dictionaries.
	// Each stereo call handles at most one eye and alternates priority. Pulling
	// both full-resolution RGBA buffers in one render tick creates a large
	// main-thread copy spike that starves OpenXR pose/hand updates.
	int32_t ok_left = 0, ok_right = 0, fail_left = 0, fail_right = 0, skipped = 0;
	int64_t acquire_us = 0, submit_us = 0;
	Object *sink = camera_sink_instance_id != 0
			? ObjectDB::get_instance(ObjectID(camera_sink_instance_id))
			: nullptr;
	if (!native_recording_pipeline.is_running() && sink != nullptr && camera_image_capture_active && resolve_functions() && has_camera_image_functions()) {
		CameraImageEyeState *eyes[] = { &camera_left, &camera_right };
		const int eye_count = camera_image_stereo ? 2 : 1;
		const int first_eye = camera_pump_next_eye % eye_count;
		bool consumed_frame = false;
		for (int attempt = 0; attempt < eye_count; ++attempt) {
			const int eye_index = (first_eye + attempt) % eye_count;
			CameraImageEyeState *eye_state = eyes[eye_index];
			AcquiredCameraFrame acquired;
			const auto acquire_started = std::chrono::steady_clock::now();
			const CameraAcquire acquire_outcome = acquire_camera_frame(*eye_state, acquired);
			acquire_us += std::chrono::duration_cast<std::chrono::microseconds>(
					std::chrono::steady_clock::now() - acquire_started)
					.count();
			if (acquire_outcome == CameraAcquire::NONE) {
				continue;
			}
			camera_pump_next_eye = (eye_index + 1) % eye_count;
			consumed_frame = true;
			if (acquire_outcome == CameraAcquire::DROPPED) {
				skipped += 1;
				break;
			}
			const auto submit_started = std::chrono::steady_clock::now();
			const bool ok = bool(sink->call(
					"submitOpenXrRgbaFrame",
					String(eye_state->eye),
					acquired.capture_time,
					static_cast<int>(acquired.width),
					static_cast<int>(acquired.height),
					static_cast<int>(acquired.row_stride),
					static_cast<int>(acquired.pixel_stride),
					acquired.bytes));
			submit_us += std::chrono::duration_cast<std::chrono::microseconds>(
					std::chrono::steady_clock::now() - submit_started)
					.count();
			const bool is_right = eye_state == &camera_right;
			if (ok) {
				(is_right ? ok_right : ok_left) += 1;
			} else {
				(is_right ? fail_right : fail_left) += 1;
			}
			break;
		}
		if (!consumed_frame && eye_count > 1) {
			// Both queues were empty. Rotate the first probe so a consistently
			// earlier eye cannot monopolize the next available camera pair.
			camera_pump_next_eye = (first_eye + 1) % eye_count;
		}
	}
	PackedInt32Array counters;
	counters.resize(7);
	int32_t *w = counters.ptrw();
	w[0] = ok_left;
	w[1] = ok_right;
	w[2] = fail_left;
	w[3] = fail_right;
	w[4] = skipped;
	w[5] = static_cast<int32_t>(acquire_us);
	w[6] = static_cast<int32_t>(submit_us);
	return counters;
}

bool PicoOpenXRExtension::start_native_recording_pipeline(String codec, int bitrate,
			int64_t xr_time_to_godot_ns, bool rgb_tracking_sample_metadata,
			bool rgb_tracking_sample_head, bool rgb_tracking_sample_hands,
			String tracking_coordinate_space, int max_fps, int target_fps, int target_bitrate) {
	if (!camera_image_capture_active || !resolve_functions() || !has_camera_image_functions()) {
		return false;
	}
	const bool needs_head_tracking = rgb_tracking_sample_metadata && rgb_tracking_sample_head;
	const bool needs_hand_tracking = rgb_tracking_sample_metadata && rgb_tracking_sample_hands;
	if (needs_head_tracking || needs_hand_tracking) {
		native_recording_pipeline.stop();
		destroy_native_recording_view_space();
		if (!ensure_native_recording_view_space()) {
			return false;
		}
		if (needs_hand_tracking && !ensure_hand_trackers()) {
			return false;
		}
	}
	NativeRecordingPipeline::Config config;
	config.session = current_session();
	config.left_camera = camera_left.capture_session;
	config.right_camera = camera_right.capture_session;
	config.stereo = camera_image_stereo;
	config.eye_width = camera_image_width;
	config.eye_height = camera_image_height;
	config.fps = camera_image_fps;
	// The camera negotiates its own rate (e.g. 30 fps for a declared 4 Hz);
	// the pipeline delivers at most the declared rate out of it.
	config.max_fps = std::max(max_fps, 0);
	config.bitrate = std::max(bitrate, 1'000'000);
	config.target_fps = std::max(target_fps, 0);
	config.target_bitrate = std::max(target_bitrate, 0);
	const CharString codec_utf8 = codec.to_lower().utf8();
	config.codec = std::string(codec_utf8.get_data());
	config.xr_time_to_godot_ns = xr_time_to_godot_ns;
	config.rgb_tracking_sample_metadata = rgb_tracking_sample_metadata;
	config.rgb_tracking_sample_head = rgb_tracking_sample_head;
	config.rgb_tracking_sample_hands = rgb_tracking_sample_hands;
	const CharString coordinate_space_utf8 = tracking_coordinate_space.strip_edges().utf8();
	config.tracking_coordinate_space = coordinate_space_utf8.length() > 0
			? std::string(coordinate_space_utf8.get_data())
			: std::string("openxr_play_space");
	config.base_space = current_play_space();
	config.view_space = native_recording_view_space;
	config.left_hand_tracker = left_hand_tracker;
	config.right_hand_tracker = right_hand_tracker;
	config.acquire_camera = xrAcquireCameraImagePICO_ptr;
	config.get_camera_data = xrGetCameraImageDataPICO_ptr;
	config.release_camera = xrReleaseCameraImagePICO_ptr;
	config.locate_space = xrLocateSpace_ptr;
	config.locate_hand_joints = xrLocateHandJointsEXT_ptr;
	return native_recording_pipeline.start(config);
}

bool PicoOpenXRExtension::set_native_recording_rate(int fps, int bitrate) {
	return native_recording_pipeline.set_rate(fps, bitrate);
}

int PicoOpenXRExtension::get_native_recording_max_fps() const {
	return native_recording_pipeline.max_delivered_fps();
}

bool PicoOpenXRExtension::is_native_recording_pipeline_running() const {
	return native_recording_pipeline.is_running();
}

String PicoOpenXRExtension::get_native_recording_pipeline_error() const {
	return String::utf8(native_recording_pipeline.get_last_error().c_str());
}

Dictionary PicoOpenXRExtension::pop_native_recording_metrics() {
	const NativeRecordingPipeline::Metrics metrics = native_recording_pipeline.pop_metrics();
	Dictionary out;
	out["native_camera_left"] = metrics.camera_left;
	out["native_camera_right"] = metrics.camera_right;
	out["native_camera_dropped"] = metrics.camera_dropped;
	out["native_rgb_staging_copies"] = metrics.staging_copies;
	out["native_encoded_frames"] = metrics.encoded_frames;
	out["native_encoded_packets"] = metrics.encoded_packets;
	out["native_rate_gated"] = metrics.rate_gated;
	out["native_upload_skipped"] = metrics.upload_skipped;
	out["native_live_packets"] = metrics.live_packets;
	out["native_live_rejected"] = metrics.live_rejected;
	return out;
}

void PicoOpenXRExtension::stop_camera_image_capture() {
	// Join native OpenXR users before destroying camera sessions, hand
	// trackers, play space, or the muxer writer they feed.
	native_recording_pipeline.stop();
	destroy_native_recording_view_space();
	stop_camera_image_eye(camera_right);
	stop_camera_image_eye(camera_left);
	reset_camera_image_state();
	refresh_camera_image_info();
}

Dictionary PicoOpenXRExtension::get_camera_image_info() const {
	return cached_camera_image_info.duplicate(true);
}

bool PicoOpenXRExtension::request_motion_trackers(int count) {
	requested_motion_tracker_count = std::clamp(count, 0, static_cast<int>(XR_MOTION_TRACKER_MAX_SIZE_PICO));
	motion_request_sent = false;
	motion_tracker_ids.clear();
	if (requested_motion_tracker_count <= 0) {
		return true;
	}
	if (!resolve_functions() || !motion_tracking_ext || !xrRequestMotionTrackerDevicePICO_ptr || !current_session()) {
		return false;
	}
	last_motion_request_result = xrRequestMotionTrackerDevicePICO_ptr(current_session(), static_cast<uint32_t>(requested_motion_tracker_count));
	motion_request_sent = XR_SUCCEEDED(last_motion_request_result);
	return motion_request_sent;
}

Array PicoOpenXRExtension::sample_motion_trackers(int max_count) {
	Array records;
	if (!resolve_functions() || !motion_tracking_ext || !xrLocateMotionTrackerPICO_ptr || !current_session()) {
		return records;
	}
	const int requested_count = std::clamp(max_count, 0, static_cast<int>(XR_MOTION_TRACKER_MAX_SIZE_PICO));
	if (requested_count > 0 && motion_tracker_ids.is_empty() && !motion_request_sent) {
		request_motion_trackers(requested_count);
	}
	const XrSpace base_space = current_play_space();
	const XrTime display_time = current_display_time();
	if (!base_space || display_time == 0) {
		return records;
	}
	const int sample_count = std::min<int>(requested_count > 0 ? requested_count : motion_tracker_ids.size(), motion_tracker_ids.size());
	for (int i = 0; i < sample_count; ++i) {
		const XrMotionTrackerIdPICO tracker_id = static_cast<XrMotionTrackerIdPICO>(int64_t(motion_tracker_ids[i]));
		XrMotionTrackerLocationInfoPICO locate_info{
			XR_TYPE_MOTION_TRACKER_LOCATION_INFO_PICO,
			nullptr,
			base_space,
			display_time,
		};
		XrMotionTrackerSpaceVelocityPICO velocity{
			XR_TYPE_MOTION_TRACKER_SPACE_VELOCITY_PICO,
			nullptr,
			0,
			{},
			{},
			{},
			{},
		};
		XrMotionTrackerSpaceLocationPICO location{
			XR_TYPE_MOTION_TRACKER_SPACE_LOCATION_PICO,
			&velocity,
			0,
			{},
		};
		const XrResult locate_result = xrLocateMotionTrackerPICO_ptr(current_session(), tracker_id, &locate_info, &location);
		Dictionary record;
		record["tracker_index"] = i;
		record["id"] = tracker_id_to_variant(tracker_id);
		record["result"] = locate_result;
		record["location_flags"] = static_cast<int64_t>(location.locationFlags);
		record["tracking_valid"] = XR_SUCCEEDED(locate_result) &&
				(location.locationFlags & XR_SPACE_LOCATION_POSITION_VALID_BIT) &&
				(location.locationFlags & XR_SPACE_LOCATION_ORIENTATION_VALID_BIT);
		const Transform3D transform = transform_from_pose(location.pose);
		record["transform"] = transform;
		record["position"] = vector3_record(transform.origin);
		record["rotation"] = quaternion_record(quaternion_from_xr(location.pose.orientation));
		record["velocity_flags"] = static_cast<int64_t>(velocity.velocityFlags);
		record["linear_velocity"] = xr_vector3_record(velocity.linearVelocity);
		record["angular_velocity"] = xr_vector3_record(velocity.angularVelocity);
		record["linear_acceleration"] = xr_vector3_record(velocity.linearAcceleration);
		record["angular_acceleration"] = xr_vector3_record(velocity.angularAcceleration);
		if (xrGetMotionTrackerBatteryStatePICO_ptr) {
			XrMotionTrackerBatteryStatePICO battery{
				XR_TYPE_MOTION_TRACKER_BATTERY_STATE_PICO,
				nullptr,
				0.0f,
				XR_MOTION_TRACKER_CHARGING_STATE_UNCHARGED_PICO,
			};
			const XrResult battery_result = xrGetMotionTrackerBatteryStatePICO_ptr(current_session(), tracker_id, &battery);
			record["battery_result"] = battery_result;
			if (XR_SUCCEEDED(battery_result)) {
				record["battery_level"] = battery.batteryLevel;
				record["charging_state"] = static_cast<int>(battery.chargingState);
			}
		}
		records.append(record);
	}
	return records;
}

bool PicoOpenXRExtension::start_body_tracking(Dictionary bone_lengths) {
	const bool started = ensure_body_tracker(bone_lengths);
	PICO_BODY_LOG("start_body_tracking started=%d status=%s", started, String(UtilityFunctions::str(get_status())).utf8().get_data());
	return started;
}

void PicoOpenXRExtension::stop_body_tracking() {
	destroy_body_tracker();
}

bool PicoOpenXRExtension::start_body_tracking_calibration_app() {
	if (!resolve_functions() || !pico_body_tracking2_ext || !xrStartBodyTrackingCalibrationAppPICO_ptr || !current_session()) {
		return false;
	}
	const XrResult result = xrStartBodyTrackingCalibrationAppPICO_ptr(current_session());
	return XR_SUCCEEDED(result);
}

Dictionary PicoOpenXRExtension::get_body_tracking_state() {
	Dictionary result;
	result["available"] = false;
	result["status"] = int(XR_BODY_TRACKING_STATUS_INVALID_PICO);
	result["message"] = int(XR_BODY_TRACKING_MESSAGE_NO_ERROR_PICO);
	result["state_result"] = XR_ERROR_FEATURE_UNSUPPORTED;
	if (!bd_body_tracking_ext || !pico_body_tracking2_ext ||
			system_body_tracking_properties.supportsBodyTracking != XR_TRUE) {
		return result;
	}
	if (!current_session()) {
		result["state_result"] = XR_ERROR_HANDLE_INVALID;
		return result;
	}
	if (!resolve_functions() || !xrGetBodyTrackingStatePICO_ptr) {
		return result;
	}
	XrBodyTrackingStatePICO state{
		XR_TYPE_BODY_TRACKING_STATE_PICO,
		nullptr,
		XR_BODY_TRACKING_STATUS_INVALID_PICO,
		XR_BODY_TRACKING_MESSAGE_NO_ERROR_PICO,
	};
	{
		std::lock_guard<std::mutex> lock(calibration_mutex);
		last_body_state_result = xrGetBodyTrackingStatePICO_ptr(current_session(), &state);
	}
	result["state_result"] = last_body_state_result;
	if (XR_SUCCEEDED(last_body_state_result)) {
		result["available"] = true;
		result["status"] = int(state.status);
		result["message"] = int(state.message);
	}
	return result;
}

Dictionary PicoOpenXRExtension::get_tracking_continuity_state(bool refresh) {
	// This is tracking availability, NOT proof of a new calibration. PICO's
	// supported body_tracking2 API has no calibration-completion counter.
	if (refresh && current_session() && resolve_functions() && xrGetBodyTrackingStatePICO_ptr) {
		poll_tracking_continuity(current_session());
	}
	std::lock_guard<std::mutex> lock(calibration_mutex);
	Dictionary result;
	result["available"] = current_session() && XR_SUCCEEDED(continuity_result);
	result["body_status"] = int(continuity_body_status);
	result["message"] = int(continuity_message);
	result["state_result"] = continuity_result;
	result["body_lost_epoch"] = body_tracking_lost_epoch;
	return result;
}

bool PicoOpenXRExtension::set_tracking_monitor_enabled(bool enabled) {
	if (!enabled) {
		stop_tracker_calibration_monitor();
		return true;
	}
	if (calibration_monitor_running.load()) {
		return true;
	}
	const XrSession query_session = current_session();
	if (!query_session || !resolve_functions() || !xrGetBodyTrackingStatePICO_ptr) {
		return false;
	}
	poll_tracking_continuity(query_session);
	calibration_monitor_running.store(true);
	calibration_monitor_thread = std::thread([this, query_session]() {
		while (calibration_monitor_running.load()) {
			poll_tracking_continuity(query_session);
			std::this_thread::sleep_for(std::chrono::milliseconds(50));
		}
	});
	return true;
}

void PicoOpenXRExtension::stop_tracker_calibration_monitor() {
	calibration_monitor_running.store(false);
	if (calibration_monitor_thread.joinable()) {
		calibration_monitor_thread.join();
	}
	std::lock_guard<std::mutex> lock(calibration_mutex);
	continuity_result = XR_ERROR_FEATURE_UNSUPPORTED;
	continuity_body_status = XR_BODY_TRACKING_STATUS_INVALID_PICO;
	continuity_message = XR_BODY_TRACKING_MESSAGE_NO_ERROR_PICO;
	monitor_body_ready = false;
}

void PicoOpenXRExtension::poll_tracking_continuity(XrSession query_session) {
	std::lock_guard<std::mutex> lock(calibration_mutex);
	XrBodyTrackingStatePICO body{XR_TYPE_BODY_TRACKING_STATE_PICO, nullptr,
		XR_BODY_TRACKING_STATUS_INVALID_PICO, XR_BODY_TRACKING_MESSAGE_NO_ERROR_PICO};
	const XrResult result = xrGetBodyTrackingStatePICO_ptr(query_session, &body);
	if (result != continuity_result || body.status != continuity_body_status || body.message != continuity_message) {
		PICO_BODY_LOG("tracking continuity status=%d message=%d result=%d", int(body.status), int(body.message), result);
	}
	continuity_result = result;
	continuity_body_status = body.status;
	continuity_message = body.message;
	if (!calibration_monitor_body_active.load()) {
		monitor_body_ready = false;
	} else if (XR_SUCCEEDED(result)) {
		const bool ready = body.status == XR_BODY_TRACKING_STATUS_VALID_PICO || body.status == XR_BODY_TRACKING_STATUS_LIMITED_PICO;
		if (monitor_body_ready && !ready) {
			body_tracking_lost_epoch++;
		}
		monitor_body_ready = ready;
	}
}

Dictionary PicoOpenXRExtension::sample_body_joints() {
	Dictionary result;
	result["supported"] = bd_body_tracking_ext && system_body_tracking_properties.supportsBodyTracking == XR_TRUE;
	result["active"] = false;
	result["status"] = int(XR_BODY_TRACKING_STATUS_INVALID_PICO);
	result["message"] = int(XR_BODY_TRACKING_MESSAGE_NO_ERROR_PICO);
	result["all_tracked"] = false;
	result["joints"] = Array();
	const XrTime display_time = current_display_time();
	result["source_timestamp_ns"] = static_cast<int64_t>(display_time);

	if (!ensure_body_tracker(Dictionary())) {
		log_body_sample_status("tracker_unavailable", result);
		return result;
	}

	XrBodyTrackingStatePICO tracking_state{
		XR_TYPE_BODY_TRACKING_STATE_PICO,
		nullptr,
		XR_BODY_TRACKING_STATUS_INVALID_PICO,
		XR_BODY_TRACKING_MESSAGE_NO_ERROR_PICO,
	};
	if (pico_body_tracking2_ext && xrGetBodyTrackingStatePICO_ptr) {
		std::lock_guard<std::mutex> lock(calibration_mutex);
		last_body_state_result = xrGetBodyTrackingStatePICO_ptr(current_session(), &tracking_state);
	}

	XrBodyJointLocationBD locations_storage[XR_BODY_JOINT_COUNT_BD] = {};
	XrBodyTrackingPosturePICO posture_storage[XR_BODY_JOINT_COUNT_BD] = {};
	XrBodyJointVelocityPICO velocities_storage[XR_BODY_JOINT_COUNT_BD] = {};
	XrBodyJointAccelerationPICO accelerations_storage[XR_BODY_JOINT_COUNT_BD] = {};
	XrBodyJointAccelerationsPICO accelerations{
		XR_TYPE_BODY_JOINT_ACCELERATIONS_PICO,
		nullptr,
		XR_BODY_JOINT_COUNT_BD,
		accelerations_storage,
	};
	XrBodyJointVelocitiesPICO velocities{
		XR_TYPE_BODY_JOINT_VELOCITIES_PICO,
		&accelerations,
		XR_BODY_JOINT_COUNT_BD,
		velocities_storage,
	};
	XrBodyTrackingPostureFlagsDataPICO posture_flags{
		XR_TYPE_BODY_TRACKING_POSTURE_FLAGS_DATA_PICO,
		&velocities,
		XR_BODY_JOINT_COUNT_BD,
		posture_storage,
	};
	XrBodyJointLocationsBD locations{
		XR_TYPE_BODY_JOINT_LOCATIONS_BD,
		pico_body_tracking2_ext ? static_cast<void *>(&posture_flags) : nullptr,
		XR_FALSE,
		XR_BODY_JOINT_COUNT_BD,
		locations_storage,
	};
	XrBodyJointsLocateInfoBD locate_info{
		XR_TYPE_BODY_JOINTS_LOCATE_INFO_BD,
		nullptr,
		current_play_space(),
		display_time,
	};
	if (!locate_info.baseSpace || locate_info.time == 0) {
		log_body_sample_status("space_or_time_unavailable", result);
		return result;
	}

	last_body_locate_result = xrLocateBodyJointsBD_ptr(body_tracker, &locate_info, &locations);
	result["active"] = XR_SUCCEEDED(last_body_locate_result);
	result["status"] = int(tracking_state.status);
	result["message"] = int(tracking_state.message);
	result["all_tracked"] = locations.allJointPosesTracked == XR_TRUE;
	result["locate_result"] = last_body_locate_result;
	result["state_result"] = last_body_state_result;
	result["body_flags"] = int(tracking_state.status) | (int(tracking_state.message) << 8) | ((locations.allJointPosesTracked == XR_TRUE ? 1 : 0) << 16);

	if (XR_FAILED(last_body_locate_result)) {
		log_body_sample_status("locate_failed", result);
		return result;
	}

	Array joints;
	const uint32_t joint_count = std::min<uint32_t>(locations.jointLocationCount, XR_BODY_JOINT_COUNT_BD);
	for (uint32_t joint = 0; joint < joint_count; ++joint) {
		const XrBodyJointLocationBD &joint_location = locations_storage[joint];
		if (joint_location.locationFlags == 0) {
			continue;
		}
		Dictionary joint_record = pose_record(joint_location.pose);
		joint_record["joint"] = static_cast<int>(joint);
		joint_record["flags"] = static_cast<int64_t>(joint_location.locationFlags);
		joint_record["radius_m"] = 0.0;
		joint_record["source_timestamp_ns"] = static_cast<int64_t>(display_time);
		if (pico_body_tracking2_ext) {
			joint_record["posture"] = static_cast<int>(posture_storage[joint]);
			const XrBodyJointVelocityPICO &velocity = velocities_storage[joint];
			joint_record["velocity_flags"] = static_cast<int64_t>(velocity.velocityFlags);
			joint_record["linear_velocity"] = xr_vector3_record(velocity.linearVelocity);
			joint_record["angular_velocity"] = xr_vector3_record(velocity.angularVelocity);
			const XrBodyJointAccelerationPICO &acceleration = accelerations_storage[joint];
			joint_record["acceleration_flags"] = static_cast<int64_t>(acceleration.accelerationFlags);
			joint_record["linear_acceleration"] = xr_vector3_record(acceleration.linearAcceleration);
			joint_record["angular_acceleration"] = xr_vector3_record(acceleration.angularAcceleration);
		}
		joints.append(joint_record);
	}
	result["joints"] = joints;
	log_body_sample_status("sampled", result);
	return result;
}

void PicoOpenXRExtension::log_body_sample_status(const char *reason, const Dictionary &sample) {
	const int64_t now_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
			std::chrono::steady_clock::now().time_since_epoch()).count();
	const Array joints = sample.get("joints", Array());
	const String diagnostic = UtilityFunctions::str(
			reason, " session=", session != nullptr,
			" bd_ext=", bd_body_tracking_ext, " body2_ext=", pico_body_tracking2_ext,
			" supported=", system_body_tracking_properties.supportsBodyTracking == XR_TRUE,
			" tracker=", body_tracker != XR_NULL_BODY_TRACKER_BD,
			" create=", last_body_create_result, " state_result=", last_body_state_result,
			" locate=", last_body_locate_result, " active=", sample.get("active", false),
			" status=", sample.get("status", 0), " message=", sample.get("message", 0),
			" joints=", joints.size());
	// No per-joint pose logging. Repeat a stable state at most once per five
	// seconds so release APK failures remain diagnosable through Android logcat.
	if (diagnostic == last_body_diagnostic && now_ms - last_body_diagnostic_ms < 5000) {
		return;
	}
	last_body_diagnostic = diagnostic;
	last_body_diagnostic_ms = now_ms;
	PICO_BODY_LOG("%s", diagnostic.utf8().get_data());
}

bool PicoOpenXRExtension::resolve_functions() {
	if (function_resolution_attempted) {
		return true;
	}
	function_resolution_attempted = true;
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null()) {
		return false;
	}
	if (external_camera_ext) {
		xrGetExternalCameraInfoPICO_ptr = reinterpret_cast<PFN_xrGetExternalCameraInfoPICO>(api->get_instance_proc_addr("xrGetExternalCameraInfoPICO"));
	}
	if (future_ext) {
		xrPollFutureEXT_ptr = reinterpret_cast<PFN_xrPollFutureEXT>(api->get_instance_proc_addr("xrPollFutureEXT"));
	}
	if (camera_image_ext) {
		xrEnumerateAvailableCamerasPICO_ptr = reinterpret_cast<PFN_xrEnumerateAvailableCamerasPICO>(api->get_instance_proc_addr("xrEnumerateAvailableCamerasPICO"));
		xrEnumerateCameraPropertyTypesPICO_ptr = reinterpret_cast<PFN_xrEnumerateCameraPropertyTypesPICO>(api->get_instance_proc_addr("xrEnumerateCameraPropertyTypesPICO"));
		xrGetCameraPropertiesPICO_ptr = reinterpret_cast<PFN_xrGetCameraPropertiesPICO>(api->get_instance_proc_addr("xrGetCameraPropertiesPICO"));
		xrEnumerateCameraCapabilityTypesPICO_ptr = reinterpret_cast<PFN_xrEnumerateCameraCapabilityTypesPICO>(api->get_instance_proc_addr("xrEnumerateCameraCapabilityTypesPICO"));
		xrGetCameraSupportedCapabilitiesPICO_ptr = reinterpret_cast<PFN_xrGetCameraSupportedCapabilitiesPICO>(api->get_instance_proc_addr("xrGetCameraSupportedCapabilitiesPICO"));
		xrCreateCameraDeviceAsyncPICO_ptr = reinterpret_cast<PFN_xrCreateCameraDeviceAsyncPICO>(api->get_instance_proc_addr("xrCreateCameraDeviceAsyncPICO"));
		xrCreateCameraDeviceCompletePICO_ptr = reinterpret_cast<PFN_xrCreateCameraDeviceCompletePICO>(api->get_instance_proc_addr("xrCreateCameraDeviceCompletePICO"));
		xrDestroyCameraDevicePICO_ptr = reinterpret_cast<PFN_xrDestroyCameraDevicePICO>(api->get_instance_proc_addr("xrDestroyCameraDevicePICO"));
		xrCreateCameraCaptureSessionAsyncPICO_ptr = reinterpret_cast<PFN_xrCreateCameraCaptureSessionAsyncPICO>(api->get_instance_proc_addr("xrCreateCameraCaptureSessionAsyncPICO"));
		xrCreateCameraCaptureSessionCompletePICO_ptr = reinterpret_cast<PFN_xrCreateCameraCaptureSessionCompletePICO>(api->get_instance_proc_addr("xrCreateCameraCaptureSessionCompletePICO"));
		xrDestroyCameraCaptureSessionPICO_ptr = reinterpret_cast<PFN_xrDestroyCameraCaptureSessionPICO>(api->get_instance_proc_addr("xrDestroyCameraCaptureSessionPICO"));
		xrGetCameraIntrinsicsPICO_ptr = reinterpret_cast<PFN_xrGetCameraIntrinsicsPICO>(api->get_instance_proc_addr("xrGetCameraIntrinsicsPICO"));
		xrGetCameraExtrinsicsPICO_ptr = reinterpret_cast<PFN_xrGetCameraExtrinsicsPICO>(api->get_instance_proc_addr("xrGetCameraExtrinsicsPICO"));
		xrBeginCameraCapturePICO_ptr = reinterpret_cast<PFN_xrBeginCameraCapturePICO>(api->get_instance_proc_addr("xrBeginCameraCapturePICO"));
		xrEndCameraCapturePICO_ptr = reinterpret_cast<PFN_xrEndCameraCapturePICO>(api->get_instance_proc_addr("xrEndCameraCapturePICO"));
		xrAcquireCameraImagePICO_ptr = reinterpret_cast<PFN_xrAcquireCameraImagePICO>(api->get_instance_proc_addr("xrAcquireCameraImagePICO"));
		xrGetCameraImageDataPICO_ptr = reinterpret_cast<PFN_xrGetCameraImageDataPICO>(api->get_instance_proc_addr("xrGetCameraImageDataPICO"));
		xrReleaseCameraImagePICO_ptr = reinterpret_cast<PFN_xrReleaseCameraImagePICO>(api->get_instance_proc_addr("xrReleaseCameraImagePICO"));
	}
	if (motion_tracking_ext) {
		xrRequestMotionTrackerDevicePICO_ptr = reinterpret_cast<PFN_xrRequestMotionTrackerDevicePICO>(api->get_instance_proc_addr("xrRequestMotionTrackerDevicePICO"));
		xrGetMotionTrackerBatteryStatePICO_ptr = reinterpret_cast<PFN_xrGetMotionTrackerBatteryStatePICO>(api->get_instance_proc_addr("xrGetMotionTrackerBatteryStatePICO"));
		xrLocateMotionTrackerPICO_ptr = reinterpret_cast<PFN_xrLocateMotionTrackerPICO>(api->get_instance_proc_addr("xrLocateMotionTrackerPICO"));
	}
	if (bd_body_tracking_ext) {
		xrCreateBodyTrackerBD_ptr = reinterpret_cast<PFN_xrCreateBodyTrackerBD>(api->get_instance_proc_addr("xrCreateBodyTrackerBD"));
		xrDestroyBodyTrackerBD_ptr = reinterpret_cast<PFN_xrDestroyBodyTrackerBD>(api->get_instance_proc_addr("xrDestroyBodyTrackerBD"));
		xrLocateBodyJointsBD_ptr = reinterpret_cast<PFN_xrLocateBodyJointsBD>(api->get_instance_proc_addr("xrLocateBodyJointsBD"));
	}
	if (pico_body_tracking2_ext) {
		xrStartBodyTrackingCalibrationAppPICO_ptr = reinterpret_cast<PFN_xrStartBodyTrackingCalibrationAppPICO>(api->get_instance_proc_addr("xrStartBodyTrackingCalibrationAppPICO"));
		xrGetBodyTrackingStatePICO_ptr = reinterpret_cast<PFN_xrGetBodyTrackingStatePICO>(api->get_instance_proc_addr("xrGetBodyTrackingStatePICO"));
	}
	if (hand_tracking_ext) {
		xrCreateHandTrackerEXT_ptr = reinterpret_cast<PFN_xrCreateHandTrackerEXT>(api->get_instance_proc_addr("xrCreateHandTrackerEXT"));
		xrDestroyHandTrackerEXT_ptr = reinterpret_cast<PFN_xrDestroyHandTrackerEXT>(api->get_instance_proc_addr("xrDestroyHandTrackerEXT"));
		xrLocateHandJointsEXT_ptr = reinterpret_cast<PFN_xrLocateHandJointsEXT>(api->get_instance_proc_addr("xrLocateHandJointsEXT"));
	}
	if (virtual_boundary_ext) {
		xrSetVirtualBoundaryEnablePICO_ptr = reinterpret_cast<PFN_xrSetVirtualBoundaryEnablePICO>(api->get_instance_proc_addr("xrSetVirtualBoundaryEnablePICO"));
		xrSetVirtualBoundaryVisiblePICO_ptr = reinterpret_cast<PFN_xrSetVirtualBoundaryVisiblePICO>(api->get_instance_proc_addr("xrSetVirtualBoundaryVisiblePICO"));
		xrSetVirtualBoundarySeeThroughVisiblePICO_ptr = reinterpret_cast<PFN_xrSetVirtualBoundarySeeThroughVisiblePICO>(api->get_instance_proc_addr("xrSetVirtualBoundarySeeThroughVisiblePICO"));
	}

	// Core OpenXR reference-space + locate. Resolved unconditionally so the
	// ad-hoc head-pose probe is always available.
	xrCreateReferenceSpace_ptr = reinterpret_cast<PFN_xrCreateReferenceSpace>(api->get_instance_proc_addr("xrCreateReferenceSpace"));
	xrDestroySpace_ptr = reinterpret_cast<PFN_xrDestroySpace>(api->get_instance_proc_addr("xrDestroySpace"));
	xrLocateSpace_ptr = reinterpret_cast<PFN_xrLocateSpace>(api->get_instance_proc_addr("xrLocateSpace"));

	return true;
}

bool PicoOpenXRExtension::set_boundary_visible(bool visible) {
	boundary_requested_visible = visible;
	boundary_enable_applied = false;
	boundary_visible_applied = false;
	boundary_see_through_applied = false;
	if (!virtual_boundary_ext) {
		PICO_BOUNDARY_LOG("XR_PICO_virtual_boundary is not available on this runtime");
		return false;
	}
	XrSession active_session = current_session();
	if (active_session == nullptr) {
		PICO_BOUNDARY_LOG("no active session; cannot change the safety boundary yet");
		return false;
	}
	if (!xrSetVirtualBoundaryEnablePICO_ptr) {
		PICO_BOUNDARY_LOG("xrSetVirtualBoundaryEnablePICO did not resolve");
		return false;
	}

	const XrBool32 flag = visible ? XR_TRUE : XR_FALSE;

	// The enable toggle is the one that actually stops the runtime from
	// tracking and drawing the guardian; the two visibility calls only
	// suppress what is rendered. Treat the first as required and the others
	// as best effort so a runtime that ships a subset still turns the
	// boundary off.
	const XrResult enable_result = xrSetVirtualBoundaryEnablePICO_ptr(active_session, flag);
	if (XR_FAILED(enable_result)) {
		PICO_BOUNDARY_LOG("xrSetVirtualBoundaryEnablePICO(%s) failed: %d", visible ? "true" : "false", enable_result);
		return false;
	}
	boundary_enable_applied = true;

	if (xrSetVirtualBoundaryVisiblePICO_ptr) {
		const XrResult result = xrSetVirtualBoundaryVisiblePICO_ptr(active_session, flag);
		if (XR_FAILED(result)) {
			PICO_BOUNDARY_LOG("xrSetVirtualBoundaryVisiblePICO(%s) failed: %d", visible ? "true" : "false", result);
		} else {
			boundary_visible_applied = true;
		}
	}
	if (xrSetVirtualBoundarySeeThroughVisiblePICO_ptr) {
		const XrResult result = xrSetVirtualBoundarySeeThroughVisiblePICO_ptr(active_session, flag);
		if (XR_FAILED(result)) {
			PICO_BOUNDARY_LOG("xrSetVirtualBoundarySeeThroughVisiblePICO(%s) failed: %d", visible ? "true" : "false", result);
		} else {
			boundary_see_through_applied = true;
		}
	}

	// Never claim more than the runtime actually did: on a subset runtime the
	// guardian is disabled but its mesh can still be drawn, and the operator
	// needs logcat (and get_boundary_status()) to say so.
	if (boundary_fully_applied()) {
		PICO_BOUNDARY_LOG("PICO safety boundary visible=%s (enable+visible+see_through all applied)", visible ? "true" : "false");
	} else {
		PICO_BOUNDARY_LOG("PICO safety boundary enable=%s applied, but the visibility setters did not: visible=%s see_through=%s;"
						  " the guardian mesh may still be drawn",
				visible ? "true" : "false",
				boundary_setter_state(boundary_visible_applied, xrSetVirtualBoundaryVisiblePICO_ptr != nullptr),
				boundary_setter_state(boundary_see_through_applied, xrSetVirtualBoundarySeeThroughVisiblePICO_ptr != nullptr));
	}
	return true;
}

bool PicoOpenXRExtension::boundary_fully_applied() const {
	return boundary_enable_applied && boundary_visible_applied && boundary_see_through_applied;
}

const char *PicoOpenXRExtension::boundary_setter_state(bool applied, bool resolved) {
	if (applied) {
		return "applied";
	}
	return resolved ? "failed" : "unavailable";
}

// Companion getter for set_boundary_visible(): lets GDScript tell "guardian
// disabled, everything applied" from "guardian disabled but the best-effort
// visibility setters are missing or failed" without parsing logcat.
Dictionary PicoOpenXRExtension::get_boundary_status() const {
	Dictionary status;
	status["extension_available"] = virtual_boundary_ext;
	status["session_active"] = current_session() != nullptr;
	status["enable_resolved"] = xrSetVirtualBoundaryEnablePICO_ptr != nullptr;
	status["visible_resolved"] = xrSetVirtualBoundaryVisiblePICO_ptr != nullptr;
	status["see_through_resolved"] = xrSetVirtualBoundarySeeThroughVisiblePICO_ptr != nullptr;
	status["requested_visible"] = boundary_requested_visible;
	status["enable_applied"] = boundary_enable_applied;
	status["visible_applied"] = boundary_visible_applied;
	status["see_through_applied"] = boundary_see_through_applied;
	status["complete"] = boundary_fully_applied();
	return status;
}

bool PicoOpenXRExtension::has_camera_image_functions() const {
	return future_ext &&
			camera_image_ext &&
			xrPollFutureEXT_ptr &&
			xrEnumerateAvailableCamerasPICO_ptr &&
			xrEnumerateCameraPropertyTypesPICO_ptr &&
			xrGetCameraPropertiesPICO_ptr &&
			xrEnumerateCameraCapabilityTypesPICO_ptr &&
			xrGetCameraSupportedCapabilitiesPICO_ptr &&
			xrCreateCameraDeviceAsyncPICO_ptr &&
			xrCreateCameraDeviceCompletePICO_ptr &&
			xrDestroyCameraDevicePICO_ptr &&
			xrCreateCameraCaptureSessionAsyncPICO_ptr &&
			xrCreateCameraCaptureSessionCompletePICO_ptr &&
			xrDestroyCameraCaptureSessionPICO_ptr &&
			xrGetCameraIntrinsicsPICO_ptr &&
			xrGetCameraExtrinsicsPICO_ptr &&
			xrBeginCameraCapturePICO_ptr &&
			xrEndCameraCapturePICO_ptr &&
			xrAcquireCameraImagePICO_ptr &&
			xrGetCameraImageDataPICO_ptr &&
			xrReleaseCameraImagePICO_ptr;
}

bool PicoOpenXRExtension::ensure_native_recording_view_space() {
	if (native_recording_view_space) {
		return true;
	}
	if (!session || !xrCreateReferenceSpace_ptr) {
		return false;
	}
	XrReferenceSpaceCreateInfo create_info{
		XR_TYPE_REFERENCE_SPACE_CREATE_INFO,
		nullptr,
		XR_REFERENCE_SPACE_TYPE_VIEW,
		{ { 0.0f, 0.0f, 0.0f, 1.0f }, { 0.0f, 0.0f, 0.0f } },
	};
	const XrResult result = xrCreateReferenceSpace_ptr(session, &create_info, &native_recording_view_space);
	if (XR_FAILED(result) || !native_recording_view_space) {
		native_recording_view_space = nullptr;
		return false;
	}
	return true;
}

void PicoOpenXRExtension::destroy_native_recording_view_space() {
	if (native_recording_view_space && xrDestroySpace_ptr) {
		xrDestroySpace_ptr(native_recording_view_space);
	}
	native_recording_view_space = nullptr;
}

bool PicoOpenXRExtension::ensure_hand_trackers() {
	if (left_hand_tracker != XR_NULL_HAND_TRACKER_EXT && right_hand_tracker != XR_NULL_HAND_TRACKER_EXT) {
		return true;
	}
	if (!resolve_functions() || !hand_tracking_ext || !xrCreateHandTrackerEXT_ptr ||
			!xrDestroyHandTrackerEXT_ptr || !xrLocateHandJointsEXT_ptr || !current_session()) {
		return false;
	}
	destroy_hand_trackers();
	XrHandTrackerCreateInfoEXT left_info{
		XR_TYPE_HAND_TRACKER_CREATE_INFO_EXT,
		nullptr,
		XR_HAND_LEFT_EXT,
		XR_HAND_JOINT_SET_DEFAULT_EXT,
	};
	XrHandTrackerCreateInfoEXT right_info{
		XR_TYPE_HAND_TRACKER_CREATE_INFO_EXT,
		nullptr,
		XR_HAND_RIGHT_EXT,
		XR_HAND_JOINT_SET_DEFAULT_EXT,
	};
	XrResult left_result = xrCreateHandTrackerEXT_ptr(current_session(), &left_info, &left_hand_tracker);
	XrResult right_result = xrCreateHandTrackerEXT_ptr(current_session(), &right_info, &right_hand_tracker);
	if (XR_FAILED(left_result) || XR_FAILED(right_result) ||
			left_hand_tracker == XR_NULL_HAND_TRACKER_EXT ||
			right_hand_tracker == XR_NULL_HAND_TRACKER_EXT) {
		destroy_hand_trackers();
		return false;
	}
	return true;
}

void PicoOpenXRExtension::destroy_hand_trackers() {
	if (left_hand_tracker != XR_NULL_HAND_TRACKER_EXT && xrDestroyHandTrackerEXT_ptr) {
		xrDestroyHandTrackerEXT_ptr(left_hand_tracker);
	}
	if (right_hand_tracker != XR_NULL_HAND_TRACKER_EXT && xrDestroyHandTrackerEXT_ptr) {
		xrDestroyHandTrackerEXT_ptr(right_hand_tracker);
	}
	left_hand_tracker = XR_NULL_HAND_TRACKER_EXT;
	right_hand_tracker = XR_NULL_HAND_TRACKER_EXT;
}

bool PicoOpenXRExtension::wait_future_until_ready(XrFutureEXT future, XrResult &poll_result, int timeout_ms) {
	if (!instance || !xrPollFutureEXT_ptr || future == XR_NULL_FUTURE_EXT) {
		poll_result = XR_ERROR_HANDLE_INVALID;
		return false;
	}
	XrFuturePollInfoEXT poll_info{
		XR_TYPE_FUTURE_POLL_INFO_EXT,
		nullptr,
		future,
	};
	XrFuturePollResultEXT poll_state{
		XR_TYPE_FUTURE_POLL_RESULT_EXT,
		nullptr,
		XR_FUTURE_STATE_PENDING_EXT,
	};
	const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(timeout_ms);
	do {
		poll_result = xrPollFutureEXT_ptr(instance, &poll_info, &poll_state);
		if (XR_FAILED(poll_result)) {
			return false;
		}
		if (poll_state.state == XR_FUTURE_STATE_READY_EXT) {
			return true;
		}
		std::this_thread::sleep_for(std::chrono::milliseconds(1));
	} while (std::chrono::steady_clock::now() < deadline);
	poll_result = XR_ERROR_VALIDATION_FAILURE;
	return false;
}

bool PicoOpenXRExtension::refresh_camera_image_camera_ids() {
	if (!instance || !xrEnumerateAvailableCamerasPICO_ptr || !xrEnumerateCameraPropertyTypesPICO_ptr || !xrGetCameraPropertiesPICO_ptr) {
		last_camera_image_result = XR_ERROR_HANDLE_INVALID;
		return false;
	}

	XrCameraPropertiesPICO camera_properties{
		XR_TYPE_CAMERA_PROPERTIES_PICO,
		nullptr,
		0,
		nullptr,
	};
	XrCameraCapabilitiesPICO camera_capabilities{
		XR_TYPE_CAMERA_CAPABILITIES_PICO,
		nullptr,
		0,
		nullptr,
	};
	XrAvailableCamerasEnumerateInfoPICO enumerate_info{
		XR_TYPE_AVAILABLE_CAMERAS_ENUMERATE_INFO_PICO,
		nullptr,
		&camera_properties,
		&camera_capabilities,
	};

	uint32_t camera_count = 0;
	last_camera_image_result = xrEnumerateAvailableCamerasPICO_ptr(instance, &enumerate_info, 0, &camera_count, nullptr);
	if (XR_FAILED(last_camera_image_result) || camera_count == 0) {
		UtilityFunctions::print("PicoOpenXRExtension camera enumeration failed; using fallback ids left=",
				static_cast<int64_t>(camera_left.camera_id), " right=", static_cast<int64_t>(camera_right.camera_id),
				" result=", last_camera_image_result, " count=", static_cast<int64_t>(camera_count));
		return false;
	}

	std::vector<XrCameraIdPICO> camera_ids(camera_count);
	last_camera_image_result = xrEnumerateAvailableCamerasPICO_ptr(instance, &enumerate_info, camera_count, &camera_count, camera_ids.data());
	if (XR_FAILED(last_camera_image_result) || camera_count == 0) {
		UtilityFunctions::print("PicoOpenXRExtension camera enumeration read failed; using fallback ids left=",
				static_cast<int64_t>(camera_left.camera_id), " right=", static_cast<int64_t>(camera_right.camera_id),
				" result=", last_camera_image_result);
		return false;
	}
	camera_ids.resize(camera_count);

	XrCameraIdPICO left_id = 0;
	XrCameraIdPICO right_id = 0;
	std::vector<XrCameraIdPICO> color_world_ids;
	color_world_ids.reserve(camera_ids.size());

	for (XrCameraIdPICO camera_id : camera_ids) {
		uint32_t property_type_count = 0;
		XrResult result = xrEnumerateCameraPropertyTypesPICO_ptr(instance, camera_id, 0, &property_type_count, nullptr);
		if (XR_FAILED(result) || property_type_count == 0) {
			color_world_ids.push_back(camera_id);
			continue;
		}

		std::vector<XrCameraPropertyTypePICO> property_types(property_type_count);
		result = xrEnumerateCameraPropertyTypesPICO_ptr(instance, camera_id, property_type_count, &property_type_count, property_types.data());
		if (XR_FAILED(result)) {
			color_world_ids.push_back(camera_id);
			continue;
		}
		property_types.resize(property_type_count);

		XrCameraPropertyFacingPICO facing{
			XR_TYPE_CAMERA_PROPERTY_FACING_PICO,
			nullptr,
			XR_CAMERA_FACING_WORLD_PICO,
		};
		XrCameraPropertyPositionPICO position{
			XR_TYPE_CAMERA_PROPERTY_POSITION_PICO,
			nullptr,
			XR_CAMERA_POSITION_UNSPECIFIED_PICO,
		};
		XrCameraPropertyCameraTypePICO camera_type{
			XR_TYPE_CAMERA_PROPERTY_CAMERA_TYPE_PICO,
			nullptr,
			XR_CAMERA_TYPE_PASSTHROUGH_COLOR_PICO,
		};

		bool has_facing = false;
		bool has_position = false;
		bool has_camera_type = false;
		std::vector<XrCameraPropertyBaseHeaderPICO *> property_headers;
		property_headers.reserve(property_types.size());
		for (XrCameraPropertyTypePICO property_type : property_types) {
			switch (property_type) {
				case XR_CAMERA_PROPERTY_TYPE_FACING_PICO:
					has_facing = true;
					property_headers.push_back(reinterpret_cast<XrCameraPropertyBaseHeaderPICO *>(&facing));
					break;
				case XR_CAMERA_PROPERTY_TYPE_POSITION_PICO:
					has_position = true;
					property_headers.push_back(reinterpret_cast<XrCameraPropertyBaseHeaderPICO *>(&position));
					break;
				case XR_CAMERA_PROPERTY_TYPE_CAMERA_TYPE_PICO:
					has_camera_type = true;
					property_headers.push_back(reinterpret_cast<XrCameraPropertyBaseHeaderPICO *>(&camera_type));
					break;
				default:
					break;
			}
		}

		if (!property_headers.empty()) {
			XrCameraPropertiesGetInfoPICO get_info{
				XR_TYPE_CAMERA_PROPERTIES_GET_INFO_PICO,
				nullptr,
				camera_id,
			};
			XrCameraPropertiesPICO properties{
				XR_TYPE_CAMERA_PROPERTIES_PICO,
				nullptr,
				static_cast<uint32_t>(property_headers.size()),
				property_headers.data(),
			};
			result = xrGetCameraPropertiesPICO_ptr(instance, &get_info, &properties);
			if (XR_FAILED(result)) {
				color_world_ids.push_back(camera_id);
				continue;
			}
		}

		const bool world_facing = !has_facing || facing.facing == XR_CAMERA_FACING_WORLD_PICO;
		const bool passthrough_color = !has_camera_type || camera_type.cameraType == XR_CAMERA_TYPE_PASSTHROUGH_COLOR_PICO;
		UtilityFunctions::print("PicoOpenXRExtension camera property id=", static_cast<int64_t>(camera_id),
				" facing=", static_cast<int>(facing.facing),
				" position=", static_cast<int>(position.position),
				" type=", static_cast<int>(camera_type.cameraType));
		if (!world_facing || !passthrough_color) {
			continue;
		}

		color_world_ids.push_back(camera_id);
		if (has_position && position.position == XR_CAMERA_POSITION_LEFT_PICO) {
			left_id = camera_id;
		} else if (has_position && position.position == XR_CAMERA_POSITION_RIGHT_PICO) {
			right_id = camera_id;
		}
	}

	if (left_id == 0 && !color_world_ids.empty()) {
		left_id = color_world_ids[0];
	}
	if (right_id == 0) {
		if (color_world_ids.size() > 1) {
			right_id = color_world_ids[1];
		} else if (camera_ids.size() > 1 && camera_ids[1] != left_id) {
			right_id = camera_ids[1];
		}
	}
	if (left_id != 0) {
		camera_left.camera_id = left_id;
	}
	if (right_id != 0) {
		camera_right.camera_id = right_id;
	}

	UtilityFunctions::print("PicoOpenXRExtension camera ids available=", static_cast<int64_t>(camera_ids.size()),
			" selected left=", static_cast<int64_t>(camera_left.camera_id),
			" right=", static_cast<int64_t>(camera_right.camera_id));
	last_camera_image_result = XR_SUCCESS;
	return true;
}

bool PicoOpenXRExtension::query_camera_image_capabilities(
		XrCameraIdPICO camera_id,
		CameraImageCapabilitySet &capabilities) {
	capabilities = CameraImageCapabilitySet{};
	if (!instance || !xrEnumerateCameraCapabilityTypesPICO_ptr || !xrGetCameraSupportedCapabilitiesPICO_ptr) {
		last_camera_image_result = XR_ERROR_HANDLE_INVALID;
		return false;
	}

	uint32_t type_count = 0;
	last_camera_image_result = xrEnumerateCameraCapabilityTypesPICO_ptr(instance, camera_id, 0, &type_count, nullptr);
	if (XR_FAILED(last_camera_image_result) || type_count == 0) {
		return false;
	}
	std::vector<XrCameraCapabilityTypePICO> capability_types(type_count);
	last_camera_image_result = xrEnumerateCameraCapabilityTypesPICO_ptr(instance, camera_id, type_count, &type_count, capability_types.data());
	if (XR_FAILED(last_camera_image_result)) {
		return false;
	}
	capability_types.resize(type_count);

	XrCameraSupportedCapabilityImageResolutionPICO resolution{
		XR_TYPE_CAMERA_SUPPORTED_CAPABILITY_IMAGE_RESOLUTION_PICO,
		nullptr,
		0,
		0,
		nullptr,
	};
	XrCameraSupportedCapabilityImageFormatPICO format{
		XR_TYPE_CAMERA_SUPPORTED_CAPABILITY_IMAGE_FORMAT_PICO,
		nullptr,
		0,
		0,
		nullptr,
	};
	XrCameraSupportedCapabilityDataTransferTypePICO transfer_type{
		XR_TYPE_CAMERA_SUPPORTED_CAPABILITY_DATA_TRANSFER_TYPE_PICO,
		nullptr,
		0,
		0,
		nullptr,
	};
	XrCameraSupportedCapabilityCameraModelPICO model{
		XR_TYPE_CAMERA_SUPPORTED_CAPABILITY_CAMERA_MODEL_PICO,
		nullptr,
		0,
		0,
		nullptr,
	};
	XrCameraSupportedCapabilityImageFpsPICO fps{
		XR_TYPE_CAMERA_SUPPORTED_CAPABILITY_IMAGE_FPS_PICO,
		nullptr,
		0,
		0,
		nullptr,
	};
	std::vector<XrCameraSupportedCapabilityBaseHeaderPICO *> capability_headers;
	capability_headers.reserve(capability_types.size());
	for (XrCameraCapabilityTypePICO type : capability_types) {
		switch (type) {
			case XR_CAMERA_CAPABILITY_TYPE_IMAGE_RESOLUTION_PICO:
				capability_headers.push_back(reinterpret_cast<XrCameraSupportedCapabilityBaseHeaderPICO *>(&resolution));
				break;
			case XR_CAMERA_CAPABILITY_TYPE_IMAGE_FORMAT_PICO:
				capability_headers.push_back(reinterpret_cast<XrCameraSupportedCapabilityBaseHeaderPICO *>(&format));
				break;
			case XR_CAMERA_CAPABILITY_TYPE_DATA_TRANSFER_TYPE_PICO:
				capability_headers.push_back(reinterpret_cast<XrCameraSupportedCapabilityBaseHeaderPICO *>(&transfer_type));
				break;
			case XR_CAMERA_CAPABILITY_TYPE_CAMERA_MODEL_PICO:
				capability_headers.push_back(reinterpret_cast<XrCameraSupportedCapabilityBaseHeaderPICO *>(&model));
				break;
			case XR_CAMERA_CAPABILITY_TYPE_IMAGE_FPS_PICO:
				capability_headers.push_back(reinterpret_cast<XrCameraSupportedCapabilityBaseHeaderPICO *>(&fps));
				break;
			default:
				break;
		}
	}
	if (capability_headers.empty()) {
		last_camera_image_result = XR_ERROR_VALIDATION_FAILURE;
		return false;
	}

	XrCameraSupportedCapabilitiesGetInfoPICO get_info{
		XR_TYPE_CAMERA_SUPPORTED_CAPABILITIES_GET_INFO_PICO,
		nullptr,
		camera_id,
	};
	XrCameraSupportedCapabilitiesPICO supported{
		XR_TYPE_CAMERA_SUPPORTED_CAPABILITIES_PICO,
		nullptr,
		static_cast<uint32_t>(capability_headers.size()),
		capability_headers.data(),
	};
	last_camera_image_result = xrGetCameraSupportedCapabilitiesPICO_ptr(instance, &get_info, &supported);
	if (XR_FAILED(last_camera_image_result)) {
		return false;
	}

	capabilities.resolutions.resize(resolution.resolutionCountOutput);
	capabilities.formats.resize(format.formatCountOutput);
	capabilities.transfer_types.resize(transfer_type.typeCountOutput);
	capabilities.models.resize(model.modelCountOutput);
	capabilities.fps_values.resize(fps.fpsCountOutput);
	resolution.resolutionCapacityInput = static_cast<uint32_t>(capabilities.resolutions.size());
	resolution.resolutions = capabilities.resolutions.empty() ? nullptr : capabilities.resolutions.data();
	format.formatCapacityInput = static_cast<uint32_t>(capabilities.formats.size());
	format.formats = capabilities.formats.empty() ? nullptr : capabilities.formats.data();
	transfer_type.typeCapacityInput = static_cast<uint32_t>(capabilities.transfer_types.size());
	transfer_type.types = capabilities.transfer_types.empty() ? nullptr : capabilities.transfer_types.data();
	model.modelCapacityInput = static_cast<uint32_t>(capabilities.models.size());
	model.models = capabilities.models.empty() ? nullptr : capabilities.models.data();
	fps.fpsCapacityInput = static_cast<uint32_t>(capabilities.fps_values.size());
	fps.fps = capabilities.fps_values.empty() ? nullptr : capabilities.fps_values.data();

	last_camera_image_result = xrGetCameraSupportedCapabilitiesPICO_ptr(instance, &get_info, &supported);
	if (XR_FAILED(last_camera_image_result)) {
		return false;
	}
	capabilities.resolutions.resize(resolution.resolutionCountOutput);
	capabilities.formats.resize(format.formatCountOutput);
	capabilities.transfer_types.resize(transfer_type.typeCountOutput);
	capabilities.models.resize(model.modelCountOutput);
	capabilities.fps_values.resize(fps.fpsCountOutput);
	last_camera_image_result = XR_SUCCESS;
	return true;
}

Dictionary PicoOpenXRExtension::camera_image_capability_record(
		XrCameraIdPICO camera_id,
		const CameraImageCapabilitySet &capabilities) const {
	Dictionary record;
	record["camera_id"] = static_cast<int64_t>(camera_id);
	Array resolutions;
	for (const XrExtent2Di &resolution : capabilities.resolutions) {
		if (resolution.width <= 0 || resolution.height <= 0) {
			continue;
		}
		Dictionary entry;
		entry["width"] = resolution.width;
		entry["height"] = resolution.height;
		resolutions.push_back(entry);
	}
	PackedInt32Array fps_values;
	for (XrCameraImageFpsPICO fps : capabilities.fps_values) {
		const int value = camera_fps_to_int(fps);
		if (!fps_values.has(value)) {
			fps_values.push_back(value);
		}
	}
	fps_values.sort();
	record["resolutions"] = resolutions;
	record["fps"] = fps_values;
	record["rgba8888"] = capabilities.formats.empty() ||
			contains_value(capabilities.formats, XR_CAMERA_IMAGE_FORMAT_RGBA_8888_PICO);
	record["raw_buffer"] = capabilities.transfer_types.empty() ||
			contains_value(capabilities.transfer_types, XR_CAMERA_DATA_TRANSFER_TYPE_RAW_BUFFER_PICO);
	return record;
}

bool PicoOpenXRExtension::select_camera_image_config(XrCameraIdPICO camera_id, int preferred_width, int preferred_height, int preferred_fps, CameraImageCaptureConfig &config) {
	CameraImageCapabilitySet capabilities;
	if (!query_camera_image_capabilities(camera_id, capabilities)) {
		return false;
	}
	const std::vector<XrExtent2Di> &resolutions = capabilities.resolutions;
	const std::vector<XrCameraImageFormatPICO> &formats = capabilities.formats;
	const std::vector<XrCameraDataTransferTypePICO> &transfer_types = capabilities.transfer_types;
	const std::vector<XrCameraModelPICO> &models = capabilities.models;
	const std::vector<XrCameraImageFpsPICO> &fps_values = capabilities.fps_values;

	bool have_resolution = false;
	uint64_t best_score = std::numeric_limits<uint64_t>::max();
	const bool has_preferred_resolution = preferred_width > 0 && preferred_height > 0;
	const uint64_t preferred_area = has_preferred_resolution ?
			static_cast<uint64_t>(preferred_width) * static_cast<uint64_t>(preferred_height) : 0;
	for (const XrExtent2Di &candidate : resolutions) {
		if (candidate.width <= 0 || candidate.height <= 0) {
			continue;
		}
		// A missing preference is a legacy/pending-state fallback. Select the
		// runtime's first advertised group instead of scoring toward the
		// smallest resolution (the old implicit "Auto" behavior).
		if (!has_preferred_resolution) {
			config.resolution = candidate;
			have_resolution = true;
			break;
		}
		const int64_t width_delta = static_cast<int64_t>(candidate.width) - preferred_width;
		const int64_t height_delta = static_cast<int64_t>(candidate.height) - preferred_height;
		const uint64_t abs_width = width_delta < 0 ? static_cast<uint64_t>(-width_delta) : static_cast<uint64_t>(width_delta);
		const uint64_t abs_height = height_delta < 0 ? static_cast<uint64_t>(-height_delta) : static_cast<uint64_t>(height_delta);
		const uint64_t area = static_cast<uint64_t>(candidate.width) * static_cast<uint64_t>(candidate.height);
		const uint64_t area_delta = area > preferred_area ? area - preferred_area : preferred_area - area;
		const uint64_t score = abs_width * 1000000ULL + abs_height * 1000ULL + area_delta;
		if (!have_resolution || score < best_score) {
			config.resolution = candidate;
			best_score = score;
			have_resolution = true;
		}
	}
	if (!have_resolution) {
		last_camera_image_result = XR_ERROR_VALIDATION_FAILURE;
		return false;
	}

	if (!formats.empty() && !contains_value(formats, XR_CAMERA_IMAGE_FORMAT_RGBA_8888_PICO)) {
		last_camera_image_result = XR_ERROR_VALIDATION_FAILURE;
		return false;
	}
	if (!transfer_types.empty() && !contains_value(transfer_types, XR_CAMERA_DATA_TRANSFER_TYPE_RAW_BUFFER_PICO)) {
		last_camera_image_result = XR_ERROR_VALIDATION_FAILURE;
		return false;
	}
	config.format = XR_CAMERA_IMAGE_FORMAT_RGBA_8888_PICO;
	config.transfer_type = XR_CAMERA_DATA_TRANSFER_TYPE_RAW_BUFFER_PICO;
	if (!models.empty()) {
		config.model = contains_value(models, XR_CAMERA_MODEL_PINHOLE_PICO) ? XR_CAMERA_MODEL_PINHOLE_PICO : models.front();
	}
	if (!fps_values.empty()) {
		const XrCameraImageFpsPICO preferred = preferred_fps >= 60 ? XR_CAMERA_IMAGE_FPS_60_PICO : XR_CAMERA_IMAGE_FPS_30_PICO;
		if (contains_value(fps_values, preferred)) {
			config.fps = preferred;
		} else if (contains_value(fps_values, XR_CAMERA_IMAGE_FPS_30_PICO)) {
			config.fps = XR_CAMERA_IMAGE_FPS_30_PICO;
		} else {
			config.fps = fps_values.front();
		}
	}

	UtilityFunctions::print("PicoOpenXRExtension camera config camera=", static_cast<int64_t>(camera_id),
			" requested=", preferred_width, "x", preferred_height, "@", preferred_fps,
			" selected=", config.resolution.width, "x", config.resolution.height, "@", camera_fps_to_int(config.fps),
			" caps=", static_cast<int64_t>(resolutions.size()), "/", static_cast<int64_t>(formats.size()), "/",
			static_cast<int64_t>(transfer_types.size()), "/", static_cast<int64_t>(models.size()), "/", static_cast<int64_t>(fps_values.size()));
	last_camera_image_result = XR_SUCCESS;
	return true;
}

bool PicoOpenXRExtension::start_camera_image_eye(CameraImageEyeState &eye_state, const CameraImageCaptureConfig &config) {
	XrCameraDeviceCreateInfoPICO device_info{
		XR_TYPE_CAMERA_DEVICE_CREATE_INFO_PICO,
		nullptr,
		eye_state.camera_id,
	};
	XrFutureEXT future = XR_NULL_FUTURE_EXT;
	last_camera_image_result = xrCreateCameraDeviceAsyncPICO_ptr(instance, &device_info, &future);
	if (XR_FAILED(last_camera_image_result)) {
		eye_state.last_result = last_camera_image_result;
		return false;
	}
	if (!wait_future_until_ready(future, last_camera_image_result)) {
		eye_state.last_result = last_camera_image_result;
		return false;
	}
	XrCreateCameraDeviceCompletionPICO device_completion{
		XR_TYPE_CREATE_CAMERA_DEVICE_COMPLETION_PICO,
		nullptr,
		XR_ERROR_VALIDATION_FAILURE,
		XR_NULL_CAMERA_DEVICE_PICO,
	};
	last_camera_image_result = xrCreateCameraDeviceCompletePICO_ptr(instance, future, &device_completion);
	if (XR_FAILED(last_camera_image_result) || XR_FAILED(device_completion.futureResult) || !device_completion.device) {
		eye_state.last_result = XR_FAILED(last_camera_image_result) ? last_camera_image_result : device_completion.futureResult;
		last_camera_image_result = eye_state.last_result;
		return false;
	}
	eye_state.device = device_completion.device;

	XrCameraCapabilityImageResolutionPICO resolution{
		XR_TYPE_CAMERA_CAPABILITY_IMAGE_RESOLUTION_PICO,
		nullptr,
		config.resolution,
	};
	XrCameraCapabilityImageFormatPICO format{
		XR_TYPE_CAMERA_CAPABILITY_IMAGE_FORMAT_PICO,
		nullptr,
		config.format,
	};
	XrCameraCapabilityDataTransferTypePICO transfer{
		XR_TYPE_CAMERA_CAPABILITY_DATA_TRANSFER_TYPE_PICO,
		nullptr,
		config.transfer_type,
	};
	XrCameraCapabilityCameraModelPICO model{
		XR_TYPE_CAMERA_CAPABILITY_CAMERA_MODEL_PICO,
		nullptr,
		config.model,
	};
	XrCameraCapabilityImageFpsPICO capture_fps{
		XR_TYPE_CAMERA_CAPABILITY_IMAGE_FPS_PICO,
		nullptr,
		config.fps,
	};
	std::vector<const XrCameraCapabilityBaseHeaderPICO *> configs{
		reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&resolution),
		reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&format),
		reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&transfer),
		reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&model),
		reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&capture_fps),
	};
	XrCameraCaptureSessionCreateInfoPICO session_info{
		XR_TYPE_CAMERA_CAPTURE_SESSION_CREATE_INFO_PICO,
		nullptr,
		eye_state.device,
		static_cast<uint32_t>(configs.size()),
		configs.data(),
	};
	future = XR_NULL_FUTURE_EXT;
	last_camera_image_result = xrCreateCameraCaptureSessionAsyncPICO_ptr(current_session(), &session_info, &future);
	if (XR_FAILED(last_camera_image_result)) {
		eye_state.last_result = last_camera_image_result;
		return false;
	}
	if (!wait_future_until_ready(future, last_camera_image_result)) {
		eye_state.last_result = last_camera_image_result;
		return false;
	}
	XrCreateCameraCaptureSessionCompletionPICO session_completion{
		XR_TYPE_CREATE_CAMERA_CAPTURE_SESSION_COMPLETION_PICO,
		nullptr,
		XR_ERROR_VALIDATION_FAILURE,
		XR_NULL_CAMERA_CAPTURE_SESSION_PICO,
	};
	last_camera_image_result = xrCreateCameraCaptureSessionCompletePICO_ptr(current_session(), future, &session_completion);
	if (XR_FAILED(last_camera_image_result) || XR_FAILED(session_completion.futureResult) || !session_completion.captureSession) {
		eye_state.last_result = XR_FAILED(last_camera_image_result) ? last_camera_image_result : session_completion.futureResult;
		last_camera_image_result = eye_state.last_result;
		return false;
	}
	eye_state.capture_session = session_completion.captureSession;
	eye_state.width = config.resolution.width;
	eye_state.height = config.resolution.height;
	eye_state.fps = camera_fps_to_int(config.fps);

	XrCameraIntrinsicsPICO intrinsics{
		XR_TYPE_CAMERA_INTRINSICS_PICO,
		nullptr,
		{},
		{},
		{},
	};
	const XrResult intrinsics_result = xrGetCameraIntrinsicsPICO_ptr(eye_state.capture_session, &intrinsics);
	XrCameraExtrinsicsPICO extrinsics{
		XR_TYPE_CAMERA_EXTRINSICS_PICO,
		nullptr,
		{ { 0.0f, 0.0f, 0.0f, 1.0f }, { 0.0f, 0.0f, 0.0f } },
	};
	const XrResult extrinsics_result = xrGetCameraExtrinsicsPICO_ptr(eye_state.capture_session, &extrinsics);
	eye_state.metadata = camera_metadata_from_session(eye_state, intrinsics_result, intrinsics, extrinsics_result, extrinsics);
	eye_state.intrinsics = intrinsics;
	eye_state.extrinsics = extrinsics;
	eye_state.calibration_valid = XR_SUCCEEDED(intrinsics_result) && XR_SUCCEEDED(extrinsics_result);

	XrCameraCaptureBeginInfoPICO begin_info{
		XR_TYPE_CAMERA_CAPTURE_BEGIN_INFO_PICO,
		nullptr,
	};
	last_camera_image_result = xrBeginCameraCapturePICO_ptr(eye_state.capture_session, &begin_info);
	eye_state.last_result = last_camera_image_result;
	if (XR_FAILED(last_camera_image_result)) {
		return false;
	}
	eye_state.active = true;
	eye_state.last_capture_time = 0;
	return true;
}

void PicoOpenXRExtension::stop_camera_image_eye(CameraImageEyeState &eye_state) {
	if (eye_state.capture_session && xrEndCameraCapturePICO_ptr && eye_state.active) {
		xrEndCameraCapturePICO_ptr(eye_state.capture_session);
	}
	if (eye_state.capture_session && xrDestroyCameraCaptureSessionPICO_ptr) {
		xrDestroyCameraCaptureSessionPICO_ptr(eye_state.capture_session);
	}
	if (eye_state.device && xrDestroyCameraDevicePICO_ptr) {
		xrDestroyCameraDevicePICO_ptr(eye_state.device);
	}
	eye_state.device = XR_NULL_CAMERA_DEVICE_PICO;
	eye_state.capture_session = XR_NULL_CAMERA_CAPTURE_SESSION_PICO;
	eye_state.last_capture_time = 0;
	eye_state.width = 0;
	eye_state.height = 0;
	eye_state.fps = 0;
	eye_state.active = false;
	eye_state.metadata.clear();
	eye_state.calibration_valid = false;
	eye_state.intrinsics = XrCameraIntrinsicsPICO{};
	eye_state.extrinsics = XrCameraExtrinsicsPICO{};
}

Dictionary PicoOpenXRExtension::camera_metadata_from_session(const CameraImageEyeState &eye_state, XrResult intrinsics_result, const XrCameraIntrinsicsPICO &intrinsics, XrResult extrinsics_result, const XrCameraExtrinsicsPICO &extrinsics) const {
	Dictionary metadata;
	metadata["source"] = XR_PICO_CAMERA_IMAGE_EXTENSION_NAME;
	metadata["camera_id"] = static_cast<int64_t>(eye_state.camera_id);
	metadata["eye"] = String(eye_state.eye);
	metadata["width"] = eye_state.width;
	metadata["height"] = eye_state.height;
	metadata["fps"] = eye_state.fps;
	metadata["image_format"] = "rgba8888";
	metadata["transfer_type"] = "raw_buffer";
	metadata["camera_model"] = "pinhole";
	metadata["sensor_timestamp_source"] = "openxr_xr_time";

	Array intrinsics_array;
	intrinsics_array.append(intrinsics.focalLength.x);
	intrinsics_array.append(intrinsics.focalLength.y);
	intrinsics_array.append(intrinsics.principalPoint.x);
	intrinsics_array.append(intrinsics.principalPoint.y);
	metadata["lens_intrinsic_calibration"] = intrinsics_array;
	metadata["lens_distortion"] = Array();

	Array rotation;
	rotation.append(extrinsics.pose.orientation.x);
	rotation.append(extrinsics.pose.orientation.y);
	rotation.append(extrinsics.pose.orientation.z);
	rotation.append(extrinsics.pose.orientation.w);
	metadata["lens_pose_rotation"] = rotation;
	Array translation;
	translation.append(extrinsics.pose.position.x);
	translation.append(extrinsics.pose.position.y);
	translation.append(extrinsics.pose.position.z);
	metadata["lens_pose_translation"] = translation;

	Dictionary openxr;
	openxr["intrinsics_result"] = intrinsics_result;
	openxr["extrinsics_result"] = extrinsics_result;
	openxr["fov_x"] = intrinsics.fov.x;
	openxr["fov_y"] = intrinsics.fov.y;
	openxr["focal_length_x"] = intrinsics.focalLength.x;
	openxr["focal_length_y"] = intrinsics.focalLength.y;
	openxr["principal_point_x"] = intrinsics.principalPoint.x;
	openxr["principal_point_y"] = intrinsics.principalPoint.y;
	metadata["openxr_camera_image"] = openxr;
	return metadata;
}

void PicoOpenXRExtension::refresh_camera_image_info() {
	Dictionary info;
	info["extension"] = XR_PICO_CAMERA_IMAGE_EXTENSION_NAME;
	info["supported"] = camera_image_ext;
	info["future_supported"] = future_ext;
	info["session_created"] = current_session() != nullptr;
	info["active"] = camera_image_capture_active;
	info["stereo"] = camera_image_stereo;
	info["width"] = camera_image_width;
	info["height"] = camera_image_height;
	info["fps"] = camera_image_fps;
	info["result"] = last_camera_image_result;
	info["left"] = camera_left.metadata.duplicate(true);
	info["right"] = camera_right.metadata.duplicate(true);
	cached_camera_image_info = info;
}

void PicoOpenXRExtension::reset_camera_image_state() {
	camera_image_capture_active = false;
	camera_pump_next_eye = 0;
	camera_left.active = false;
	camera_right.active = false;
	camera_left.last_capture_time = 0;
	camera_right.last_capture_time = 0;
}

bool PicoOpenXRExtension::ensure_body_tracker(const Dictionary &bone_lengths) {
	if (body_tracker != XR_NULL_BODY_TRACKER_BD) {
		return true;
	}
	if (!resolve_functions() || !bd_body_tracking_ext || !xrCreateBodyTrackerBD_ptr || !xrLocateBodyJointsBD_ptr || !current_session()) {
		return false;
	}
	if (system_body_tracking_properties.supportsBodyTracking != XR_TRUE) {
		return false;
	}
	XrBodyBoneLengthPICO bone_length = body_bone_length_from_dict(bone_lengths);
	XrBodyTrackerCreateInfoBD create_info{
		XR_TYPE_BODY_TRACKER_CREATE_INFO_BD,
		has_nonzero_bone_length(bone_length) ? static_cast<const void *>(&bone_length) : nullptr,
		XR_BODY_JOINT_SET_FULL_BODY_JOINTS_BD,
	};
	last_body_create_result = xrCreateBodyTrackerBD_ptr(current_session(), &create_info, &body_tracker);
	if (XR_FAILED(last_body_create_result)) {
		body_tracker = XR_NULL_BODY_TRACKER_BD;
		return false;
	}
	calibration_monitor_body_active.store(true);
	return true;
}

void PicoOpenXRExtension::destroy_body_tracker() {
	// An intentional recorder/mode stop is not a hardware disconnection.
	calibration_monitor_body_active.store(false);
	{
		std::lock_guard<std::mutex> lock(calibration_mutex);
		monitor_body_ready = false;
	}
	if (body_tracker != XR_NULL_BODY_TRACKER_BD && xrDestroyBodyTrackerBD_ptr) {
		xrDestroyBodyTrackerBD_ptr(body_tracker);
	}
	body_tracker = XR_NULL_BODY_TRACKER_BD;
}

bool PicoOpenXRExtension::refresh_external_camera_info() {
	Dictionary info;
	info["extension"] = XR_PICO_EXTERNAL_CAMERA_EXTENSION_NAME;
	info["supported"] = external_camera_ext;
	info["session_created"] = current_session() != nullptr;
	info["result"] = XR_ERROR_HANDLE_INVALID;
	if (!resolve_functions() || !external_camera_ext || !xrGetExternalCameraInfoPICO_ptr || !current_session()) {
		cached_external_camera_info = info;
		return false;
	}
	XrExternalCameraParameterPICO camera_info{
		XR_TYPE_EXTERNAL_CAMERA_PARAMETER_PICO,
		nullptr,
		0,
		0,
		0.0f,
	};
	last_external_camera_result = xrGetExternalCameraInfoPICO_ptr(current_session(), &camera_info);
	info["result"] = last_external_camera_result;
	info["width"] = camera_info.width;
	info["height"] = camera_info.height;
	info["fov"] = camera_info.fov;
	info["available"] = XR_SUCCEEDED(last_external_camera_result);
	cached_external_camera_info = info;
	return XR_SUCCEEDED(last_external_camera_result);
}

XrSession PicoOpenXRExtension::current_session() const {
	return session;
}

XrSpace PicoOpenXRExtension::current_play_space() const {
	Ref<OpenXRAPIExtension> api = const_cast<PicoOpenXRExtension *>(this)->get_openxr_api();
	if (api.is_null()) {
		return nullptr;
	}
	return reinterpret_cast<XrSpace>(api->get_play_space());
}

XrTime PicoOpenXRExtension::current_display_time() const {
	Ref<OpenXRAPIExtension> api = const_cast<PicoOpenXRExtension *>(this)->get_openxr_api();
	if (api.is_null()) {
		return 0;
	}
	return static_cast<XrTime>(api->get_predicted_display_time());
}

int64_t PicoOpenXRExtension::get_predicted_display_time_ns() const {
	return static_cast<int64_t>(current_display_time());
}

Transform3D PicoOpenXRExtension::transform_from_pose(const XrPosef &pose) const {
	const Quaternion q = quaternion_from_xr(pose.orientation);
	const Basis basis(q);
	const Vector3 origin(pose.position.x, pose.position.y, pose.position.z);
	return Transform3D(basis, origin);
}

Dictionary PicoOpenXRExtension::probe_view_space_pose() {
	Dictionary result;
	if (!session || !xrCreateReferenceSpace_ptr || !xrLocateSpace_ptr || !xrDestroySpace_ptr) {
		result["available"] = false;
		result["reason"] = "session_or_proc_unresolved";
		PROBE_LOG("probe unavailable: session=%p createRef=%p locate=%p destroy=%p",
				(void *)session, (void *)xrCreateReferenceSpace_ptr,
				(void *)xrLocateSpace_ptr, (void *)xrDestroySpace_ptr);
		return result;
	}
	const XrSpace base = current_play_space();
	const XrTime now = current_display_time();
	if (!base || now == 0) {
		result["available"] = false;
		result["reason"] = "play_space_or_time_unavailable";
		return result;
	}

	XrReferenceSpaceCreateInfo create_info{
		XR_TYPE_REFERENCE_SPACE_CREATE_INFO,
		nullptr,
		XR_REFERENCE_SPACE_TYPE_VIEW,
		{ { 0.0f, 0.0f, 0.0f, 1.0f }, { 0.0f, 0.0f, 0.0f } },
	};
	XrSpace view_space = nullptr;
	XrResult create_result = xrCreateReferenceSpace_ptr(session, &create_info, &view_space);
	if (XR_FAILED(create_result) || !view_space) {
		result["available"] = false;
		result["reason"] = "xrCreateReferenceSpace_failed";
		result["xr_result"] = static_cast<int>(create_result);
		return result;
	}

	XrSpaceLocation location{
		XR_TYPE_SPACE_LOCATION,
		nullptr,
		0,
		{ { 0.0f, 0.0f, 0.0f, 1.0f }, { 0.0f, 0.0f, 0.0f } },
	};
	XrResult locate_result = xrLocateSpace_ptr(view_space, base, now, &location);
	xrDestroySpace_ptr(view_space);

	const bool pose_valid =
			XR_SUCCEEDED(locate_result) &&
			(location.locationFlags & XR_SPACE_LOCATION_POSITION_VALID_BIT) &&
			(location.locationFlags & XR_SPACE_LOCATION_ORIENTATION_VALID_BIT);

	result["available"] = pose_valid;
	result["xr_result"] = static_cast<int>(locate_result);
	result["location_flags"] = static_cast<int64_t>(location.locationFlags);
	result["predicted_display_time"] = static_cast<int64_t>(now);
	result["transform"] = transform_from_pose(location.pose);
	result["position"] = vector3_record(Vector3(location.pose.position.x, location.pose.position.y, location.pose.position.z));
	result["rotation"] = quaternion_record(quaternion_from_xr(location.pose.orientation));

	// Always echo to logcat so we never have to rely on Godot's stdout being
	// captured by the Android runtime (it isn't, on Pico). This is the line the
	// `make log` pipeline picks up via the "Operator-PROBE" tag.
	PROBE_LOG("xrLocateSpace(VIEW, play) valid=%d flags=0x%llx xr_result=%d t=%lld pos=(%.4f, %.4f, %.4f) quat_xyzw=(%.4f, %.4f, %.4f, %.4f)",
			pose_valid ? 1 : 0,
			(unsigned long long)location.locationFlags,
			(int)locate_result,
			(long long)now,
			location.pose.position.x, location.pose.position.y, location.pose.position.z,
			location.pose.orientation.x, location.pose.orientation.y,
			location.pose.orientation.z, location.pose.orientation.w);
	return result;
}

void PicoOpenXRExtension::log_head_pose_comparison(const Transform3D &godot_head_transform) {
	const Vector3 p = godot_head_transform.origin;
	const Quaternion q = godot_head_transform.basis.get_rotation_quaternion();
	PROBE_LOG("godot.XRCamera3D.global_transform pos=(%.4f, %.4f, %.4f) quat_xyzw=(%.4f, %.4f, %.4f, %.4f)",
			p.x, p.y, p.z, q.x, q.y, q.z, q.w);

	// Inline second probe so the delta is on a single timeline. Reuses the
	// publicly-bound probe so we don't duplicate the xrLocateSpace call.
	Dictionary probe = probe_view_space_pose();
	if (bool(probe.get("available", false))) {
		Transform3D t = probe.get("transform", Transform3D());
		Vector3 dp = p - t.origin;
		PROBE_LOG("delta godot_camera - xrLocateSpace_VIEW = (%.4f, %.4f, %.4f)  |delta|=%.4f",
				dp.x, dp.y, dp.z, dp.length());
	}
}

Dictionary PicoOpenXRExtension::pose_record(const XrPosef &pose) const {
	const Transform3D transform = transform_from_pose(pose);
	Dictionary record;
	record["position"] = vector3_record(transform.origin);
	record["rotation"] = quaternion_record(quaternion_from_xr(pose.orientation));
	record["transform"] = transform;
	return record;
}

Dictionary PicoOpenXRExtension::vector3_record(const Vector3 &value) const {
	Dictionary record;
	record["x"] = value.x;
	record["y"] = value.y;
	record["z"] = value.z;
	return record;
}

Dictionary PicoOpenXRExtension::xr_vector3_record(const XrVector3f &value) const {
	Dictionary record;
	record["x"] = value.x;
	record["y"] = value.y;
	record["z"] = value.z;
	return record;
}

Dictionary PicoOpenXRExtension::quaternion_record(const Quaternion &value) const {
	Dictionary record;
	record["x"] = value.x;
	record["y"] = value.y;
	record["z"] = value.z;
	record["w"] = value.w;
	return record;
}

void PicoOpenXRExtension::add_motion_tracker_id(XrMotionTrackerIdPICO tracker_id) {
	if (tracker_id == 0 || has_motion_tracker_id(tracker_id)) {
		return;
	}
	motion_tracker_ids.append(tracker_id_to_variant(tracker_id));
}

void PicoOpenXRExtension::remove_motion_tracker_id(XrMotionTrackerIdPICO tracker_id) {
	for (int i = motion_tracker_ids.size() - 1; i >= 0; --i) {
		if (static_cast<XrMotionTrackerIdPICO>(int64_t(motion_tracker_ids[i])) == tracker_id) {
			motion_tracker_ids.remove_at(i);
		}
	}
}

bool PicoOpenXRExtension::has_motion_tracker_id(XrMotionTrackerIdPICO tracker_id) const {
	for (int i = 0; i < motion_tracker_ids.size(); ++i) {
		if (static_cast<XrMotionTrackerIdPICO>(int64_t(motion_tracker_ids[i])) == tracker_id) {
			return true;
		}
	}
	return false;
}

XrBodyBoneLengthPICO PicoOpenXRExtension::body_bone_length_from_dict(const Dictionary &bone_lengths) const {
	XrBodyBoneLengthPICO bone_length{
		XR_TYPE_BODY_BONE_LENGTH_PICO,
		nullptr,
		dict_float(bone_lengths, "head"),
		dict_float(bone_lengths, "neck"),
		dict_float(bone_lengths, "torso"),
		dict_float(bone_lengths, "hip"),
		dict_float(bone_lengths, "upper_leg"),
		dict_float(bone_lengths, "lower_leg"),
		dict_float(bone_lengths, "foot"),
		dict_float(bone_lengths, "shoulder"),
		dict_float(bone_lengths, "upper_arm"),
		dict_float(bone_lengths, "lower_arm"),
		dict_float(bone_lengths, "hand"),
	};
	return bone_length;
}

bool PicoOpenXRExtension::has_nonzero_bone_length(const XrBodyBoneLengthPICO &bone_length) const {
	return bone_length.headBoneLength > 0.0f ||
			bone_length.neckBoneLength > 0.0f ||
			bone_length.torsoBoneLength > 0.0f ||
			bone_length.hipBoneLength > 0.0f ||
			bone_length.upperBoneLength > 0.0f ||
			bone_length.lowerBoneLength > 0.0f ||
			bone_length.footBoneLength > 0.0f ||
			bone_length.shoulderBoneLength > 0.0f ||
			bone_length.upperArmBoneLength > 0.0f ||
			bone_length.lowerArmBoneLength > 0.0f ||
			bone_length.handBoneLength > 0.0f;
}
