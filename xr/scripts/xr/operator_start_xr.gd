@tool
class_name OperatorStartXR
extends XRToolsStartXR

const PICO_HAND_TRACKING_PERMISSION := "com.picovr.permission.HAND_TRACKING"

var _passthrough_requested := false


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_passthrough_requested = enable_passthrough
	if _requires_pico_hand_permission(
			OS.get_name(),
			OS.has_feature("pico"),
			bool(ProjectSettings.get_setting_with_override("xr/openxr/extensions/hand_tracking")),
			OS.get_granted_permissions()
	):
		# Queue the request, but start XR/VST before showing system permission UI.
		# Waiting for SceneTree's result before rendering can strand PICO's dialog
		# and leaves the user in a black background on a fresh install.
		SystemPermissions.request_runtime(PackedStringArray([PICO_HAND_TRACKING_PERMISSION]))
	_initialize()


func _on_openxr_session_begun() -> void:
	super._on_openxr_session_begun()
	_restore_passthrough()


func _on_openxr_focused_state() -> void:
	super._on_openxr_focused_state()
	_restore_passthrough()


func _restore_passthrough() -> void:
	if not _passthrough_requested or xr_interface == null:
		return
	# PICO restarts the XR session when system permission activities close.
	# Reapply VST before advancing to another dialog or returning to the UI.
	if xr_interface.is_passthrough_supported():
		enable_passthrough = true
	if xr_interface.get_supported_environment_blend_modes().has(XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND):
		xr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
		get_xr_viewport().transparent_bg = true


static func _requires_pico_hand_permission(
		platform_name: String,
		pico_build: bool,
		hand_tracking_enabled: bool,
		granted_permissions: PackedStringArray
) -> bool:
	return platform_name == "Android" \
			and pico_build \
			and hand_tracking_enabled \
			and not granted_permissions.has(PICO_HAND_TRACKING_PERMISSION)
