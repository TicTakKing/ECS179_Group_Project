@tool
extends GraphNode

# The core node structure of the dialogue runner.
## Allows for dialogue choices as well as node connections

signal changed
signal structure_changed

const Validator := preload("res://addons/dialogue_editor/dialogue_validator.gd")
const PORT_COLOR := Color(0.95, 0.75, 0.3) #Claude thought it looked cool
const TAGS := {"say": "Say", "ask": "Ask", "choice": "  ↳ Choice", "do": "Do"}

## Set by the panel before rows are added: every character's display_name.
var speakers: PackedStringArray = []

var _name_edit := LineEdit.new()
var _add_bar := HBoxContainer.new()

# Each row holds the dialogue as well as it's output connection(s)
class Row extends VBoxContainer:
	var kind := ""
	## Target section's *node name* (not its section name), or &"".
	var goto: StringName = &""
	## A "goto" from the file that names no section: written back as-is so it isn't lost.
	var missing := ""
	var speaker: OptionButton
	var text: TextEdit
	var label: LineEdit
	var deed: OptionButton

	func links_out() -> bool:
		return kind == "choice" or kind == "do"

func _init() -> void:
	name = "Section"
	custom_minimum_size = Vector2(380, 0)
	_name_edit.placeholder_text = "section name"
	_name_edit.text_changed.connect(_on_name_changed)
	add_child(_name_edit)
	for kind: String in TAGS:
		var button := Button.new()
		button.text = "+ " + TAGS[kind].strip_edges().trim_prefix("↳ ")
		button.pressed.connect(add_row.bind(kind))
		_add_bar.add_child(button)
	add_child(_add_bar)
	_refresh_slots()

func section_name() -> String:
	return _name_edit.text.strip_edges()

func set_section_name(section: String) -> void:
	_name_edit.text = section
	title = section


##---------------------------------------------------------
# Row Logic

func add_row(kind: String, step: Dictionary = {}, goto: StringName = &"") -> Row:
	var row := Row.new()
	row.kind = kind
	row.goto = goto
	var head := HBoxContainer.new()
	row.add_child(head)
	var tag := Label.new()
	tag.text = TAGS[kind]
	tag.custom_minimum_size.x = 80
	head.add_child(tag)


	if kind == "say" or kind == "ask":
		row.speaker = OptionButton.new()
		_fill_speakers(row.speaker, str(step.get("speaker", "")))
		row.speaker.item_selected.connect(_emit_changed)
		head.add_child(row.speaker)
		row.text = TextEdit.new()
		row.text.text = str(step.get(kind, ""))
		row.text.placeholder_text = "What they say"
		row.text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		row.text.scroll_fit_content_height = true
		row.text.custom_minimum_size = Vector2(340, 36)
		row.text.text_changed.connect(_emit_changed)
		row.add_child(row.text)
	if kind == "choice":
		row.label = LineEdit.new()
		row.label.text = str(step.get("label", ""))
		row.label.placeholder_text = "choice text"
		row.label.text_changed.connect(_emit_changed)
		row.add_child(row.label)  # its own line, so long choices stay readable
	if row.links_out():
		row.deed = OptionButton.new()
		row.deed.add_item("(nothing)")
		var current := str(step.get("do", ""))
		var actions: Array = Validator.ACTIONS.duplicate()
		if current != "" and not actions.has(current):
			actions.append(current)  # keep it so Check can report it
		for action: String in actions:
			row.deed.add_item(action)
		row.deed.select(actions.find(current) + 1)
		row.deed.item_selected.connect(_emit_changed)
		head.add_child(row.deed)

	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(spacer)

	_add_tool_button(head, "↑", _move_row.bind(row, -1))
	_add_tool_button(head, "↓", _move_row.bind(row, 1))
	_add_tool_button(head, "×", _remove_row.bind(row))
	add_child(row)
	move_child(row, _add_bar.get_index())
	_refresh_slots()
	structure_changed.emit()

	return row

func _move_row(row: Row, direction: int) -> void:
	move_child(row, clampi(row.get_index() + direction, 1, _add_bar.get_index() - 1))
	_refresh_slots()
	structure_changed.emit()

func _remove_row(row: Row) -> void:
	remove_child(row)
	row.queue_free()
	_refresh_slots()
	structure_changed.emit()

func _rows() -> Array[Row]:
	var rows: Array[Row] = []
	for child in get_children():
		if child is Row:
			rows.append(child)
	return rows

## Input on the name row; one output per Choice/Do row. A port's index counts only enabled
## outputs, in child order, which is what links() and set_goto() rely on.
func _refresh_slots() -> void:
	clear_all_slots()
	set_slot(0, true, 0, PORT_COLOR, false, 0, PORT_COLOR)
	for row in _rows():
		if row.links_out():
			set_slot(row.get_index(), false, 0, PORT_COLOR, true, 0, PORT_COLOR)
	reset_size()


# Connections logic (called by the panel) -------------------------

## [[output port, target node name], ...] for every row that has a goto.
func links() -> Array:
	var out := []
	var port := 0
	for row in _rows():
		if row.links_out():
			if row.goto != &"":
				out.append([port, row.goto])
			port += 1
	return out

func set_goto(port: int, target: StringName) -> void:
	var index := 0
	for row in _rows():
		if row.links_out():
			if index == port:
				row.goto = target
				row.missing = ""
				changed.emit()
				return
			index += 1


func clear_gotos_to(target: StringName) -> void:
	for row in _rows():
		if row.goto == target:
			row.goto = &""

# Converting JSON to Rows and vice versa -----------------------------------

## resolve(section_name) -> node name (or &"" if there's no such section).
func load_steps(steps: Array, resolve: Callable) -> void:
	for step: Variant in steps:
		if not step is Dictionary:
			continue
		if step.has("say"):
			add_row("say", step)
		elif step.has("ask"):
			add_row("ask", step)
			for choice: Variant in step.get("choices", []):
				if choice is Dictionary:
					_add_linked_row("choice", choice, resolve)
		elif step.has("do") or step.has("goto"):
			_add_linked_row("do", step, resolve)


func _add_linked_row(kind: String, entry: Dictionary, resolve: Callable) -> void:
	var target := str(entry.get("goto", ""))
	var goto: StringName = resolve.call(target)
	var row := add_row(kind, entry, goto)
	if goto == &"":
		row.missing = target

## name_of(node name) -> section name. Same shape DialogueRunner._queue_section reads.
func to_steps(name_of: Callable) -> Array:
	var steps := []
	var last_ask := {}
	for row in _rows():
		var entry := {}
		match row.kind:
			"say", "ask":
				entry[row.kind] = row.text.text
				if row.kind == "ask":
					entry["choices"] = []
				if row.speaker.selected > 0:
					entry["speaker"] = row.speaker.get_item_text(row.speaker.selected)
				last_ask = entry if row.kind == "ask" else {}
				steps.append(entry)
			"choice":
				if last_ask.is_empty():
					continue  # reported by problems()
				entry["label"] = row.label.text
				_add_action(entry, row, name_of)
				last_ask["choices"].append(entry)
			"do":
				_add_action(entry, row, name_of)
				steps.append(entry)
				last_ask = {}
	return steps

## Layout problems the JSON can't hold (the panel refuses to save while there are any).
func problems() -> Array[String]:
	var out: Array[String] = []
	var after_ask := false
	for row in _rows():
		if row.kind == "choice" and not after_ask:
			out.append("\"%s\": choice \"%s\" has no Ask above it" % [section_name(), row.label.text])
		after_ask = row.kind == "ask" or (after_ask and row.kind == "choice")
	return out


func _add_action(entry: Dictionary, row: Row, name_of: Callable) -> void:
	if row.deed.selected > 0:
		entry["do"] = row.deed.get_item_text(row.deed.selected)
	var target: String = name_of.call(row.goto)
	if target == "":
		target = row.missing
	if target != "":
		entry["goto"] = target

# Trusty Helper functions -----------------------

func _fill_speakers(button: OptionButton, current: String) -> void:
	button.add_item("(NPC)")
	var names := speakers.duplicate()
	if current != "" and not names.has(current):
		names.append(current)  # keep names we don't know about instead of dropping them
	for speaker in names:
		button.add_item(speaker)
		if speaker == current:
			button.select(button.item_count - 1)


func _add_tool_button(parent: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.flat = true
	button.pressed.connect(action)
	parent.add_child(button)


func _on_name_changed(new_name: String) -> void:
	title = new_name
	changed.emit()


func _emit_changed(_arg: Variant = null) -> void:
	changed.emit()

