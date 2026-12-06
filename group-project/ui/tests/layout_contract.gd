## Checks that every UI surface still fits the 640x480 design viewport (board item #25).
##
## Run it from the project root:
##     godot --headless --path . ui/tests/layout_contract.tscn
##
## This is the test that catches a font change. The layout is fixed and the viewport does
## not grow -- project stretch is `canvas_items` + `keep` + integer, so a wider window
## pillarboxes rather than revealing more room -- which means raising the font size, or a
## panel's margins, or adding a wordy label, pushes something off the screen with nothing
## to stop it.
##
## It covers the combat HUD only. The dialogue box, the pause screen and the menus are
## vijit's (PR #33) and draw themselves from Macie's sheet at fixed screen rects rather
## than through this theme, so measuring them here would be measuring his numbers.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")
const PATIENCE_SEC := 10.0

var _failures: int = 0
var _main: Node = null


func _ready() -> void:
	_main = MAIN.instantiate()
	_main.get_node("UI/CombatHud").drive_player_turns = true
	add_child(_main)
	await get_tree().process_frame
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
	var turn_order := (hud.get_node("TurnOrder") as Control).get_global_rect()
	var info := (hud.get_node("UnitInfo") as Control).get_global_rect()
	var actions := (hud.get_node("Actions") as Control).get_global_rect()
	_expect(
		not info.intersects(actions),
		"the unit info panel and the ability bar do not overlap"
	)
	var reach: Dictionary[Vector2i, int] = combat.reachable_cells()
	if not reach.is_empty():
		var input := _main.get_node("InputController") as InputController
		input.cell_hovered.emit(reach.keys()[0])
		await get_tree().process_frame
		var hover_control := hud.get_node("HoverInfo") as Control
		_expect(hover_control.visible, "hover readout becomes visible when hovering a reachable cell")
		_fits(hover_control, "the hover readout")
		var hover_rect := hover_control.get_global_rect()
		_expect(
			not hover_rect.intersects(turn_order)
			and not hover_rect.intersects(info)
			and not hover_rect.intersects(actions),
			"the hover readout does not overlap the turn order, unit info, or ability bar"
		)
