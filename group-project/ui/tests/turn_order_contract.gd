## Checks the turn order bar stays on screen: full names while they fit, trimmed evenly once a fight outgrows it (#163)
##
## Run it from the project root:
##     godot --headless --path . ui/tests/turn_order_contract.tscn
extends Node

const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const FIGHTER := preload("res://entities/stats/fighter.tres")
## The full party, the boss and its five backups, the biggest fight the game makes
const ROSTER := ["Hero", "Rook", "Mira", "Vella", "Boss", "Spitter", "Shaman", "Monster", "Spitter", "Monster"]

var _failures := 0
var _made: Array[Character] = []


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var bar := TurnOrderBar.new()
	panel.add_child(bar)
	add_child(panel)
	await get_tree().process_frame

	bar.set_combatants(_fighters(5))
	await _settle()
	_expect(_trimmed(bar) == 0, "a five-fighter bar shows every name in full")
	_expect(_on_screen(panel), "and stays on screen")

	var fighters := _fighters(9)
	bar.set_combatants(fighters)
	bar.add_combatant(_fighter(ROSTER[9], false), 5)
	await _settle()
	_expect(_trimmed(bar) > 0, "ten fighters trim the longest names")
	_expect(_on_screen(panel), "so the bar stays on screen, the last fighter added mid-fight included")
	var narrowest := INF
	for entry in bar.get_children():
		narrowest = minf(narrowest, (entry.get_node("Name") as Label).custom_minimum_size.x)
	_expect(narrowest >= TurnOrderBar.MIN_NAME_WIDTH, "no name trims below the minimum")

	# Eight full names fit the screen, so a narrower cap is what makes them trim
	bar.max_width = 520.0
	bar.set_combatants(_fighters(8))
	await _settle()
	# The panel's minimum, since a Control grows to fit but keeps its size when the fit shrinks
	var capped := panel.get_combined_minimum_size().x <= 520.5
	_expect(_trimmed(bar) > 0 and capped, "max_width caps the bar below the screen width")

	for actor in _made:
		actor.free()
	if _failures == 0:
		print("turn order contract: all checks passed")
	else:
		printerr("turn order contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_failures += 1
		printerr("  FAIL: %s" % message)


func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _fighter(display_name: String, player_side: bool) -> Character:
	var actor := CHARACTER_SCENE.instantiate() as Character
	var member := PartyMemberData.new(StringName(display_name.to_lower()), display_name, FIGHTER)
	actor.setup(member, Vector2i.ZERO, player_side)
	_made.append(actor)
	return actor


func _fighters(count: int) -> Array[Character]:
	var out: Array[Character] = []
	for i in count:
		out.append(_fighter(ROSTER[i], i < 4))
	return out


## How many names are narrower than their text
func _trimmed(bar: TurnOrderBar) -> int:
	var count := 0
	for entry in bar.get_children():
		var label := entry.get_node("Name") as Label
		var font := label.get_theme_font(&"font")
		var font_size := label.get_theme_font_size(&"font_size")
		var full := ceilf(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
		if label.custom_minimum_size.x < full:
			count += 1
	return count


func _on_screen(panel: Control) -> bool:
	var screen := get_viewport().get_visible_rect()
	var rect := panel.get_global_rect()
	return rect.position.x >= screen.position.x - 0.5 and rect.end.x <= screen.end.x + 0.5
