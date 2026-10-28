extends RefCounted

const OPERATOR_INPUT_PLUGIN_SINGLETON := &"OperatorInputPlugin"


static func quit(tree: SceneTree) -> void:
	var plugin: Object = null
	if OS.has_feature("android") and Engine.has_singleton(OPERATOR_INPUT_PLUGIN_SINGLETON):
		plugin = Engine.get_singleton(OPERATOR_INPUT_PLUGIN_SINGLETON)
	_quit_with_plugin(tree, plugin)


static func _quit_with_plugin(tree: SceneTree, plugin: Object) -> void:
	if plugin != null:
		var accepted: Variant = plugin.call("quit_application")
		if accepted is bool and accepted:
			return
	tree.quit()
