@tool
extends EditorPlugin

const DialogueEditorPanel := preload("res://addons/dialogue_editor/dialogue_editor_panel.gd")
var _panel: Control

func _enter_tree() -> void:
    _panel = DialogueEditorPanel.new()
	_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	EditorInterface.get_editor_main_screen().add_child(_panel)
	_make_visible(false)

func _exit_tree() -> void:
	if _panel:
		_panel.queue_free()

func _has_main_screen() -> bool:
	return true

func _make_visible(visible: bool) -> void:
	if _panel:
		_panel.visible = visible

func _get_plugin_name() -> String:
	return "Dialogue"

func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon(&"Script", &"EditorIcons")

# Allows designers to double click dialogue in the dialogue/<id>.json in FileSystem to open
func _handles(object: Object) -> bool:
	return object is JSON and object.resource_path.begins_with("res://dialogue/")

func _edit(object: Object) -> void:
	if object:
		_panel.open_file(object.resource_path)

# Add saving to the tool
func _save_external_data() -> void:
	_panel.save_if_dirty()

func _get_unsaved_status(for_scene: String) -> String:
	if for_scene == "" and _panel.has_unsaved():
		return "Save changes to %s before closing?" % _panel.current_path().get_file()
	return ""