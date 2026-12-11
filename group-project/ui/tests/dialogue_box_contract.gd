## Checks the dialogue box's layout: a long message shows every line, the name sits centred, and the gaps hold (#127)
##
## Run it from the project root:
##     godot --headless --path . ui/tests/dialogue_box_contract.tscn
extends Node

## Wraps to three lines in the text column, so a box even a pixel short drops the last
const LONG_LINE := "Name's Rook. Came down for the treasure, stayed because the stairs keep moving, " \
		+ "and the floor below eats anyone who goes alone."

var _failures := 0


func _ready() -> void:
	var box := DialogueBox.new()
	add_child(box)
	await get_tree().process_frame
	box.show_line({"speaker": "Rook", "text": LONG_LINE, "choices": ["Yeah, join me", "Who are you?"]})
	await get_tree().process_frame
	_check_text(box)
	_check_column(box)
	_check_rows(box)
	_check_choices(box)
	_check_theme(box)
	await _check_recruit_dialogue(box)
	if _failures == 0:
		print("dialogue box contract: all checks passed")
	else:
		printerr("dialogue box contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_failures += 1
		printerr("  FAIL: %s" % message)


func _check_text(box: DialogueBox) -> void:
	var text := box._text
	_expect(text.get_line_count() == DialogueBox.TEXT_LINES, "the long line wraps to three lines")
	_expect(text.get_visible_line_count() == DialogueBox.TEXT_LINES, "and all three show")
	_expect(box._name.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER, "the name is centred on its plate")


func _check_column(box: DialogueBox) -> void:
	var panel := DialogueBox.PANEL_INSIDE
	var text := box._text.get_rect()
	_expect(text.position.x - panel.position.x == DialogueBox.GUTTER, "the text starts a gutter past the portrait frame")
	_expect(panel.end.x - text.end.x == DialogueBox.GUTTER, "and ends a gutter short of the panel's edge")
	var divider := box._divider.get_rect()
	_expect(is_equal_approx(divider.get_center().x, text.get_center().x), "the divider centres on the text column")


func _check_rows(box: DialogueBox) -> void:
	var panel := DialogueBox.PANEL_INSIDE
	var text := box._text.get_rect()
	var divider := box._divider.get_rect()
	var choice := box._choice_labels[0].get_rect()
	_expect(text.position.y - panel.position.y == DialogueBox.ROW_GAP, "a row gap above the text")
	_expect(divider.position.y - text.end.y == DialogueBox.ROW_GAP, "a row gap between the text and the divider")
	_expect(choice.position.y - divider.end.y == DialogueBox.ROW_GAP, "a row gap between the divider and the choices")
	_expect(choice.end.y <= panel.end.y, "the choices stay inside the panel")


func _check_choices(box: DialogueBox) -> void:
	for index in DialogueBox.CHOICE_SLOTS:
		box._select(index)
		var label := box._choice_labels[index].get_rect()
		var sword := box._selector.get_rect()
		_expect(label.position.x - sword.end.x == DialogueBox.SELECTOR_TEXT_GAP,
				"the sword sits a fixed gap before choice %d" % (index + 1))
	_expect(box._choice_labels[1].get_rect().end.x <= DialogueBox.PANEL_INSIDE.end.x - DialogueBox.GUTTER,
			"the second choice stays inside the column")


func _check_theme(box: DialogueBox) -> void:
	var labels: Array[Label] = [box._name, box._text]
	labels.append_array(box._choice_labels)
	var themed := true
	for label in labels:
		themed = themed and label.theme_type_variation == &"DialogueText" \
				and not label.has_theme_font_override(&"font") and not label.has_theme_font_size_override(&"font_size")
	_expect(themed, "every label takes its font from the DialogueText variation, with no overrides of its own")


## Each recruit can still be talked into joining, and every line on the way fits the box
## The path comes from the NPC's own file, so rewriting the conversation doesn't break the check
func _check_recruit_dialogue(box: DialogueBox) -> void:
	var runner := preload("res://common/scripts/dialogue_runner.gd").new()
	add_child(runner)
	GameManager.change_state(GameManager.State.EXPLORATION)
	for npc: StringName in [&"rook", &"mira", &"vella"]:
		var picks: Variant = DialogueRoute.find("res://dialogue/%s.json" % npc, "recruit")
		_expect(picks is Array, "%s's dialogue has a way to recruit them" % npc)
		if not picks is Array:
			continue
		runner.request_talk(npc)
		var fits := true
		var next := 0
		for _step in 400:
			if not runner.is_talking():
				break
			var line: Dictionary = runner.current_line()
			box.show_line(line)
			await get_tree().process_frame
			fits = fits and box._text.get_line_count() == box._text.get_visible_line_count()
			if (line["choices"] as Array).is_empty():
				runner.advance()
			elif next < picks.size():
				runner.choose(picks[next])
				next += 1
			else:
				break
		_expect(fits, "every line on the way to recruiting %s fits in the dialogue box" % npc)
		var recruited := PartyManager.members.any(func(member: PartyMemberData) -> bool: return member.id == npc)
		_expect(GameManager.is_state(GameManager.State.EXPLORATION) and recruited,
			"%s joins through their dialogue" % npc)
