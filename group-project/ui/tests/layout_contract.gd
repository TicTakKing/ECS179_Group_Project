## Checks that every UI surface fits the active viewport (board items #25, #86).
##
## Run it from the project root:
##     godot --headless --path . ui/tests/layout_contract.tscn
##
## This is the test that catches a font change or anchor drift. The layout is fixed and the
## viewport does not grow -- project stretch is `canvas_items` + `keep` + integer, so a
## wider window pillarboxes rather than revealing more room -- which means raising the font
## size, or a panel's margins, or adding a wordy label, pushes something off the screen
## with nothing to stop it.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")
const ROOK_DEF := preload("res://entities/characters/rook.tres")
const MIRA_DEF := preload("res://entities/characters/mira.tres")
const PATIENCE_SEC := 10.0

## Loadouts the ability bar has to survive, longest display name first in each. The mage's
## third ability ("Health Potion", #96) is the one that broke the old single-row bar, and
## the four-ability row is the headroom: a preset gaining one more must not be a layout bug
## discovered in a playtest. Names only -- the bar's faces carry a name and a pip row and
## nothing else, so the width of a loadout is the width of its names.
const BAR_LOADOUTS := {
	"the mage's three (Zap, Fireball, Health Potion)":
		["Zap", "Fireball", "Health Potion"],
	"four, worst case (Health Potion, Slime Bash, Fireball, Zap)":
		["Health Potion", "Slime Bash", "Fireball", "Zap"],
	"five, past anything planned (every shipped name)":
		["Health Potion", "Slime Bash", "Fireball", "Sword", "Zap"],
}

var _failures: int = 0
var _main: Node = null


func _ready() -> void:
	PartyManager.reset()
	_main = MAIN.instantiate()
	_main.get_node("UI/CombatHud").drive_player_turns = true
	add_child(_main)
	await get_tree().process_frame
	await _check_main_menu()
	await _check_exploration_party_hud()
	await _check_pause_menu()
	await _check_victory_menu()
	await _check_combat_hud()
	await _check_game_over_menu()
	if GameManager.can_change_to(GameManager.State.MAIN_MENU):
		GameManager.change_state(GameManager.State.MAIN_MENU)
	if GameManager.can_change_to(GameManager.State.EXPLORATION):
		GameManager.change_state(GameManager.State.EXPLORATION)
	PartyManager.reset()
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


## Everything a player can see has to be inside the viewport and non-empty. A control
## hanging off the edge is not clipped into something tidy -- it is simply unreachable.
func _fits(control: Control, what: String) -> void:
	var rect := control.get_global_rect()
	var view := control.get_viewport_rect()
	var positive := rect.size.x > 0.0 and rect.size.y > 0.0
	var inside := (
		positive
		and rect.position.x >= view.position.x - 0.5 and rect.position.y >= view.position.y - 0.5
		and rect.end.x <= view.end.x + 0.5 and rect.end.y <= view.end.y + 0.5
	)
	_expect(
		inside,
		"%s fits the %dx%d viewport (%d,%d %dx%d)" % [
			what, view.size.x, view.size.y,
			rect.position.x, rect.position.y, rect.size.x, rect.size.y
		]
	)


func _fits_within(child: Control, container: Control, what: String) -> void:
	var c := child.get_global_rect()
	var p := container.get_global_rect()
	var inside := (
		c.size.x > 0.0 and c.size.y > 0.0
		and c.position.x >= p.position.x - 0.5
		and c.position.y >= p.position.y - 0.5
		and c.end.x <= p.end.x + 0.5
		and c.end.y <= p.end.y + 0.5
	)
	_expect(
		inside,
		"%s stays inside %s (%d,%d %dx%d in %d,%d %dx%d)" % [
			what, container.name,
			c.position.x, c.position.y, c.size.x, c.size.y,
			p.position.x, p.position.y, p.size.x, p.size.y,
		]
	)


func _no_overlap(a: Control, b: Control, label_a: String, label_b: String) -> void:
	_expect(
		not a.get_global_rect().intersects(b.get_global_rect()),
		"%s and %s do not overlap" % [label_a, label_b]
	)


func _expect_menu_exclusive(visible_name: String) -> void:
	var menus := _main.get_node("UI/Menus")
	for menu_name: String in ["MainMenu", "PauseMenu", "GameOverMenu", "VictoryMenu"]:
		var panel := menus.get_node(menu_name) as Control
		var wanted: bool = menu_name == visible_name
		_expect(
			panel.visible == wanted,
			"Menus/%s is %s" % [menu_name, "visible" if wanted else "hidden"]
		)


func _check_main_menu() -> void:
	print("-- main menu")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.MAIN_MENU), "state is MAIN_MENU")
	_expect_menu_exclusive("MainMenu")
	_expect(not (_main.get_node("UI/PartyHud") as Control).visible, "PartyHud hidden in MAIN_MENU")
	_expect(not (_main.get_node("UI/CombatHud") as Control).visible, "CombatHud hidden in MAIN_MENU")
	var box := _main.get_node("UI/Menus/MainMenu/Box") as Control
	var title := _main.get_node("UI/Menus/MainMenu/Box/VBox/Title") as Control
	var start := _main.get_node("UI/Menus/MainMenu/Box/VBox/Start") as Control
	_fits(box, "MainMenu/Box")
	_fits(start, "MainMenu Start button")
	_fits_within(start, box, "MainMenu Start button")
	_no_overlap(title, start, "MainMenu title", "MainMenu Start button")


func _check_exploration_party_hud() -> void:
	print("-- exploration party HUD")
	_expect(
		GameManager.change_state(GameManager.State.EXPLORATION),
		"transitions to EXPLORATION"
	)
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "state is EXPLORATION")
	_expect_menu_exclusive("")
	var party_hud := _main.get_node("UI/PartyHud") as PartyHud
	var combat_hud := _main.get_node("UI/CombatHud") as CombatHud
	_expect(party_hud.visible, "PartyHud visible in EXPLORATION")
	_expect(not combat_hud.visible, "CombatHud hidden in EXPLORATION")

	_check_party_hud_rows(party_hud, 1, "1 member (Estragon)")

	PartyManager.add_member(ROOK_DEF.create_member())
	PartyManager.add_member(MIRA_DEF.create_member())
	await get_tree().process_frame
	_check_party_hud_rows(party_hud, 3, "3 members (Estragon, Rook, Mira)")

	PartyManager.members.clear()
	EventBus.party_changed.emit()
	await get_tree().process_frame
	_fits(party_hud, "PartyHud with 0 members")
	var empty_rows := party_hud.get_node("Rows/Members").get_children()
	_expect(
		empty_rows.size() == 1 and empty_rows[0] is Label and (empty_rows[0] as Label).text == "No party",
		"PartyHud shows 'No party' with 0 members"
	)
	if empty_rows.size() == 1 and empty_rows[0] is Control:
		_fits_within(empty_rows[0] as Control, party_hud, "PartyHud 'No party' label")

	PartyManager.reset()
	await get_tree().process_frame
	_check_party_hud_rows(party_hud, 1, "1 member (restored)")


func _check_party_hud_rows(party_hud: PartyHud, expected_count: int, label: String) -> void:
	_fits(party_hud, "PartyHud with %s" % label)
	var rows := party_hud.get_node("Rows/Members").get_children()
	_expect(
		rows.size() == expected_count,
		"PartyHud row count is %d (%s)" % [expected_count, label]
	)
	var prev_row: Control = party_hud.get_node("Rows/Header") as Control
	_fits_within(prev_row, party_hud, "PartyHud Header (%s)" % label)
	for i in rows.size():
		var row := rows[i] as Control
		if row == null:
			_fail("PartyHud row %d is not a Control (%s)" % [i, label])
			continue
		_fits_within(row, party_hud, "PartyHud row %d (%s)" % [i, label])
		_no_overlap(prev_row, row, "PartyHud row %d predecessor" % i, "PartyHud row %d" % i)
		var name_lbl := row.get_node_or_null("Name") as Control
		var hp_lbl := row.get_node_or_null("Hp") as Control
		if name_lbl != null and hp_lbl != null:
			_fits_within(name_lbl, row, "PartyHud row %d Name (%s)" % [i, label])
			_fits_within(hp_lbl, row, "PartyHud row %d Hp (%s)" % [i, label])
			_no_overlap(name_lbl, hp_lbl, "PartyHud row %d Name" % i, "PartyHud row %d Hp" % i)
		prev_row = row


func _check_pause_menu() -> void:
	print("-- pause menu")
	PartyManager.add_member(ROOK_DEF.create_member())
	var recruit := PartyManager.members[1]
	recruit.hp = recruit.max_hp - 3
	_expect(GameManager.request_pause(), "transitions to PAUSE")
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.PAUSE), "state is PAUSE")
	_expect_menu_exclusive("PauseMenu")
	_expect(not (_main.get_node("UI/PartyHud") as Control).visible, "PartyHud hidden in PAUSE")
	_expect(not (_main.get_node("UI/CombatHud") as Control).visible, "CombatHud hidden in PAUSE")

	var buttons := _main.get_node("UI/Menus/PauseMenu/Buttons") as Control
	var resume := _main.get_node("UI/Menus/PauseMenu/Buttons/Resume") as Control
	var restart := _main.get_node("UI/Menus/PauseMenu/Buttons/Restart") as Control
	var title := _main.get_node("UI/Menus/PauseMenu/Title") as Control
	var party_panel := _main.get_node("UI/Menus/PauseMenu/PartyPanel") as PartyPanel
	_expect(
		party_panel.open_slot() == 0 and party_panel._boxes[0].is_visible_in_tree(),
		"opening pause immediately shows the first party member's stats"
	)
	_fits(buttons, "PauseMenu/Buttons")
	_fits(resume, "PauseMenu Resume button")
	_fits(restart, "PauseMenu Restart button")
	_fits(title, "PauseMenu Title")
	_no_overlap(resume, restart, "PauseMenu Resume", "PauseMenu Restart")
	_no_overlap(buttons, title, "PauseMenu/Buttons", "PauseMenu/Title")
	for child in party_panel.get_children():
		var ctrl := child as Control
		if ctrl == null or not ctrl.visible:
			continue
		_fits(ctrl, "PauseMenu/PartyPanel child (%s)" % ctrl.name)
		_no_overlap(buttons, ctrl, "PauseMenu/Buttons", "PartyPanel/%s" % ctrl.name)
		_no_overlap(title, ctrl, "PauseMenu/Title", "PartyPanel/%s" % ctrl.name)

	var slots := party_panel.slot_buttons()
	_expect(slots.size() == 2 and party_panel._slot_buttons[2].disabled,
		"only occupied party slots are selectable")
	_expect(resume.get_node(resume.focus_neighbor_left) == slots[1],
		"pause focus ring reaches the recruited member")
	_no_overlap(party_panel._boxes[0], slots[0], "open stats card", "party slot")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = slots[1].get_global_rect().get_center()
	click.pressed = true
	get_viewport().push_input(click)
	click = click.duplicate()
	click.pressed = false
	get_viewport().push_input(click)
	_expect(party_panel.open_slot() == 1 and not party_panel._boxes[0].visible,
		"clicking a recruit replaces the first party card")
	_expect(party_panel._stat_labels[1][0].text == "HP: %d/%d" % [recruit.hp, recruit.max_hp],
		"recruited member's card shows current HP")
	slots[0].grab_focus()
	var confirm := InputEventAction.new()
	confirm.action = &"ui_accept"
	confirm.pressed = true
	get_viewport().push_input(confirm)
	confirm = confirm.duplicate()
	confirm.pressed = false
	get_viewport().push_input(confirm)
	_expect(party_panel.open_slot() == 0, "keyboard or controller confirm opens the focused card")

	# The picks row draws its text: a wrapping, clipping Label shorter than one line draws nothing
	var picks_row: Label = party_panel._stat_labels[0][party_panel.PICKS_ROW]
	_expect(picks_row.text == "No picks yet" and picks_row.get_visible_line_count() == 1,
		"the picks row shows 'No picks yet' before any pick (%d lines visible)" % picks_row.get_visible_line_count())
	var hero_picks := PartyManager.members[0].learned_abilities
	hero_picks.append(load("res://combat/abilities/bless.tres"))
	party_panel.refresh()
	_expect(picks_row.text == "Bless" and picks_row.get_visible_line_count() == 1,
		"the picks row shows a learned ability (%d lines visible)" % picks_row.get_visible_line_count())
	hero_picks.resize(hero_picks.size() - 1)
	party_panel.refresh()
	# Every party class's STR/DEX/INT line fits its row whole, since the row clips
	var stat_row: Label = party_panel._stat_labels[0][2]
	for sheet in ["fighter", "archer", "healer", "mage"]:
		var line := PartyPanel.stat_line(load("res://entities/stats/%s.tres" % sheet))
		var width := party_panel.FONT.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, party_panel.FONT_SIZE).x
		_expect(width <= stat_row.size.x, "the %s's stat line '%s' fits its row (%d of %d px)" % [sheet, line, width, stat_row.size.x])

	# A long picks list grows the open card upward, and the title makes way for it
	await get_tree().create_timer(0.3, true).timeout  # let the card finish sliding up
	var title_top := title.get_global_rect().position.y
	var hero := PartyManager.members[0]
	var picks_before := hero.learned_abilities.size()
	for ability_id in ["hunters_mark", "bless", "brace", "fleet", "frost_nova", "hex", "regenerate", "ray_of_frost"]:
		hero.learned_abilities.append(load("res://combat/abilities/%s.tres" % ability_id))
	party_panel.refresh()
	var tall := party_panel._boxes[0]
	_expect(tall.size.y > party_panel.BIG_LEFT.size.y, "a long picks list makes the open card taller")
	_fits(tall, "PauseMenu tall party card")
	_expect(is_equal_approx(tall.get_global_rect().end.y, party_panel.STRIP_Y), "the tall card's bottom stays on the name strip")
	_expect(title.get_global_rect().position.y < title_top, "the title lifts to make room for a tall card")
	_fits(title, "PauseMenu Title over a tall card")
	_no_overlap(buttons, title, "PauseMenu/Buttons", "PauseMenu/Title over a tall card")
	_no_overlap(title, tall, "PauseMenu/Title", "tall party card")
	_no_overlap(buttons, tall, "PauseMenu/Buttons", "tall party card")
	hero.learned_abilities.resize(picks_before)
	party_panel.refresh()
	_expect(is_equal_approx(title.get_global_rect().position.y, title_top), "the title drops back when the card does")

	_expect(GameManager.resume_from_pause(), "resumes from PAUSE to EXPLORATION")
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "back in EXPLORATION after resume")
	_expect(party_panel.open_slot() == -1, "resuming closes the selected card")
	PartyManager.reset()


func _check_victory_menu() -> void:
	print("-- victory menu")
	_expect(GameManager.declare_victory(), "transitions to VICTORY")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.VICTORY), "state is VICTORY")
	_expect_menu_exclusive("VictoryMenu")
	_expect(not (_main.get_node("UI/PartyHud") as Control).visible, "PartyHud hidden in VICTORY")
	_expect(not (_main.get_node("UI/CombatHud") as Control).visible, "CombatHud hidden in VICTORY")
	var panel := _main.get_node("UI/Menus/VictoryMenu") as Control
	var title := _main.get_node("UI/Menus/VictoryMenu/VBox/Title") as Control
	var play_again := _main.get_node("UI/Menus/VictoryMenu/VBox/PlayAgain") as Control
	_fits(panel, "VictoryMenu")
	_fits(play_again, "VictoryMenu PlayAgain button")
	_fits_within(play_again, panel, "VictoryMenu PlayAgain button")
	_no_overlap(title, play_again, "VictoryMenu title", "VictoryMenu PlayAgain button")
	_expect(GameManager.change_state(GameManager.State.MAIN_MENU), "VICTORY -> MAIN_MENU")
	_expect(GameManager.change_state(GameManager.State.EXPLORATION), "MAIN_MENU -> EXPLORATION")
	await get_tree().process_frame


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
	_expect(not (_main.get_node("UI/PartyHud") as Control).visible, "PartyHud hidden in COMBAT")
	_expect_menu_exclusive("")
	_fits(hud.get_node("TurnOrder") as Control, "the turn order bar")
	_fits(hud.get_node("UnitInfo") as Control, "the unit info panel")
	_fits(hud.get_node("Actions") as Control, "the ability bar")
	# `Actions` sits at fixed offsets, so it fits the viewport whether or not its contents
	# have burst out of it. This is the check that notices.
	_fits_within(
		hud.get_node("Actions/Bar") as Control,
		hud.get_node("Actions") as Control,
		"the ability bar's buttons"
	)
	# The panels must also not sit on top of each other, or one of them is unreadable.
	var turn_order := (hud.get_node("TurnOrder") as Control).get_global_rect()
	var info := (hud.get_node("UnitInfo") as Control).get_global_rect()
	var actions := (hud.get_node("Actions") as Control).get_global_rect()
	_expect(
		not info.intersects(actions),
		"the unit info panel and the ability bar do not overlap"
	)
	var actor := combat.current_actor as Character
	actor.has_action = false
	EventBus.combat_state_changed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var unavailable := hud.get_node("UnitInfo/Fields/UnavailableAction") as Label
	_expect(unavailable.is_visible_in_tree(), "the action refusal is visible")
	_fits_within(unavailable, hud.get_node("UnitInfo") as Control, "the short action refusal")
	actor.has_action = true
	EventBus.combat_state_changed.emit()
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
	await _check_ability_bar_loadouts(hud, combat)


## The bar is rebuilt from the actor's loadout every turn, and every stat preset shipped so
## far has at most two abilities, so nothing in the live scene ever asks it for three. These
## checks ask it directly, with a synthetic actor, because the fit has to be designed rather
## than discovered: #96 adds a third ability to the mage.
##
## Asserting that `Actions` fits the viewport is not enough on its own -- it is anchored at
## fixed offsets, so it passes whether or not its contents have burst out of it. What binds
## is `Bar` and every button staying inside `Actions`, and `Actions` staying off `UnitInfo`
## in the bottom-left.
func _check_ability_bar_loadouts(hud: CombatHud, combat: Node) -> void:
	var bar := hud.get_node("Actions/Bar") as AbilityBar
	var actions := hud.get_node("Actions") as Control
	var info := hud.get_node("UnitInfo") as Control
	var restore: Character = combat.current_actor as Character
	for label: String in BAR_LOADOUTS:
		var names: Array = BAR_LOADOUTS[label]
		var actor := _synthetic_actor(names)
		bar.show_actor(actor)
		await get_tree().process_frame
		await get_tree().process_frame
		print("-- ability bar: %s" % label)
		_fits(actions, "Actions with %s" % label)
		_fits_within(bar, actions, "Bar with %s" % label)
		_no_overlap(actions, info, "Actions with %s" % label, "UnitInfo")
		for child in bar.get_children():
			var button := child as Button
			if button == null or not button.visible:
				continue
			var what := "%s button '%s' (%s)" % [
				"end turn" if button.name == "EndTurn" else "ability",
				button.text, label,
			]
			_fits(button, what)
			_fits_within(button, actions, what)
		_expect(
			bar.get_child_count() == names.size() + 1,
			"the bar built %d ability buttons plus End turn (%s)" % [names.size(), label]
		)
		actor.free()
	bar.show_actor(restore)
	await get_tree().process_frame


## A combatant that exists only to be measured: the loadout's display names, one use each
## on the limited ones so the pip row is drawn, and both action resources unspent so no
## button greys out. A greyed-out button is still laid out, but it cannot take focus, and a
## bar measured with half its buttons disabled is not the bar the player sees.
func _synthetic_actor(names: Array) -> Character:
	var stats := CharacterStats.new()
	stats.display_name = "Measured"
	var abilities: Array[AbilityData] = []
	var uses: Dictionary[AbilityData, int] = {}
	for i in names.size():
		var ability := AbilityData.new()
		ability.id = StringName("measured_%d" % i)
		ability.display_name = String(names[i])
		# Alternating, so the worst case includes a button with pips under its label and one
		# without: the pip row is pinned inside the button and must not widen it.
		if i % 2 == 0:
			uses[ability] = 1
		abilities.append(ability)
	stats.abilities = abilities
	stats.uses = uses
	var actor := Character.new()
	actor.data = PartyMemberData.new(&"measured", "Measured", stats)
	actor.is_player_side = true
	actor.has_action = true
	actor.has_bonus_action = true
	actor.moves_left = stats.move_range
	return actor


func _check_game_over_menu() -> void:
	print("-- game over menu")
	_expect(GameManager.declare_game_over(), "transitions to GAME_OVER")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.GAME_OVER), "state is GAME_OVER")
	_expect_menu_exclusive("GameOverMenu")
	_expect(not (_main.get_node("UI/PartyHud") as Control).visible, "PartyHud hidden in GAME_OVER")
	_expect(not (_main.get_node("UI/CombatHud") as Control).visible, "CombatHud hidden in GAME_OVER")
	var panel := _main.get_node("UI/Menus/GameOverMenu") as Control
	var title := _main.get_node("UI/Menus/GameOverMenu/VBox/Title") as Control
	var retry := _main.get_node("UI/Menus/GameOverMenu/VBox/Retry") as Control
	var restart := _main.get_node("UI/Menus/GameOverMenu/VBox/Restart") as Control
	_fits(panel, "GameOverMenu")
	_fits(retry, "GameOverMenu Retry button")
	_fits(restart, "GameOverMenu Restart button")
	_fits_within(retry, panel, "GameOverMenu Retry button")
	_fits_within(restart, panel, "GameOverMenu Restart button")
	_no_overlap(title, retry, "GameOverMenu title", "GameOverMenu Retry button")
	_no_overlap(retry, restart, "GameOverMenu Retry button", "GameOverMenu Restart button")
