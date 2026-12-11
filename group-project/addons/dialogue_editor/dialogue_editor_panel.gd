@tool
extends VBoxContainer
## The Dialogue editor's main screen: pick a character, edit dialogue/<id>.json as a graph of
## sections, Check, Save. Reads and writes the format in dialogue/README.md, plus an "_editor" key
## with node positions that DialogueRunner never reads.

const SectionNode := preload("res://addons/dialogue_editor/section_node.gd")
const Validator := preload("res://addons/dialogue_editor/dialogue_validator.gd")
const DIALOGUE_FOLDER := "res://dialogue/"
const CHARACTER_FOLDER := "res://entities/characters/"
const PROBLEM_COLOR := Color(1.0, 0.55, 0.5)

var _graph := GraphEdit.new()
var _file_pick := OptionButton.new()
var _status := Label.new()
var _problems := ItemList.new()
var _discard := ConfirmationDialog.new()
var _path := ""
var _pending_path := ""
var _dirty := false
var _speakers: PackedStringArray = []
var _ids: PackedStringArray = []


func _ready() -> void:
	size_flags_vertical = SIZE_EXPAND_FILL
	var bar := HBoxContainer.new()
	add_child(bar)
	_file_pick.item_selected.connect(_on_file_picked)
	bar.add_child(_file_pick)
	_add_button(bar, "New section", _on_new_section)
	_add_button(bar, "Check", check)
	_add_button(bar, "Save", save)
	_add_button(bar, "Reload", _on_reload)
	bar.add_child(_status)

	_graph.size_flags_vertical = SIZE_EXPAND_FILL
	_graph.right_disconnects = true
	_graph.connection_request.connect(_on_connect)
	_graph.disconnection_request.connect(_on_disconnect)
	_graph.connection_to_empty.connect(_on_connect_to_empty)
	_graph.delete_nodes_request.connect(_on_delete_nodes)
	_graph.end_node_move.connect(_mark_dirty)
	add_child(_graph)

	_problems.custom_minimum_size.y = 90
	add_child(_problems)

	_discard.dialog_text = "Discard unsaved dialogue changes?"
	_discard.confirmed.connect(_on_discard_confirmed)
	_discard.canceled.connect(_select_current)
	add_child(_discard)
	refresh_picker()


# -- files -------------------------------------------------------------------------------------

## Character ids (entities/characters/*.tres) plus any existing dialogue/*.json, and speaker names.
func refresh_picker() -> void:
	var ids := {"default": true}
	_speakers = []
	for file in DirAccess.get_files_at(CHARACTER_FOLDER):
		if file.get_extension() != "tres":
			continue
		ids[file.get_basename()] = true
		var character := load(CHARACTER_FOLDER + file)
		var display_name := String(character.get("display_name")) if character else ""
		if display_name != "" and not _speakers.has(display_name):
			_speakers.append(display_name)
	for file in DirAccess.get_files_at(DIALOGUE_FOLDER):
		if file.get_extension() == "json":
			ids[file.get_basename()] = true
	_ids = PackedStringArray(ids.keys())
	_ids.sort()
	_file_pick.clear()
	for id in _ids:
		_file_pick.add_item(id if FileAccess.file_exists(_path_for(id)) else id + "  (no file yet)")
	_select_current()


func open_file(path: String, force := false) -> void:
	if _dirty and not force:
		if path == _path:
			return  # already open
		_pending_path = path
		_discard.popup_centered()
		return
	var data: Variant = {"start": [{"say": ""}]}
	if FileAccess.file_exists(path):
		data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary:
			_show(["%s isn't a JSON object; fix it in a text editor first" % path.get_file()])
			_select_current()
			return
	_path = path
	load_data(data)
	_dirty = false
	_select_current()
	_update_status()
	var problems := Validator.check(data, path.get_file())
	if _comparable(to_data()) != _comparable(data):
		problems.push_front("Saving will drop or rewrite parts of %s the editor can't show" % path.get_file())
	_show(problems)


func save() -> void:
	if _path == "":
		return
	var blockers := _structure_problems()
	if not blockers.is_empty():
		blockers.push_front("Not saved. Fix these first, or part of the dialogue would be lost:")
		_show(blockers)
		return
	var file := FileAccess.open(_path, FileAccess.WRITE)
	if file == null:
		_show(["Couldn't write %s (error %d)" % [_path, FileAccess.get_open_error()]])
		return
	file.store_string(JSON.stringify(to_data(), "  ", false) + "\n")
	file.close()
	_dirty = false
	if Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().update_file(_path)
	refresh_picker()
	_update_status()
	check()  # saved either way, but show what's still wrong


func save_if_dirty() -> void:
	if _dirty:
		save()


func has_unsaved() -> bool:
	return _dirty


func current_path() -> String:
	return _path


func check() -> void:
	var problems := _structure_problems()
	problems.append_array(Validator.check(to_data(), _path.get_file()))
	_show(problems)


# -- JSON <-> graph ----------------------------------------------------------------------------

func load_data(data: Dictionary) -> void:
	_clear()
	var editor: Variant = data.get(Validator.EDITOR_KEY, {})
	var positions: Dictionary = editor.get("positions", {}) if editor is Dictionary else {}
	var nodes := {}
	var i := 0
	for section: String in data:
		if section == Validator.EDITOR_KEY or not data[section] is Array:
			continue
		var at: Variant = positions.get(section, [(i % 4) * 440.0, floorf(i / 4.0) * 380.0])
		nodes[section] = _new_section(Vector2(at[0], at[1]), section)
		i += 1
	var resolve := func(target: String) -> StringName:
		return nodes[target].name if nodes.has(target) else &""
	for section: String in nodes:
		nodes[section].load_steps(data[section], resolve)
	_redraw_connections()
	# Start the view clear of the graph's own toolbar.
	_graph.set_deferred("scroll_offset", Vector2(-40, -80))


func to_data() -> Dictionary:
	var sections := _sections()
	var names := {}
	for node in sections:
		names[node.name] = node.section_name()
	var name_of := func(node_name: StringName) -> String:
		return names.get(node_name, "")
	var ordered := sections.filter(func(n) -> bool: return n.section_name() == "start")
	ordered.append_array(sections.filter(func(n) -> bool: return n.section_name() != "start"))
	var data := {}
	var positions := {}
	for node in ordered:
		data[node.section_name()] = node.to_steps(name_of)
		positions[node.section_name()] = [roundi(node.position_offset.x), roundi(node.position_offset.y)]
	data[Validator.EDITOR_KEY] = {"positions": positions}
	return data


# -- graph -------------------------------------------------------------------------------------

func _sections() -> Array:
	return _graph.get_children().filter(func(child) -> bool: return child is SectionNode)


func _new_section(at: Vector2, section := "") -> GraphNode:
	var node := SectionNode.new()
	node.speakers = _speakers
	node.set_section_name(section if section != "" else _unique_section_name())
	node.position_offset = at
	node.changed.connect(_mark_dirty)
	node.structure_changed.connect(_on_structure_changed)
	_graph.add_child(node, true)
	return node


func _clear() -> void:
	_graph.clear_connections()
	for node in _sections():
		_graph.remove_child(node)
		node.free()


func _redraw_connections() -> void:
	_graph.clear_connections()
	for node in _sections():
		for link: Array in node.links():
			if _graph.has_node(NodePath(String(link[1]))):
				_graph.connect_node(node.name, link[0], link[1], 0)


func _structure_problems() -> Array[String]:
	var problems: Array[String] = []
	var seen := {}
	for node in _sections():
		var section: String = node.section_name()
		if section == "":
			problems.append("A section has no name")
		elif section == Validator.EDITOR_KEY:
			problems.append("\"%s\" is reserved for the editor" % section)
		elif seen.has(section):
			problems.append("Two sections are called \"%s\" (only one would be saved)" % section)
		seen[section] = true
		problems.append_array(node.problems())
	return problems


func _unique_section_name() -> String:
	var taken := _sections().map(func(n) -> String: return n.section_name())
	var i := 1
	while taken.has("section_%d" % i):
		i += 1
	return "section_%d" % i


## GraphEdit local position -> graph position.
func _graph_point(local: Vector2) -> Vector2:
	return (local + _graph.scroll_offset) / _graph.zoom


# -- signals -----------------------------------------------------------------------------------

func _on_connect(from_node: StringName, from_port: int, to_node: StringName, _to_port: int) -> void:
	_graph.get_node(NodePath(String(from_node))).set_goto(from_port, to_node)
	_redraw_connections()


func _on_disconnect(from_node: StringName, from_port: int, _to_node: StringName, _to_port: int) -> void:
	_graph.get_node(NodePath(String(from_node))).set_goto(from_port, &"")
	_redraw_connections()


func _on_connect_to_empty(from_node: StringName, from_port: int, release_position: Vector2) -> void:
	var created := _new_section(_graph_point(release_position))
	_on_connect(from_node, from_port, created.name, 0)


func _on_delete_nodes(node_names: Array[StringName]) -> void:
	for node_name in node_names:
		var node := _graph.get_node_or_null(NodePath(String(node_name)))
		if node is SectionNode:
			_graph.remove_child(node)
			node.queue_free()
			for other in _sections():
				other.clear_gotos_to(node_name)
	_redraw_connections()
	_mark_dirty()


func _on_structure_changed() -> void:
	_redraw_connections()
	_mark_dirty()


func _on_new_section() -> void:
	if _path == "":
		_show(["Pick a character first"])
		return
	_new_section(_graph_point(_graph.size / 2.0))
	_mark_dirty()


func _on_file_picked(index: int) -> void:
	open_file(_path_for(_ids[index]))


func _on_reload() -> void:
	if _path != "":
		open_file(_path, true)


func _on_discard_confirmed() -> void:
	open_file(_pending_path, true)


func _mark_dirty(_arg: Variant = null) -> void:
	_dirty = true
	_update_status()


# -- helpers -----------------------------------------------------------------------------------

## A file's content without node positions, for comparing.
func _comparable(data: Dictionary) -> String:
	var copy := data.duplicate()
	copy.erase(Validator.EDITOR_KEY)
	return JSON.stringify(copy, "", true)


func _path_for(id: String) -> String:
	return DIALOGUE_FOLDER + id + ".json"


func _select_current() -> void:
	_file_pick.select(_ids.find(_path.get_file().get_basename()) if _path != "" else -1)


func _update_status() -> void:
	_status.text = "  %s%s" % [_path.get_file(), " (unsaved)" if _dirty else ""]


func _show(problems: Array[String]) -> void:
	_problems.clear()
	if problems.is_empty():
		_problems.add_item("No problems found")
		return
	for problem in problems:
		_problems.set_item_custom_fg_color(_problems.add_item(problem), PROBLEM_COLOR)


func _add_button(parent: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)