extends Node
## Process-wide Android permission UI. Source components still decide which
## permissions they need; the Android bridge serializes their runtime permission dialogs.
signal permission_result(permission: String, granted: bool)

var _plugin: Object
var _settled: Dictionary = {}


func _ready() -> void:
	if OS.get_name() != "Android" or not Engine.has_singleton("OperatorPermissionsPlugin"):
		return
	_plugin = Engine.get_singleton("OperatorPermissionsPlugin")
	_plugin.connect("permission_result", _on_permission_result)
	_plugin.call("request_xr_permissions")
	var xr := XRServer.find_interface("OpenXR")
	if xr != null:
		xr.connect("session_begun", _on_xr_ready)
		xr.connect("session_focussed", _on_xr_ready)


func request_runtime(permissions: PackedStringArray) -> void:
	if _plugin != null:
		for permission in permissions:
			if not _settled.has(permission):
				_settled[permission] = false
		_plugin.call("request_runtime_permissions", permissions)


func is_pending(permission: String) -> bool:
	return _settled.has(permission) and not bool(_settled[permission])


func request_camera(provider: Object) -> void:
	if _plugin == null:
		provider.call("requestCameraPermission")
		return
	var permissions: PackedStringArray = provider.call("getRequiredCameraPermissions")
	request_runtime(permissions)


func request_audio() -> void:
	request_runtime(PackedStringArray(["android.permission.RECORD_AUDIO"]))


func _on_xr_ready() -> void:
	# Scene handlers configure VST before the native queue opens permission UI.
	_plugin.call("set_xr_ready")


func _on_permission_result(permission: String, granted: bool) -> void:
	_settled[permission] = true
	permission_result.emit(permission, granted)
