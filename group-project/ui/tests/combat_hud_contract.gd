## Checks the combat HUD contract (board item #25) against a real battle: the bar reflects
## the rules rather than keeping a copy of them, an armed ability plus a picked cell goes
## through `CombatManager` and nowhere else, and the HUD never claims an action the command
## layer would refuse.
##
## Run it from the project root:
##     godot --headless --path . ui/tests/combat_hud_contract.tscn
##
## Headless is fine: the HUD is Controls and the fight is a loop, neither of which needs a
## window. It drives `main.tscn` rather than a mock, because the failure worth catching is
## the HUD and the command layer disagreeing -- a button that stays lit after the action it
## costs has been spent, or a move the bar permits and `MoveCommand` then refuses.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")
const SWORD: AbilityData = preload("res://combat/abilities/sword.tres")
const POTION: AbilityData = preload("res://combat/abilities/health_potion.tres")
## A fight that stalls would otherwise hang the run forever.
const PATIENCE_SEC := 10.0

var _failures: int = 0
var _main: Node = null
var _hud: CombatHud = null
var _combat: Node = null


func _ready() -> void:
	_main = MAIN.instantiate()
	# Set before `_ready` runs: the HUD takes the party's turns off the AI in its own
	# `_ready`, and after that the battle loop has already read the flag.
	_hud = _main.get_node("UI/CombatHud")
	_hud.drive_player_turns = true
	add_child(_main)
	_combat = _main.get_node("Combat")
	await get_tree().process_frame

	_expect(not _hud.visible, "the HUD is not up outside combat")
	_expect(
		not _combat.auto_play_party,
		"turning the HUD on takes the party's turns away from the AI"
	)

	if not await _start_battle_and_wait_for_the_party():
		_finish()
		return
	_check_turn_order()
	_check_unit_info()
	_check_bar_reflects_the_rules()
	await _check_focus_handling()
	# Ending the turn is checked before anything is swung, because a sword that kills the
	# last slime ends the fight and there would be no turn left to pass on.
	_check_target_sides()
	_check_armed_follows_the_rules()
	_check_hover_feedback()
	await _check_end_turn()
	if await _wait_for_player_turn():
		await _check_targeting()
	_finish()


func _finish() -> void:
	if _failures == 0:
		print("combat HUD contract: all checks passed")
	else:
		printerr("combat HUD contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _bar() -> AbilityBar:
	return _hud.get_node("Actions/Bar") as AbilityBar


func _buttons() -> Array[AbilityButton]:
	var out: Array[AbilityButton] = []
	for child in _bar().get_children():
		if child is AbilityButton:
			out.append(child as AbilityButton)
	return out


func _hero() -> Character:
	return _combat.current_actor as Character


func _enemy() -> Character:
	for actor in _hud.combatants():
		if not actor.is_player_side and not actor.is_knocked_out():
			return actor
	return null


## Starts the default slime fight and waits for a turn that belongs to the player, since
## the enemy may well roll higher initiative and go first.
func _start_battle_and_wait_for_the_party() -> bool:
	print("-- a battle starts")
	EventBus.encounter_started.emit({})
	if not await _wait_for_player_turn():
		return false
	_expect(_hud.visible, "the HUD comes up with the fight and waits on the player")
	return true


## Spins until it is the party's turn again. The enemy may roll higher initiative and go
## first, and after a passed turn it certainly does.
func _wait_for_player_turn() -> bool:
	var deadline := Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if not GameManager.is_state(GameManager.State.COMBAT):
			_fail("the fight ended before the party got another turn")
			return false
		var actor := _combat.current_actor as Character
		if actor != null and actor.is_player_side:
			return true
	_fail("no player turn arrived within %.0fs" % PATIENCE_SEC)
	return false


func _check_turn_order() -> void:
	print("-- turn order is initiative order")
	var bar := _hud.get_node("TurnOrder/Entries") as TurnOrderBar
	_expect(not bar.is_empty(), "the queue is built once the fight begins")
	var combatants := _hud.combatants()
	_expect(bar.get_child_count() == combatants.size(), "one entry per combatant")
	# Initiative is d20 + dex rolled once at the start, so the bar must be sorted by it,
	# descending, and must not re-sort per turn.
	var previous := 9999
	for entry in bar.get_children():
		var shown := (entry.get_node("Name") as Label).text
		var named: Character = null
		for actor in combatants:
			if actor.data.display_name == shown:
				named = actor
		if named == null:
			_fail("turn order entry '%s' names nobody in the fight" % shown)
			continue
		if named.initiative > previous:
			_fail("turn order is not sorted by initiative (%d after %d)"
				% [named.initiative, previous])
		previous = named.initiative
	if _failures == 0:
		print("  ok: sorted by initiative, highest first")
	# Nobody acting -- between turns -- is not the same as an actor the bar does not know.
	# The first clears the marker; the second must leave the round's progress alone.
	bar.mark_current(null)
	var marked := 0
	for i in bar.get_child_count():
		var icon := bar.get_child(i).get_node("Marker") as TextureRect
		if (icon.texture as AtlasTexture).region == TurnOrderBar.CURRENT_REGION:
			marked += 1
	_expect(marked == 0, "with nobody acting, no entry is marked as acting")
	bar.mark_current(_hero())
	# The queue is a round robin, so a combatant's place in it is also its progress through
	# the round. The markers have to say so, or the bar shows an order without a position.
	var current := -1
	for i in bar.get_child_count():
		if (bar.get_child(i).get_node("Name") as Label).theme_type_variation == &"TooltipName":
			current = i
	_expect(current >= 0, "the acting combatant is marked out from the rest")
	for i in bar.get_child_count():
		var icon := bar.get_child(i).get_node("Marker") as TextureRect
		var region: Rect2 = (icon.texture as AtlasTexture).region
		var wanted := (
			TurnOrderBar.DONE_REGION if i < current
			else (TurnOrderBar.CURRENT_REGION if i == current else TurnOrderBar.WAITING_REGION)
		)
		_expect(
			region == wanted,
			"entry %d carries the %s marker" % [
				i, "done" if i < current else ("current" if i == current else "waiting")
			]
		)


func _check_unit_info() -> void:
	print("-- the panel reads the actor, not a copy of it")
	var hero := _hero()
	var hp := _hud.get_node("UnitInfo/Fields/Hp") as Label
	_expect(
		hp.text == "HP %d/%d" % [hero.data.hp, hero.data.max_hp],
		"HP is whatever the fighter's own data says (%s)" % hp.text
	)
	var resources := _hud.get_node("UnitInfo/Fields/Resources") as Label
	_expect(
		resources.text.contains("Move %d/%d" % [hero.moves_left, hero.data.move_range]),
		"so is the move budget (%s)" % resources.text
	)
	# A hit landing anywhere must reach the panel without anything polling.
	hero.apply_damage(1)
	_expect(
		hp.text == "HP %d/%d" % [hero.data.hp, hero.data.max_hp],
		"damage lands on the panel through hp_changed, not a poll"
	)


func _check_bar_reflects_the_rules() -> void:
	print("-- the bar greys out what the command layer would refuse")
	var hero := _hero()
	var buttons := _buttons()
	_expect(
		buttons.size() == hero.data.abilities.size(),
		"one button per ability the actor actually has"
	)
	for button in buttons:
		_expect(
			button.disabled == not TooltipText.is_payable(button.ability, hero),
			"%s is enabled exactly when it is payable" % button.ability.id
		)
	# The potion is limited; its pip row has to show the archetype's count, not a guess.
	for button in buttons:
		if button.ability != POTION:
			continue
		var pips := button.get_node("Pips") as UsesPips
		_expect(
			pips.visible and int(hero.data.stats.uses.get(POTION, 0)) > 0,
			"a limited ability shows a pip row"
		)
	for button in buttons:
		if button.ability == SWORD:
			continue
		var pips := button.get_node("Pips") as UsesPips
		if button.ability.id == &"sword":
			_expect(not pips.visible, "an unlimited ability shows no pips at all")


## A turn has to be playable on a pad, the keyboard has to come back afterwards, and a
## mouse-and-keyboard player must never be given it at all.
##
## Two failures live here, both silent. `InputController` stands down while any Control
## holds the keyboard, so a button still focused once the bar's part of the turn is over
## leaves the player unable to move the cell cursor. And a focused Button eats Space and
## Enter -- both bound to `confirm` -- so focus handed to somebody playing with a mouse
## fires their first ability for them.
func _check_focus_handling() -> void:
	print("-- the bar takes the keyboard for the pad, and only for the pad")
	var input := _main.get_node("InputController") as InputController
	# A real pad button, not an `InputEventAction`: an action carries no device, so the
	# controller cannot tell what is in the player's hands from one.
	_press_pad(JOY_BUTTON_DPAD_UP)
	await get_tree().process_frame
	_expect(input.is_pad_driving(), "a d-pad press marks the pad as the device in use")

	# Re-enter the turn-start path now that there is a pad: the turn itself began before
	# this test had pressed anything.
	_hud._on_turn_started(_hero())
	var end_turn := _hud.get_node("Actions/Bar/EndTurn") as Button
	var ring: Array[Button] = []
	for button in _buttons():
		ring.append(button)
	ring.append(end_turn)
	var wrapped := true
	for i in ring.size():
		var right := ring[i].get_node_or_null(ring[i].focus_neighbor_right)
		var left := ring[i].get_node_or_null(ring[i].focus_neighbor_left)
		if right != ring[(i + 1) % ring.size()] or left != ring[(i - 1 + ring.size()) % ring.size()]:
			wrapped = false
	_expect(
		wrapped,
		"the %d buttons name their neighbours and wrap, instead of inheriting tree order"
			% ring.size()
	)
	_expect(
		_focus_owner() == _first_usable(),
		"a pad player's turn starts with the keyboard on the first thing the actor can do (got %s)"
			% [_focus_name()]
	)

	_arm_sword()
	_expect(_bar().armed == SWORD, "arming the sword arms it")
	_expect(
		_focus_owner() == null,
		"and releases the keyboard, because the target has to come off the grid"
	)

	# Cancel is a toggle, and it has to work in both directions: a one-way release leaves a
	# pad player pointing at the board with End Turn out of reach and the turn still live.
	_hud._on_cancel()
	_expect(_bar().armed == null, "cancel disarms")
	_expect(
		_focus_owner() == _first_usable(),
		"and gives the keyboard back to the bar, which is what the player is choosing from"
	)
	_hud._on_cancel()
	_expect(_focus_owner() == null, "cancelling again hands the keyboard to the board")
	_hud._on_cancel()
	_expect(
		_focus_owner() == _first_usable(),
		"and cancelling from the board brings it back, so neither end is a dead end (got %s)"
			% [_focus_name()]
	)

	# The same signal path a landed ability takes: `_on_cell_selected` disarms once the
	# command goes through, and the keyboard has to come back with it.
	_arm_sword()
	_expect(_focus_owner() == null, "armed again, the board has the keyboard")
	_bar().disarm()
	_expect(
		_focus_owner() == _first_usable(),
		"a disarm the player did not ask for still hands the keyboard back (got %s)"
			% [_focus_name()]
	)

	# Pausing must drop bar focus so nothing behind the pause screen keeps eating confirm,
	# and resuming on a pad brings it back.
	GameManager.request_pause()
	_expect(
		not _bar().holds_keyboard(),
		"pausing drops the bar's keyboard focus (got %s)" % [_focus_name()]
	)
	GameManager.resume_from_pause()
	_expect(
		_focus_owner() == _first_usable(),
		"and resuming on a pad hands it back (got %s)" % [_focus_name()]
	)
	# Pausing on a pad and switching to the mouse before resuming must leave nothing focused.
	GameManager.request_pause()
	_move_mouse_onto_the_hud()
	await get_tree().process_frame
	GameManager.resume_from_pause()
	_expect(
		_focus_owner() == null,
		"resuming after switching to mouse in pause leaves nothing focused (got %s)"
			% [_focus_name()]
	)
	_press_pad(JOY_BUTTON_DPAD_UP)
	await get_tree().process_frame
	_hud._on_turn_started(_hero())

	# And the other device. Switching to the mouse drops focus immediately, and a mouse
	# player's turn must start with nothing focused.
	_move_mouse_onto_the_hud()
	await get_tree().process_frame
	_expect(not input.is_pad_driving(), "a mouse motion marks the mouse as the device in use")
	_expect(
		_focus_owner() == null,
		"switching to the mouse mid-turn drops the bar's keyboard focus immediately (got %s)"
			% [_focus_name()]
	)
	_hud._on_turn_started(_hero())
	_expect(
		_focus_owner() == null,
		"so a mouse player's turn starts with nothing holding the keyboard (got %s)"
			% [_focus_name()]
	)
	# Back to the pad for the checks that follow, and the cursor's hover is cleared so the
	# hover readout starts where the next check expects it.
	_press_pad(JOY_BUTTON_DPAD_UP)
	await get_tree().process_frame
	_hud._on_turn_started(_hero())
	input.hover_cleared.emit()


func _focus_owner() -> Control:
	return get_viewport().gui_get_focus_owner()


func _focus_name() -> String:
	var holder := _focus_owner()
	return String(holder.name) if holder != null else "nothing"


## The button a turn should open on: the first the actor can afford, since Godot will not
## focus a disabled one.
func _first_usable() -> Button:
	for button in _buttons():
		if not button.disabled:
			return button
	return _hud.get_node("Actions/Bar/EndTurn") as Button


## Which buttons are pressable, for a failure message that says why focus landed where it
## did instead of only naming the node.
func _bar_state() -> String:
	var parts: PackedStringArray = []
	for button in _buttons():
		parts.append("%s%s" % [button.name, " (greyed)" if button.disabled else ""])
	parts.append("EndTurn")
	return "bar: " + ", ".join(parts)


func _arm_sword() -> void:
	for button in _buttons():
		if button.ability == SWORD:
			button.emit_signal("pressed")
			return


## A real gamepad button, pressed and let go, so the controller sees the device.
func _press_pad(button: int) -> void:
	var down := InputEventJoypadButton.new()
	down.button_index = button
	down.pressed = true
	Input.parse_input_event(down)
	var up := InputEventJoypadButton.new()
	up.button_index = button
	up.pressed = false
	Input.parse_input_event(up)


## Aimed at the unit info panel rather than at the board: a `PanelContainer` stops the
## motion, so the mouse is seen without a cell hover being resolved under it.
func _move_mouse_onto_the_hud() -> void:
	var panel := _hud.get_node("UnitInfo") as Control
	var event := InputEventMouseMotion.new()
	event.position = panel.global_position + panel.size * 0.5
	event.global_position = event.position
	Input.parse_input_event(event)


func _check_targeting() -> void:
	print("-- arm, then pick a target")
	var hero := _hero()
	var enemy := _enemy()
	if enemy == null:
		_fail("no living enemy to target")
		return
	# The slime walks up to the hero on its own turn, so the board is arranged here rather
	# than assumed: the out-of-reach case needs a known distance. Cells are picked off the
	# real grid rather than by arithmetic, because an offset can land outside it or on a
	# wall, which is what `Pathfinder.is_walkable` is for.
	var approach: Variant = _free_cell_beside(enemy.cell)
	if approach == null:
		_fail("no walkable cell next to the enemy to approach from")
		return
	var step: Vector2i = approach
	var away := step - enemy.cell
	var start: Vector2i = step + away * 3
	if not Pathfinder.is_walkable(start) or _hud.occupant_of(start) != null:
		_fail("no walkable cell %s to start out of reach from" % start)
		return
	hero.cell = start
	var sword_button: AbilityButton = null
	for button in _buttons():
		if button.ability == SWORD:
			sword_button = button
	if sword_button == null:
		_fail("the fighter has no sword button")
		return

	sword_button.emit_signal("pressed")
	_expect(_bar().armed == SWORD, "pressing an ability arms it rather than firing it")

	# Out of reach. The HUD does not check range -- it hands the command layer the move and
	# lets it refuse, which is the only way the two can never disagree.
	var distance := absi(hero.cell.x - enemy.cell.x) + absi(hero.cell.y - enemy.cell.y)
	_expect(distance > SWORD.max_range, "the enemy starts outside sword reach (%d cells)" % distance)
	var before_hp := enemy.data.hp
	_hud._on_cell_selected(enemy.cell)
	_expect(enemy.data.hp == before_hp, "an out-of-reach swing lands nothing")
	_expect(hero.has_action, "and spends nothing")
	_expect(_bar().armed == SWORD, "and leaves the ability armed, since nothing was decided")

	# Walk into reach. Nothing armed would have moved; with something armed, a move needs
	# the ability dropped first, which is what cancel is for.
	_hud._on_cancel()
	_expect(_bar().armed == null, "cancel disarms")
	var moves_before := hero.moves_left
	_hud._on_cell_selected(step)
	_expect(hero.cell == step, "with nothing armed, a picked cell is a move")
	_expect(hero.moves_left < moves_before, "which spends move budget")
	var resources := _hud.get_node("UnitInfo/Fields/Resources") as Label
	_expect(
		resources.text.contains("Move %d/%d" % [hero.moves_left, hero.data.move_range]),
		"and the panel follows it without being told (%s)" % resources.text
	)

	sword_button.emit_signal("pressed")
	before_hp = enemy.data.hp
	_hud._on_cell_selected(enemy.cell)
	_expect(enemy.data.hp < before_hp or enemy.is_knocked_out(), "in reach, the swing lands")
	_expect(not hero.has_action, "and the action is spent")
	_expect(_bar().armed == null, "a landed ability disarms")
	_expect(
		sword_button.disabled,
		"and its button greys out, because use_ability would now refuse it"
	)
	# The whole turn was spent on the board, so this is the press that would otherwise
	# leave a pad player stranded there with the turn still running. A sword that killed
	# the last enemy is the other case: CombatManager ends the turn immediately (`current_actor`
	# becomes null while TURN_DELAY_SEC ticks down to `_finish`), and nothing should hold
	# the keyboard at all.
	if _combat.current_actor == hero and GameManager.is_state(GameManager.State.COMBAT):
		# On a button the player can still press, rather than on one particular button:
		# the swing has just greyed out the sword, and which ability is left depends on
		# what the turn had already spent.
		var holder := _focus_owner()
		_expect(
			holder != null and _bar().is_ancestor_of(holder) and not (holder as Button).disabled,
			"and the keyboard comes back to a button that can still be pressed, so the turn can be ended (got %s, %s)"
				% [_focus_name(), _bar_state()]
		)
	else:
		_expect(
			_focus_owner() == null,
			"and the swing ended the turn, so nothing is left holding the keyboard (got %s)"
				% [_focus_name()]
		)


## An ability aimed at an enemy must not land on an ally, and one aimed at yourself must
## not land on anyone else. `AbilityCommand` checks neither, so if the HUD resolved a cell
## to whoever happened to be standing on it, an armed sword would hit a party member.
func _check_target_sides() -> void:
	print("-- a cell resolves to a target the ability will accept")
	var hero := _hero()
	var enemy := _enemy()
	if enemy == null:
		_fail("no living enemy")
		return
	_expect(
		_hud._target_for(SWORD, enemy.cell) == enemy,
		"an enemy-aimed ability resolves an enemy's cell to that enemy"
	)
	_expect(
		_hud._target_for(SWORD, hero.cell) == null,
		"and refuses to resolve an ally's cell at all"
	)
	_expect(
		_hud._target_for(POTION, hero.cell) == hero,
		"a self-aimed ability resolves your own cell to you"
	)
	_expect(
		_hud._target_for(POTION, enemy.cell) == null,
		"and will not be aimed at an enemy"
	)
	_expect(
		_hud._target_for(SWORD, Vector2i(99, 99)) == null,
		"an empty cell resolves to nobody"
	)


## An ability whose cost gets spent elsewhere must not stay armed: its button greys out,
## which means it can no longer be clicked off, and every picked cell would go on taking
## the ability branch and failing.
func _check_armed_follows_the_rules() -> void:
	print("-- arming cannot outlive what pays for it")
	var hero := _hero()
	if not hero.has_action:
		_expect(true, "the action is already spent; nothing to check here")
		return
	for button in _buttons():
		if button.ability == SWORD:
			button.emit_signal("pressed")
	_expect(_bar().armed == SWORD, "armed")
	hero.pay(SWORD.cost)
	_bar().refresh()
	_expect(_bar().armed == null, "spending the action it costs disarms it")
	# Hand the action back: the checks after this one need a turn with something left in
	# it, and spending it was this check's own doing rather than the fight's.
	hero.has_action = true
	_bar().refresh()


func _check_hover_feedback() -> void:
	print("-- hover feedback reads reachable_cells() step cost")
	var hero := _hero()
	var enemy := _enemy()
	var input := _main.get_node("InputController") as InputController
	var hover_panel := _hud.get_node("HoverInfo") as PanelContainer
	_expect(not hover_panel.visible, "hover readout starts hidden before any cell hover")

	var reach: Dictionary[Vector2i, int] = _combat.reachable_cells()
	var one_step := Vector2i.ZERO
	var two_steps := Vector2i.ZERO
	var neg_cell := Vector2i.ZERO
	for cell: Vector2i in reach:
		if reach[cell] == 1 and one_step == Vector2i.ZERO:
			one_step = cell
		elif reach[cell] == 2 and two_steps == Vector2i.ZERO:
			two_steps = cell
		if cell.x < 0 and neg_cell == Vector2i.ZERO:
			neg_cell = cell

	if one_step != Vector2i.ZERO:
		input.cell_hovered.emit(one_step)
		_expect(
			hover_panel.visible and _hud.hover_text() == "Move: 1 step",
			"hovering 1-step reachable cell shows 'Move: 1 step' (got '%s')" % _hud.hover_text()
		)
	if two_steps != Vector2i.ZERO:
		input.cell_hovered.emit(two_steps)
		_expect(
			hover_panel.visible and _hud.hover_text() == "Move: 2 steps",
			"hovering 2-step reachable cell shows 'Move: 2 steps' (got '%s')" % _hud.hover_text()
		)

	# Regression check: moving from positive (0, 0) to negative (-1, 0) must not be wiped
	# by World's CellCursor emitting cell_hover_cleared for out-of-world coordinates.
	if neg_cell != Vector2i.ZERO:
		input.cell_hovered.emit(hero.cell)
		input.cell_hovered.emit(neg_cell)
		var expected_steps: int = reach[neg_cell]
		var wanted := "Move: %d %s" % [expected_steps, "step" if expected_steps == 1 else "steps"]
		_expect(
			hover_panel.visible and _hud.hover_text() == wanted,
			"hovering negative battlefield cell %s keeps hover intact ('%s')" % [neg_cell, _hud.hover_text()]
		)

	if enemy != null:
		input.cell_hovered.emit(enemy.cell)
		_expect(
			hover_panel.visible and not _hud.hover_text().begins_with("Move:"),
			"hovering an enemy cell does not advertise a move step cost ('%s')" % _hud.hover_text()
		)

	var far_cell := hero.cell + Vector2i(10, 0)
	if (
		not reach.has(far_cell)
		and _combat.get_node(^"Battlefield").model.in_bounds(far_cell)
		and _hud.occupant_of(far_cell) == null
	):
		input.cell_hovered.emit(far_cell)
		_expect(
			_hud.hover_text() == "Out of move range",
			"hovering out-of-range cell reports 'Out of move range' (got '%s')" % _hud.hover_text()
		)

	# Moving updates the hovered step cost without needing a new mouse event.
	for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var step_cell: Vector2i = hero.cell + offset
		var next_step: Vector2i = step_cell + offset
		if reach.get(step_cell, -1) == 1 and reach.get(next_step, -1) == 2:
			input.cell_hovered.emit(next_step)
			_expect(_hud.hover_text() == "Move: 2 steps", "before moving, %s costs 2 steps" % next_step)
			_hud._on_cell_selected(step_cell)
			_expect(
				_hud.hover_text() == "Move: 1 step",
				"after moving 1 step toward it, the same hovered cell updates to 'Move: 1 step' (got '%s')"
				% _hud.hover_text()
			)
			_combat.undo_move()
			_expect(
				_hud.hover_text() == "Move: 2 steps",
				"and undo_move() restores 'Move: 2 steps' (got '%s')" % _hud.hover_text()
			)
			break

	# Auto-play party clears hover feedback immediately.
	if one_step != Vector2i.ZERO:
		input.cell_hovered.emit(one_step)
		_combat.auto_play_party = true
		EventBus.combat_state_changed.emit()
		_expect(not hover_panel.visible, "auto_play_party clears hover feedback")
		_combat.auto_play_party = false
		EventBus.combat_state_changed.emit()
		_expect(hover_panel.visible, "and restoring player control restores hover feedback")

	input.hover_cleared.emit()
	_expect(not hover_panel.visible, "hover_cleared hides the hover readout")

	# Re-hover a cell, then verify arming an ability updates hover to targeting mode.
	if one_step != Vector2i.ZERO:
		input.cell_hovered.emit(one_step)
		for button in _buttons():
			if button.ability == SWORD:
				button.emit_signal("pressed")
				break
		_expect(
			hover_panel.visible and not _hud.hover_text().begins_with("Move:"),
			"arming an ability switches hover feedback from move cost to targeting ('%s')" % _hud.hover_text()
		)
		GameManager.request_pause()
		input.cancel_pressed.emit()
		_expect(_bar().armed == SWORD, "cancel_pressed during PAUSE does not disarm armed ability")
		# The same press closes the pause screen, because the menus take `cancel` from the
		# controller now instead of reading Escape themselves. So the fight is already back
		# by here, and resuming again would be an illegal transition.
		_expect(
			not GameManager.is_state(GameManager.State.PAUSE),
			"and it closes the pause screen, which is the menus' half of the same intent"
		)
		if GameManager.is_state(GameManager.State.PAUSE):
			GameManager.resume_from_pause()
		_hud._on_cancel()
		input.hover_cleared.emit()


## A walkable, unoccupied cell next to `cell`, or null. Returns the cell itself rather than
## the direction, so the caller can step further along the same axis.
func _free_cell_beside(cell: Vector2i) -> Variant:
	for offset: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var candidate: Vector2i = cell + offset
		if Pathfinder.is_walkable(candidate) and _hud.occupant_of(candidate) == null:
			return candidate
	return null


func _check_end_turn() -> void:
	print("-- ending the turn")
	var hero := _hero()
	var end_turn := _hud.get_node("Actions/Bar/EndTurn") as Button
	_expect(not end_turn.disabled, "the way out of a turn is never greyed out")
	# An ability left armed would still be armed when the turn came back round.
	for button in _buttons():
		if button.ability == SWORD:
			button.emit_signal("pressed")
	_expect(_bar().armed == SWORD, "something is armed going in")
	var reach: Dictionary[Vector2i, int] = _combat.reachable_cells()
	if not reach.is_empty():
		_main.get_node("InputController").cell_hovered.emit(reach.keys()[0])
	end_turn.emit_signal("pressed")
	_expect(_bar().armed == null, "ending the turn disarms")
	var hover_panel := _hud.get_node("HoverInfo") as PanelContainer
	_expect(not hover_panel.visible, "ending the turn hides hover feedback")
	var deadline := Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if _combat.current_actor != hero:
			_expect(true, "pressing it passes the turn on")
			# The release that matters most: the turn is over, so the world gets the
			# keyboard back whether the player ended the turn with a mouse or a pad.
			_expect(
				get_viewport().gui_get_focus_owner() == null,
				"and nothing is left holding the keyboard once the turn is somebody else's"
			)
			return
	_fail("the turn never ended")
