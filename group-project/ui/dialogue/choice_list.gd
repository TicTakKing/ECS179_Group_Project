class_name ChoiceList
extends HBoxContainer
## The dialogue box's choices: one per row, side by side, with a sword cursor marking the
## current one, that one at full brightness and the rest dimmed.
##
## Side by side rather than stacked, and a sword rather than a caret, because that is what
## Macie's mockup shows. It is the one place in the UI that does not use the three-state
## tileset button: the choices are text with a cursor, not framed controls.
##
## Keyboard, gamepad and mouse all drive the same `selected` index -- hovering a choice
## moves the cursor to it rather than running a second highlight of its own -- so what the
## player sees and what `confirm` would commit can never disagree.

## Emitted when a choice is committed, with its index and the outcome it carries.
signal chosen(index: int, outcome: StringName)
## Emitted when the cursor moves, so the box can play a blip or drop a stale tooltip.
signal selection_changed(index: int)

## The large dialogue selector off Macie's sheet. She drew two and said only one is
## needed; this is the one her mockup uses.
const CURSOR_REGION := Rect2(160, 224, 43, 17)
const SHEET := preload("res://common/assets/ui/dialogue_ui.png")
## How far an unselected choice is faded. Dimming rather than recolouring, so one value
## covers however many choices there are.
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


## Replaces the choices. `labels` and `outcomes` are parallel; a choice with no outcome is
## still shown, so a tree with more branches than the runner can deliver reads as
## unfinished rather than silently losing rows.
func set_choices(labels: PackedStringArray, outcomes: Array[StringName]) -> void:
	for row in _rows:
		# Unparented before it is freed, not just queued: `queue_free` runs at the end of
		# the frame, so until then the old rows are still children and the list would both
		# lay out and report twice as many choices as it has.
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


## Moves the cursor by `step` choices. Wraps, because a list short enough to fit across the
## dialogue box is short enough that running off the end is just annoying.
func navigate(step: int) -> void:
	if _rows.size() < 2 or step == 0:
		return
	selected = posmod(selected + step, _rows.size())


## Commits the current choice, once. Does nothing with no choices, so a press during a line
## that asks nothing cannot fire a phantom outcome, and nothing after the first, so a
## double press cannot answer the same question twice.
func commit() -> void:
	if _rows.is_empty() or _committed:
		return
	_committed = true
	chosen.emit(selected, _outcome_at(selected))


func _outcome_at(index: int) -> StringName:
	return _outcomes[index] if index < _outcomes.size() else &""


func _build_row(index: int, text: String) -> Control:
	var row := HBoxContainer.new()
	# Containers pass the mouse through by default, and a choice that cannot be hovered
	# cannot move the cursor.
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	var cursor := UiDesign.sprite(SHEET, CURSOR_REGION)
	cursor.name = "Cursor"
	var label := Label.new()
	label.name = "Label"
	label.text = text
	# The choices share one row at a 16px font, so without this a wordy pair, or four of
	# them, pushes the row -- and the box with it -- off the 640x480 screen. They share the
	# width equally and ellipsise what does not fit.
	#
	# Clipped rather than wrapped on purpose: wrapping makes the row grow downward instead,
	# and the box is a fixed 150px with a line of dialogue above. The design carries two
	# choices, which is also all `DialogueRunner` can deliver, so a third or fourth being
	# shortened is the degenerate case rather than the normal one.
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Two long choices each get half the row and both end in an ellipsis, which would leave
	# the player unable to tell them apart. The full text is on the row's tooltip, which is
	# where every other figure in this UI lives anyway.
	row.tooltip_text = text
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
		# The sword marks one choice, so it is invisible rather than dimmed on the others
		# -- three faint swords read as three cursors. Faded rather than hidden, because
		# hiding it would shrink the row and shunt every other choice sideways as the
		# cursor moved.
		var cursor := row.get_node_or_null("Cursor") as TextureRect
		if cursor != null:
			cursor.modulate.a = 1.0 if is_current else 0.0
