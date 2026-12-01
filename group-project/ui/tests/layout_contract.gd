## Checks that every UI surface still fits the 640x480 design viewport (board item #25).
##
## Run it from the project root:
##     godot --headless --path . ui/tests/layout_contract.tscn
##
## This is the test that catches a font change. The layout is fixed and the viewport does
## not grow -- project stretch is `canvas_items` + `keep` + integer, so a wider window
## pillarboxes rather than revealing more room -- which means raising the font size, or a
## panel's margins, or adding a wordy label, pushes something off the screen with nothing
## to stop it. Every panel is measured against the viewport, and every one is filled with
## more text than it will realistically carry first, so the check fails before a player
## with a long NPC name or four dialogue choices finds it.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")
const LONG := "Ask them to join you on the road"
const PATIENCE_SEC := 10.0

var _failures: int = 0
var _main: Node = null


func _ready() -> void:
	_main = MAIN.instantiate()
	_main.get_node("UI/CombatHud").drive_player_turns = true
	add_child(_main)
	await get_tree().process_frame
	await _check_dialogue()
	await _check_menus()
	await _check_combat_hud()
	if _failures == 0:
		print("layout contract: all checks passed")
	else:
		printerr("layout contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


## Everything a player can see has to be inside the viewport. A control hanging off the
## edge is not clipped into something tidy -- it is simply unreachable.
func _fits(control: Control, what: String) -> void:
	var rect := control.get_global_rect()
	var view := Rect2(Vector2.ZERO, Vector2(UiDesign.DESIGN_SIZE))
	var inside := (
		rect.position.x >= -0.5 and rect.position.y >= -0.5
		and rect.end.x <= view.size.x + 0.5 and rect.end.y <= view.size.y + 0.5
	)
	_expect(
		inside,
		"%s fits the %dx%d viewport (%d,%d %dx%d)" % [
			what, view.size.x, view.size.y,
			rect.position.x, rect.position.y, rect.size.x, rect.size.y
		]
	)


func _check_dialogue() -> void:
	print("-- dialogue box, loaded up")
	var box: DialogueBox = _main.get_node("UI/DialogueBox")
	GameManager.change_state(GameManager.State.EXPLORATION)
	EventBus.dialogue_started.emit(&"rook")
	GameManager.change_state(GameManager.State.DIALOGUE)
	await get_tree().process_frame
	# Four wordy choices and a long speaker: more than the writing is likely to carry, so
	# the margin of safety is measured rather than hoped for.
	box.show_conversation(
		"Rook of the Long Road",
		"He looks you over for a while and says nothing, which is answer enough.",
		PackedStringArray([LONG, "Draw your sword instead", "Say nothing at all", "Walk away"]),
		[&"recruit", &"combat", &"", &""]
	)
	box.skip_reveal()
	await get_tree().process_frame
	await get_tree().process_frame
	_fits(box, "the dialogue box")
	_fits(box.get_node("Fill/Columns/Right/Choices") as Control, "four long choices")
	_fits(box.get_node("Fill/Columns/Left/SpeakerTab") as Control, "a long speaker name")
	GameManager.change_state(GameManager.State.EXPLORATION)


func _check_menus() -> void:
	print("-- menus")
	var menus: Control = _main.get_node("UI/Menus")
	for name in ["PauseMenu", "GameOverMenu", "VictoryMenu"]:
		var menu := menus.get_node(name) as Control
		var was := menu.visible
		menu.visible = true
		# Containers lay out on the next frame, so measuring in this one reads a stale or
		# minimum-size rect -- which would pass an overflowing menu just as happily.
		await get_tree().process_frame
		await get_tree().process_frame
		_fits(menu, name)
		menu.visible = was


func _check_combat_hud() -> void:
	print("-- combat HUD, mid-fight")
	var hud: CombatHud = _main.get_node("UI/CombatHud")
	var combat: Node = _main.get_node("Combat")
	EventBus.encounter_started.emit({})
	var deadline := Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var actor := combat.current_actor as Character
		if actor != null and actor.is_player_side:
			break
	await get_tree().process_frame
	# Without this the three checks below could pass on three hidden, never-laid-out
	# panels, which is a pass that means nothing.
	_expect(
		GameManager.is_state(GameManager.State.COMBAT) and hud.visible,
		"the fight is on and the HUD is up, so the panels below are really laid out"
	)
	_fits(hud.get_node("TurnOrder") as Control, "the turn order bar")
	_fits(hud.get_node("UnitInfo") as Control, "the unit info panel")
	_fits(hud.get_node("Actions") as Control, "the ability bar")
	# The panels must also not sit on top of each other, or one of them is unreadable.
	var info := (hud.get_node("UnitInfo") as Control).get_global_rect()
	var actions := (hud.get_node("Actions") as Control).get_global_rect()
	_expect(
		not info.intersects(actions),
		"the unit info panel and the ability bar do not overlap"
	)
