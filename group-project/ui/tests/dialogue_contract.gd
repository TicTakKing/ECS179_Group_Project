## Checks the dialogue box contract (board item #25): the box is a view and never decides
## when it is open, the line reveals a character at a time and a press skips it, the choice
## list stays hidden until the line has finished, and one cursor is driven by keyboard,
## gamepad and mouse alike.
##
## Run it from the project root:
##     godot --headless --path . ui/tests/dialogue_contract.tscn
##
## Headless is fine: the reveal is a character count and the cursor is an index, neither of
## which needs a window. What this catches is the pair of failures that make a dialogue box
## feel broken rather than look wrong -- a choice list that is answerable before the
## question has finished appearing, and a cursor that two input paths disagree about.
extends Node

const BOX := preload("res://ui/dialogue/dialogue_box.tscn")
const LINE := "Rook looks you over and says nothing for a moment."

var _failures: int = 0
var _box: DialogueBox = null


func _ready() -> void:
	_box = BOX.instantiate()
	# The box looks for its runner and its input controller by relative path; in here there
	# is neither, which is a case it has to survive rather than crash in.
	_box.runner_path = ^""
	_box.input_path = ^""
	add_child(_box)
	await get_tree().process_frame
	await _check_reveal()
	await _check_choices_wait_for_the_line()
	_check_cursor()
	_check_outcomes()
	await _check_event_driven()
	_check_bad_trees()
	_check_layout()
	if _failures == 0:
		print("dialogue contract: all checks passed")
	else:
		printerr("dialogue contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _line_label() -> Label:
	return _box.get_node("Fill/Columns/Right/Line") as Label


func _choices() -> ChoiceList:
	return _box.get_node("Fill/Columns/Right/Choices") as ChoiceList


func _show(labels: PackedStringArray, outcomes: Array[StringName]) -> void:
	_box.show_conversation("Rook", LINE, labels, outcomes)


func _check_reveal() -> void:
	print("-- the line appears a character at a time")
	_show(PackedStringArray(["Yes"]), [DialogueBox.OUTCOME_RECRUIT])
	_expect(_box.visible, "showing a conversation opens the box")
	_expect(_line_label().visible_characters == 0, "the line starts with nothing revealed")
	_expect(_box.is_revealing(), "and reports that it is still revealing")
	await get_tree().process_frame
	await get_tree().process_frame
	var part := _line_label().visible_characters
	_expect(
		part > 0 and part < LINE.length(),
		"after a couple of frames part of the line is showing, not all of it"
	)
	# A press has to finish the line rather than fall through to the choice underneath it:
	# that is the whole reason `advance()` skips before it commits.
	_box.advance()
	_expect(not _box.is_revealing(), "a press finishes the line")
	_expect(
		_line_label().visible_characters == -1,
		"and the whole line is visible, not just the characters reached so far"
	)
	_box.advance()
	# The second press commits, which with no runner only warns -- what matters is that the
	# first press did not.


func _check_choices_wait_for_the_line() -> void:
	print("-- the choice list waits for the question")
	_show(PackedStringArray(["Ask them to join you", "Draw your sword"]),
		[DialogueBox.OUTCOME_RECRUIT, DialogueBox.OUTCOME_COMBAT])
	_expect(not _choices().visible, "the rows are hidden while the line is still appearing")
	await get_tree().process_frame
	_expect(not _choices().visible, "and still hidden a frame later")
	_box.skip_reveal()
	_expect(_choices().visible, "finishing the line reveals the rows")
	# A line with no choices must not leave a bare rule hanging under it.
	_box.show_conversation("Rook", "He says nothing.")
	_box.skip_reveal()
	_expect(not _choices().visible, "a line with no choices shows no rows")
	_expect(
		not (_box.get_node("Fill/Columns/Right/Rule") as TextureRect).visible,
		"and no divider either"
	)


func _check_cursor() -> void:
	print("-- one cursor, three input paths")
	_show(PackedStringArray(["First", "Second", "Third"]),
		[DialogueBox.OUTCOME_RECRUIT, DialogueBox.OUTCOME_COMBAT, &"somewhere_else"])
	_box.skip_reveal()
	var list := _choices()
	_expect(list.selected == 0, "the cursor starts on the first row")
	list.navigate(1)
	_expect(list.selected == 1, "a step moves it one choice along")
	list.navigate(-1)
	list.navigate(-1)
	_expect(
		list.selected == 2,
		"stepping off the near end wraps to the far one rather than sticking"
	)
	# Hover is the mouse path into the same index. Without this the mouse would light one
	# row while confirm committed another.
	var third := list.get_child(2) as Control
	var first := list.get_child(0) as Control
	first.mouse_entered.emit()
	_expect(list.selected == 0, "hovering a row moves the cursor to it")
	_expect(
		first.modulate.a > third.modulate.a,
		"the selected row is brighter than the rest"
	)
	# The cursor is faded rather than hidden on the other rows, so moving it cannot shunt
	# every row's text sideways.
	for i in 3:
		var row := list.get_child(i) as Control
		var cursor := row.get_node("Cursor") as TextureRect
		_expect(
			cursor.visible and is_equal_approx(cursor.modulate.a, 1.0 if i == 0 else 0.0),
			"choice %d keeps its cursor in the layout, visible only when selected" % i
		)
	# Navigating a single-row list is a no-op rather than a wrap onto itself.
	_show(PackedStringArray(["Only"]), [DialogueBox.OUTCOME_RECRUIT])
	_box.skip_reveal()
	_choices().navigate(1)
	_expect(_choices().selected == 0, "a one-row list has nowhere to navigate to")


func _check_outcomes() -> void:
	print("-- outcomes the runner can actually deliver")
	_show(PackedStringArray(["Join", "Fight", "Third way"]),
		[DialogueBox.OUTCOME_RECRUIT, DialogueBox.OUTCOME_COMBAT, &"third_way"])
	_box.skip_reveal()
	var seen: Array = []
	_choices().chosen.connect(func(index: int, outcome: StringName) -> void:
		seen.append([index, outcome])
	)
	_choices().selected = 2
	_choices().commit()
	_expect(
		seen.size() == 1 and seen[0][0] == 2 and seen[0][1] == &"third_way",
		"committing reports the row and the outcome it carries"
	)
	# A row the runner cannot deliver is still drawn and still reports: it has to read as
	# unfinished rather than as a dead button. See SPEC -- the runner has no choose(index).
	_expect(
		_choices().get_child_count() == 3,
		"a third row is drawn even though DialogueRunner has only two outcomes"
	)
	# No rows means no phantom outcome.
	_box.show_conversation("Rook", "Silence.")
	_box.skip_reveal()
	var before := seen.size()
	_box.advance()
	_expect(seen.size() == before, "a press during a line with no choices commits nothing")


## The box must open and close on the game's state, not on its own judgement and not on
## the announcement -- `dialogue_started` is a request the runner is free to refuse.
func _check_event_driven() -> void:
	print("-- the box is a view")
	_box.visible = false
	GameManager.change_state(GameManager.State.EXPLORATION)
	EventBus.dialogue_started.emit(&"rook")
	await get_tree().process_frame
	_expect(
		not _box.visible,
		"dialogue_started alone does not open the box: the runner may refuse it"
	)
	GameManager.change_state(GameManager.State.DIALOGUE)
	await get_tree().process_frame
	_expect(_box.visible, "the box opens when the game actually enters DIALOGUE")
	_expect(
		(_box.get_node("Fill/Columns/Left/SpeakerTab/Name") as Label).text == "Rook",
		"the speaker is named the same way DialogueRunner names it"
	)
	_expect(
		_choices().get_child_count() == 2,
		"with no narrative tree it offers the two outcomes the runner has"
	)
	EventBus.dialogue_finished.emit(DialogueBox.OUTCOME_RECRUIT)
	_expect(not _box.visible, "dialogue_finished closes it")
	_expect(not _box.is_processing(), "and stops the reveal running in the background")

	# However the conversation ends -- an outcome, a refused transition, a restart -- the
	# box must not be left over a view it does not belong to.
	GameManager.change_state(GameManager.State.EXPLORATION)
	EventBus.dialogue_started.emit(&"rook")
	GameManager.change_state(GameManager.State.DIALOGUE)
	await get_tree().process_frame
	_expect(_box.visible, "open again")
	GameManager.change_state(GameManager.State.COMBAT)
	await get_tree().process_frame
	_expect(not _box.visible, "leaving DIALOGUE for any other state closes the box")
	GameManager.change_state(GameManager.State.EXPLORATION)

	# One outcome per conversation. A double press, or a click then confirm, must not call
	# the runner twice.
	# An Array, not an int: GDScript lambdas capture locals by value, so a counter
	# incremented inside one would only ever move the copy.
	var deliveries: Array[int] = []
	EventBus.dialogue_started.emit(&"rook")
	GameManager.change_state(GameManager.State.DIALOGUE)
	await get_tree().process_frame
	_box.skip_reveal()
	_choices().chosen.connect(func(_i: int, _o: StringName) -> void: deliveries.append(1))
	_box.advance()
	_box.advance()
	_box.advance()
	_expect(deliveries.size() == 1, "three presses deliver one outcome, not three")
	GameManager.change_state(GameManager.State.EXPLORATION)


## A tree the box cannot get the player out of, or cannot read at all, must fall back
## rather than strand the game: by the time a tree is read the runner has already moved
## into DIALOGUE, and only an outcome moves it back out.
func _check_bad_trees() -> void:
	print("-- malformed trees fall back")
	var no_choices := DialogueTree.new()
	no_choices.nodes = [{"text": "He says nothing.", "choices": []}]
	_expect(
		not _box.show_tree_node(&"rook", no_choices, 0),
		"a node with no choices is refused, because nothing could end the conversation"
	)
	var missing := DialogueTree.new()
	missing.nodes = [{"text": "Hello."}]
	_expect(
		not _box.show_tree_node(&"rook", missing, 0),
		"and so is a node with no choices key at all"
	)
	var junk := DialogueTree.new()
	junk.nodes = [{"text": "Hello.", "choices": ["not a dictionary"]}]
	_expect(
		not _box.show_tree_node(&"rook", junk, 0),
		"a choice that is not a Dictionary is refused rather than erroring"
	)
	var out_of_range := DialogueTree.new()
	out_of_range.nodes = [{"text": "Hello.", "choices": [{"label": "Hi"}]}]
	_expect(
		not _box.show_tree_node(&"rook", out_of_range, 3),
		"so is a node index the tree does not have"
	)
	# A choice with no outcome of its own must not inherit `default_outcome`:
	# `outcome_for_choice()` is a stub that hands `recruit` back for every row, so asking
	# it would recruit the NPC off a row that meant "tell me more".
	var unlabelled := DialogueTree.new()
	unlabelled.default_outcome = DialogueBox.OUTCOME_RECRUIT
	unlabelled.nodes = [{"text": "Hello.", "choices": [{"label": "Tell me more"}]}]
	_expect(
		_box.show_tree_node(&"rook", unlabelled, 0),
		"a well-formed node is shown"
	)
	var delivered: Array[StringName] = []
	_choices().chosen.connect(func(_i: int, outcome: StringName) -> void:
		delivered.append(outcome)
	)
	_box.skip_reveal()
	_choices().commit()
	_expect(
		delivered.size() == 1 and delivered[0] == &"",
		"a choice with no outcome carries none, rather than silently recruiting"
	)


func _check_layout() -> void:
	print("-- layout")
	_expect(
		_box.size.x <= UiDesign.DESIGN_SIZE.x and _box.size.y <= UiDesign.DESIGN_SIZE.y / 3.0 + 2.0,
		"the box is inset from the viewport and about the bottom third tall (%dx%d)"
			% [_box.size.x, _box.size.y]
	)
	_expect(
		_box.position.x > 0.0 and _box.position.x + _box.size.x < float(UiDesign.DESIGN_SIZE.x),
		"inset on both sides rather than bled to the edge"
	)
	var portrait := _box.get_node("Fill/Columns/Left/PortraitFrame/Portrait") as TextureRect
	_expect(
		int(portrait.custom_minimum_size.x) == UiDesign.PORTRAIT_SIZE
		and int(portrait.custom_minimum_size.y) == UiDesign.PORTRAIT_SIZE,
		"the portrait frame is the one square source size every portrait shares (%dpx)"
			% UiDesign.PORTRAIT_SIZE
	)
	# "A separate inner square border": a frame that is taller than it is wide reads as a
	# layout accident, and every portrait shares one source size precisely so it cannot be.
	var frame := _box.get_node("Fill/Columns/Left/PortraitFrame") as PanelContainer
	_expect(
		is_equal_approx(frame.size.x, frame.size.y),
		"the portrait frame is square (%dx%d)" % [frame.size.x, frame.size.y]
	)
	var tab := _box.get_node("Fill/Columns/Left/SpeakerTab") as PanelContainer
	_expect(tab.visible, "the speaker tab is up when there is a name")
	_expect(
		tab.get_rect().end.y <= frame.position.y + 1.0,
		"and sits above the portrait frame, as the mockup has it"
	)
	# The choices run across the box, so the cursor is a sword beside each one rather
	# than a caret down a column.
	var cursor := _choices().get_child(0).get_node("Cursor") as TextureRect
	_expect(
		cursor.texture is AtlasTexture
		and (cursor.texture as AtlasTexture).region == ChoiceList.CURSOR_REGION,
		"the cursor is the sword selector cut from Macie's sheet"
	)
