class_name ChoiceList
extends VBoxContainer
## The dialogue box's choice rows: one row per choice, with a cursor marking the current
## one, the selected row at full brightness and the rest dimmed.
##
## This is the one place in the UI that does not use the three-state tileset button,
## because the rows are text with a cursor rather than framed controls. Keyboard, gamepad
## and mouse all drive the same `selected` index -- hovering a row moves the cursor to it
## rather than running a second highlight of its own, so what the player sees and what
## `confirm` would commit can never disagree.

## Emitted when a row is committed, with its index and the outcome it carries.
signal chosen(index: int, outcome: StringName)
## Emitted when the cursor moves, so the box can drop a stale tooltip or play a blip.
signal selection_changed(index: int)

## Marks the current row. A character rather than art for now; it becomes a TextureRect
## when the GUI tileset lands.
const CURSOR := "▶"
## How far an unselected row is faded. Dimming rather than recoloring, so one value covers
## however many rows there are.
const DIM := 0.45

var selected: int = 0:
	set(value):
		var clamped := clampi(value, 0, maxi(0, _rows.size() - 1))
		if clamped == selected:
			return
		selected = clamped
		_apply_selection()
		selection_changed.emit(selected)

var _rows: Array[Control] = []
var _outcomes: Array[StringName] = []
## One answer per question. A double press, or a click followed by confirm, would
## otherwise commit twice before whoever is listening has closed the list.
var _committed: bool = false


## Replaces the rows. `labels` and `outcomes` are parallel; a row with no outcome is still
## shown, so a tree with more branches than the runner can deliver reads as unfinished
## rather than silently vanishing.
func set_choices(labels: PackedStringArray, outcomes: Array[StringName]) -> void:
	for row in _rows:
		# Unparented before it is freed, not just queued: `queue_free` runs at the end of
		# the frame, so until then the old rows are still children and the list would both
		# lay out and report twice as many rows as it has.
		remove_child(row)
		row.queue_free()
	_rows.clear()
	_outcomes = outcomes.duplicate()
	for i in labels.size():
		_rows.append(_build_row(i, labels[i]))
	_committed = false
	selected = 0
	_apply_selection()


func is_empty() -> bool:
	return _rows.is_empty()


## Moves the cursor by `step` rows. Wraps, because a list short enough to fit in the
## dialogue box is short enough that running off the end is just annoying.
func navigate(step: int) -> void:
	if _rows.size() < 2 or step == 0:
		return
	selected = posmod(selected + step, _rows.size())


## Commits the current row, once. Does nothing with no rows, so a press during a line with
## no choices cannot fire a phantom outcome, and nothing after the first, so a double press
## cannot answer the same question twice.
func commit() -> void:
	if _rows.is_empty() or _committed:
		return
	_committed = true
	chosen.emit(selected, _outcome_at(selected))


func _outcome_at(index: int) -> StringName:
	return _outcomes[index] if index < _outcomes.size() else &""


func _build_row(index: int, text: String) -> Control:
	var row := HBoxContainer.new()
	# Containers pass the mouse through by default, and a row that cannot be hovered
	# cannot move the cursor.
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	var cursor := Label.new()
	cursor.name = "Cursor"
	cursor.text = CURSOR
	var label := Label.new()
	label.name = "Label"
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cursor)
	row.add_child(label)
	add_child(row)
	row.mouse_entered.connect(func() -> void: selected = index)
	row.gui_input.connect(func(event: InputEvent) -> void:
		# Hidden rows are not clickable in Godot, but the list is also hidden while the
		# line is still revealing, and a click landing then would answer a question the
		# player has not finished reading.
		if visible and event.is_action_pressed(&"select"):
			selected = index
			commit()
	)
	return row


func _apply_selection() -> void:
	for i in _rows.size():
		var row := _rows[i]
		var is_current := i == selected
		row.modulate.a = 1.0 if is_current else DIM
		# The cursor marks one row, so it is invisible rather than dimmed on the others --
		# four faint arrows read as four cursors. Faded rather than hidden, because hiding
		# it would shrink the row and shunt every other row's text sideways as the cursor
		# moves.
		var cursor := row.get_node_or_null("Cursor") as Label
		if cursor != null:
			cursor.modulate.a = 1.0 if is_current else 0.0
