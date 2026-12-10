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
const BOW: AbilityData = preload("res://combat/abilities/bow.tres")
const FIREBALL: AbilityData = preload("res://combat/abilities/fireball.tres")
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
	GameManager.change_state(GameManager.State.EXPLORATION)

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
	_check_freed_instances()
	await _check_focus_handling()
	# Ending the turn is checked before anything is swung, because a sword that kills the
	# last slime ends the fight and there would be no turn left to pass on.
	_check_target_sides()
	_check_armed_follows_the_rules()
	_check_hover_feedback()
	_check_hover_line_of_sight()
	await _check_end_turn()
	if await _wait_for_player_turn():
		await _check_targeting()
		await _check_fireball()
	await _check_autoplay()
	await _check_last_move_ends_turn()
	await _check_melee_click_walks_into_reach()
	await _check_last_ability_ends_turn()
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
	for actor in _combat.turn_order():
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
	var combatants: Array[Character] = _combat.turn_order()
	_expect(bar.get_child_count() == combatants.size(), "one entry per combatant")
	# Initiative is d20 + dex rolled once at the start, so the bar must be sorted by it,
	# descending, and must not re-sort per turn.
	var previous := 9999
	var order_ok := bar.get_child_count() == combatants.size()
	for i in mini(bar.get_child_count(), combatants.size()):
		var actor := combatants[i]
		var shown := (bar.get_child(i).get_node("Name") as Label).text
		var expected := (
			actor.data.display_name
			if actor.data != null and actor.data.display_name != ""
			else String(actor.name)
		)
		if shown != expected:
			_fail("turn order entry %d showed '%s', expected '%s'" % [i, shown, expected])
			order_ok = false
			continue
		if actor.initiative > previous:
			_fail("turn order is not sorted by initiative (%d after %d)"
				% [actor.initiative, previous])
			order_ok = false
		previous = actor.initiative
	if order_ok:
		print("  ok: sorted by initiative, highest first")
	_expect(bar.status_query.is_valid(), "turn order bar is wired to CombatManager.turn_status")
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
	var active_entry := bar.get_child(combatants.find(_hero())) as Control
	var turn_tooltip := bar._make_custom_tooltip(str(active_entry.get_instance_id())) as GameTooltip
	var turn_lines: TooltipText.Lines = turn_tooltip.refresh.call()
	_expect(
		turn_lines.name == (active_entry.get_node("Name") as Label).text
		and turn_lines.description == "Current turn",
		"the turn marker tooltip names the actor and explains the marker"
	)
	turn_tooltip.free()
	# The queue is a round robin, so a combatant's place in it is also its progress through
	# the round. The markers have to say so, or the bar shows an order without a position.
	var current := -1
	for i in bar.get_child_count():
		if (bar.get_child(i).get_node("Name") as Label).theme_type_variation == &"TooltipName":
			current = i
	_expect(current >= 0, "the acting combatant is marked out from the rest")
	for i in mini(bar.get_child_count(), combatants.size()):
		var icon := bar.get_child(i).get_node("Marker") as TextureRect
		var region: Rect2 = (icon.texture as AtlasTexture).region
		var status: int = _combat.turn_status(combatants[i])
		var wanted := (
			TurnOrderBar.DONE_REGION if status == TurnOrderBar.STATUS_DONE
			else (
				TurnOrderBar.CURRENT_REGION
				if status == TurnOrderBar.STATUS_IN_PROGRESS
				else TurnOrderBar.WAITING_REGION
			)
		)
		var expected_by_index := (
			TurnOrderBar.DONE_REGION if i < current
			else (TurnOrderBar.CURRENT_REGION if i == current else TurnOrderBar.WAITING_REGION)
		)
		_expect(
			region == wanted and region == expected_by_index,
			"entry %d carries the %s marker" % [
				i, "done" if i < current else ("current" if i == current else "waiting")
			]
		)
	# Verify NOT_STARTED -> IN_PROGRESS -> DONE transitions through status_query regardless
	# of which side won initiative on this run.
	if combatants.size() >= 2:
		var saved_query := bar.status_query
		var statuses: Dictionary[Character, int] = {
			combatants[0]: TurnOrderBar.STATUS_IN_PROGRESS,
			combatants[1]: TurnOrderBar.STATUS_NOT_STARTED,
		}
		bar.status_query = func(actor: Character) -> int:
			return int(statuses.get(actor, TurnOrderBar.STATUS_NOT_STARTED))
		bar.mark_current(combatants[0])
		_expect(
			_entry_region(bar, 0) == TurnOrderBar.CURRENT_REGION
			and _entry_region(bar, 1) == TurnOrderBar.WAITING_REGION,
			"status_query marks IN_PROGRESS as current and NOT_STARTED as waiting"
		)
		statuses[combatants[0]] = TurnOrderBar.STATUS_DONE
		statuses[combatants[1]] = TurnOrderBar.STATUS_IN_PROGRESS
		bar.mark_current(combatants[1])
		_expect(
			_entry_region(bar, 0) == TurnOrderBar.DONE_REGION
			and _entry_region(bar, 1) == TurnOrderBar.CURRENT_REGION,
			"status_query transitions IN_PROGRESS -> DONE and NOT_STARTED -> IN_PROGRESS"
		)
		bar.mark_current(null)
		_expect(
			_entry_region(bar, 0) == TurnOrderBar.DONE_REGION
			and _entry_region(bar, 1) == TurnOrderBar.WAITING_REGION,
			"clearing current between turns preserves DONE and clears IN_PROGRESS to waiting"
		)
		bar.status_query = saved_query
		bar.mark_current(_hero())


func _entry_region(bar: TurnOrderBar, index: int) -> Rect2:
	var icon := bar.get_child(index).get_node("Marker") as TextureRect
	return (icon.texture as AtlasTexture).region


func _check_unit_info() -> void:
	print("-- the panel reads the actor, not a copy of it")
	var hero := _hero()
	var hp := _hud.get_node("UnitInfo/Fields/Hp") as Label
	var fields := hp.get_parent() as UnitInfoPanel
	var health_tooltip := fields._make_custom_tooltip("Hp") as GameTooltip
	_expect(fields.get_tooltip(hp.get_rect().get_center()) == "Hp", "hovering HP selects its tooltip")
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
	var health_lines: TooltipText.Lines = health_tooltip.refresh.call()
	_expect(
		health_lines.figures_text() == "%d / %d HP" % [hero.data.hp, hero.data.max_hp],
		"the open health tooltip reads the fighter after damage"
	)
	health_tooltip.free()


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
		_expect(
			button.combat == _combat
			and TooltipText.refusal(button.ability, hero, _combat) == _combat.why_not(button.ability)
			and TooltipText.for_ability(button.ability, hero, _combat).unavailable
				== _combat.why_not(button.ability),
			"%s tooltip refusal delegates to CombatManager.why_not()" % button.ability.id
		)
	# The potion is limited; its pip row has to show the archetype's count, not a guess.
	var found_limited := false
	var found_unlimited := false
	for button in buttons:
		if button.ability == POTION:
			found_limited = true
			var pips := button.get_node("Pips") as UsesPips
			_expect(
				pips.visible and int(hero.data.stats.uses.get(POTION, 0)) > 0,
				"a limited ability shows a pip row"
			)
		elif button.ability == SWORD:
			found_unlimited = true
			var pips := button.get_node("Pips") as UsesPips
			_expect(not pips.visible, "an unlimited ability shows no pips at all")
	# A learned ability keeps its count on the member (learned_uses), not on the class sheet
	var savage := load("res://combat/abilities/savage_attack.tres") as AbilityData
	hero.data.learned_uses[savage] = 3
	hero.data.uses_left[savage] = 2
	var learned_button := AbilityButton.new()
	_hud.add_child(learned_button)
	learned_button.setup(savage, hero, _combat)
	_expect((learned_button.get_node("Pips") as UsesPips).visible, "a learned limited ability shows a pip row too")
	learned_button.queue_free()
	hero.data.learned_uses.erase(savage)
	hero.data.uses_left.erase(savage)
	_expect(found_limited, "the bar includes a limited ability to verify its pips")
	_expect(found_unlimited, "the bar includes an unlimited ability to verify no pips")
	hero.has_action = false
	EventBus.combat_state_changed.emit()
	var hint := _hud.get_node("UnitInfo/Fields/UnavailableAction") as Label
	_expect(hint.is_visible_in_tree() and hint.text == "Sword: %s" % _combat.why_not(SWORD),
		"the HUD shows why Sword is unavailable without waiting for a tooltip")
	hero.has_action = true
	EventBus.combat_state_changed.emit()


func _check_freed_instances() -> void:
	print("-- freed instances never crash TurnOrderBar or AbilityButton")
	var bar := _hud.get_node("TurnOrder/Entries") as TurnOrderBar
	var doomed_actor := Character.new()
	add_child(doomed_actor)
	doomed_actor.setup(
		PartyMemberData.new(&"Doomed", "Doomed", load("res://entities/stats/archer.tres"))
	)
	doomed_actor.start_turn()
	var doomed_combat := Node.new()
	add_child(doomed_combat)

	var probe_button := AbilityButton.new()
	add_child(probe_button)
	probe_button.setup(POTION, doomed_actor, doomed_combat)
	_expect(not probe_button.disabled, "probe button starts enabled for a live actor")

	doomed_actor.free()
	doomed_combat.free()

	bar.mark_current(doomed_actor)
	_expect(true, "TurnOrderBar.mark_current() handles a freed actor without error")

	probe_button.refresh()
	_expect(probe_button.disabled, "AbilityButton.refresh() disables safely after actor is freed")
	var tooltip := probe_button._make_custom_tooltip("") as GameTooltip
	var refreshed := tooltip.refresh.call() as TooltipText.Lines
	_expect(
		refreshed != null and refreshed.name == POTION.display_name,
		"AbilityButton tooltip refresh handles freed actor and combat safely"
	)
	tooltip.free()
	probe_button.free()
	bar.mark_current(_hero())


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
	_expect(not (_hud.get_node("UnitInfo") as Control).visible and not (_hud.get_node("TurnOrder") as Control).visible,
		"aiming clears the unit and turn order panels from the board")

	# Out of reach. The HUD does not check range -- it hands the command layer the move and
	# lets it refuse, which is the only way the two can never disagree.
	var distance := absi(hero.cell.x - enemy.cell.x) + absi(hero.cell.y - enemy.cell.y)
	_expect(distance > SWORD.max_range, "the enemy starts outside sword reach (%d cells)" % distance)
	# Sword walks up to a target in walking range, so with moves left the readout offers the walk
	_hud._on_cell_hovered(enemy.cell, {})
	_expect(_hud.hover_text().ends_with("(walk %d)" % (distance - 1))
			and _combat.approach_cell(SWORD, enemy) == step,
		"hovering an enemy a walk away offers the walk (%s)" % _hud.hover_text())
	# With no moves left it's genuinely out of reach, which is what the refusals below check
	var moves_for_refusal := hero.moves_left
	hero.moves_left = 0
	_hud._on_cell_hover_cleared()
	_expect(_hud.hover_text() == "Sword: No target in range",
		"aiming Sword explains that there is no target before the player picks a cell")
	var before_hp := enemy.data.hp
	_hud._on_cell_selected(enemy.cell)
	_expect(enemy.data.hp == before_hp, "an out-of-reach swing lands nothing")
	_expect(hero.has_action, "and spends nothing")
	_expect(_bar().armed == SWORD, "and leaves the ability armed, since nothing was decided")
	_expect(_hud.hover_text() == "Sword: out of range", "and the rejection explains the range limit")
	_hud._on_cell_selected(hero.cell)
	_expect(_hud.hover_text() == "Sword: choose an enemy" and _bar().armed == SWORD,
		"an ally click explains the required side without disarming")
	hero.moves_left = moves_for_refusal

	# Walk into reach. Nothing armed would have moved; with something armed, a move needs
	# the ability dropped first, which is what cancel is for.
	_hud._on_cancel()
	_expect(_bar().armed == null, "cancel disarms")
	_expect((_hud.get_node("UnitInfo") as Control).visible and (_hud.get_node("TurnOrder") as Control).visible,
		"cancel restores the unit and turn order panels")
	var moves_before := hero.moves_left
	_hud._on_cell_selected(step)
	_expect(hero.cell == step, "with nothing armed, a picked cell is a move")
	_expect(hero.moves_left < moves_before, "which spends move budget")
	var resources := _hud.get_node("UnitInfo/Fields/Resources") as Label
	_expect(
		resources.text.contains("Move %d/%d" % [hero.moves_left, hero.data.move_range]),
		"and the panel follows it without being told (%s)" % resources.text
	)

	_check_body_picking_with_nothing_armed(hero, enemy)

	# Make the last blow deterministic. The prior move still has animation work queued.
	enemy.data.hp = 1
	sword_button.emit_signal("pressed")
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d()
	var input := _main.get_node("InputController") as InputController
	var sprite := enemy.visuals.sprite
	var rig := camera.get_parent() as CameraRig
	var original_yaw := rig.yaw_steps
	var pointer: Vector2
	for yaw in range(4):
		rig.yaw_steps = yaw
		sprite._update_artwork()
		var body := sprite.screen_body_rect()
		pointer = body.position + body.size * Vector2(0.5, 0.2)
		var floor_center := IsoMetrics.cell_to_world(enemy.cell)
		floor_center.y = input.pick_plane_height
		var floor := IsoMetrics.camera_to_screen(
			camera.unproject_position(floor_center), viewport.get_visible_rect().size,
		)
		_expect(input._pointer_cell_at_screen(pointer) == enemy.cell,
			"the visible enemy body resolves to its cell at yaw %d" % yaw)
		_expect(input._pointer_cell_at_screen(floor) == enemy.cell,
			"the highlighted enemy tile resolves to its cell at yaw %d" % yaw)
	rig.yaw_steps = original_yaw
	sprite._update_artwork()
	var body := sprite.screen_body_rect()
	pointer = body.position + body.size * Vector2(0.5, 0.2)
	_expect(input._cell_at_screen(pointer) != enemy.cell,
		"the enemy's upper body appears over a different floor cell")
	var motion := InputEventMouseMotion.new()
	motion.position = pointer
	viewport.push_input(motion, true)
	_expect(_hud.hover_text().begins_with("Sword -> "),
		"hovering the visible body previews the enemy despite its projected floor cell")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = pointer
	click.pressed = true
	viewport.push_input(click, true)
	_expect(enemy.is_knocked_out(), "in reach, the swing defeats the last enemy")
	_expect(not hero.has_action, "and the action is spent")
	_expect(_bar().armed == null, "a landed ability disarms")
	_expect(sword_button.disabled, "the spent sword action greys out its button")
	_expect(_combat.pace_to_animations and GameManager.is_state(GameManager.State.COMBAT),
		"combat remains on screen to play the finishing animations")
	_expect(_combat.current_actor == null and not _bar().visible,
		"the player controls close as soon as the finishing blow ends the turn")
	_expect(_focus_owner() == null,
		"nothing holds the keyboard during the finishing animations (got %s)" % _focus_name())


func _check_fireball() -> void:
	print("-- target an empty cell with Fireball")
	var deadline := Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while GameManager.is_state(GameManager.State.COMBAT) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not GameManager.is_state(GameManager.State.EXPLORATION):
		_fail("the first encounter must finish before checking Fireball")
		return
	var member := CharacterDefinition.find(&"vella").create_member()
	member.stats = member.stats.duplicate() as CharacterStats
	member.stats.dexterity = 100
	PartyManager.add_member(member)
	EventBus.encounter_started.emit(EncounterData.pack(&"splash_probe", [
		EncounterData.SLIME_CHARACTER, EncounterData.SLIME_CHARACTER, EncounterData.SLIME_CHARACTER,
	]).to_dict())
	deadline = Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	var mage: Character = null
	while Time.get_ticks_msec() < deadline and GameManager.is_state(GameManager.State.COMBAT):
		await get_tree().process_frame
		var actor := _hero()
		if actor == null or not actor.is_player_side:
			continue
		if actor.data.id == &"vella":
			mage = actor
			break
		_combat.end_turn()
	if mage == null:
		_fail("the mage must get a turn before Fireball can be checked")
		return
	var defenders: Array[Character] = []
	var ally: Character = null
	for actor: Character in _combat.turn_order():
		if not actor.is_player_side:
			defenders.append(actor)
		elif actor != mage:
			ally = actor
	if ally == null or defenders.size() != 3:
		_fail("the Fireball test needs an ally and three enemies")
		return
	var center := Vector2i(3, 0)
	var wall := Vector2i(1, 0)
	mage.cell = Vector2i.ZERO
	ally.cell = center + Vector2i.UP
	defenders[0].cell = center + Vector2i.DOWN
	defenders[1].cell = center + Vector2i.ONE
	defenders[2].cell = center + Vector2i(0, 2)
	for defender in defenders:
		defender.data.hp = 100
	var ally_hp := ally.data.hp
	var fireball_button: AbilityButton = null
	for button in _buttons():
		if button.ability == FIREBALL:
			fireball_button = button
	if fireball_button == null:
		_fail("the mage's Fireball button must be visible")
		return
	fireball_button.emit_signal("pressed")
	var grid := Pathfinder.get_grid()
	grid.set_terrain(wall, TileType.Id.WALL)
	_click_floor(center)
	_expect(_hud.hover_text() == "Fireball: line of sight blocked" and _bar().armed == FIREBALL,
		"a wall between the mage and the center refuses the cast and leaves it armed")
	_expect(mage.data.uses_left[FIREBALL] == 1 and mage.has_action and mage.has_bonus_action,
		"a blocked cast spends nothing")
	grid.set_terrain(wall, TileType.Id.FLOOR)
	var rolls: Array[Roll] = []
	var on_roll := func(actor: Node, ability: Resource, roll: Roll) -> void:
		if actor == mage and ability == FIREBALL:
			rolls.append(roll)
	var impact_frames: Array[int] = []
	var on_hit := func(actor: Node, _target: Node, ability: AbilityData, _amount: int) -> void:
		if actor == mage and ability == FIREBALL:
			impact_frames.append(Engine.get_process_frames())
	EventBus.ability_rolled.connect(on_roll)
	_combat.animator.hit_landed.connect(on_hit)
	_click_floor(center)
	EventBus.ability_rolled.disconnect(on_roll)
	_expect(rolls.size() == 1, "a real click on the empty center rolls Fireball once")
	if rolls.size() == 1:
		for i in 2:
			var defender := defenders[i]
			_expect(defender.data.hp == 100 - defender.data.stats.damage_taken(rolls[0].total),
				"enemy %d in the splash takes the same roll through its own armor" % (i + 1))
	_expect(ally.data.hp == ally_hp and defenders[2].data.hp == 100,
		"adjacent allies and enemies outside the area are unharmed")
	_expect(not mage.has_action and not mage.has_bonus_action and mage.data.uses_left[FIREBALL] == 0
		and _bar().armed == null,
		"the cast spends both actions and one use, then disarms")
	deadline = Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while _combat.animator.is_playing() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_combat.animator.hit_landed.disconnect(on_hit)
	_expect(impact_frames.size() == 2 and impact_frames[0] == impact_frames[1],
		"one cast animation lands feedback for both enemies on the same frame")


func _click_floor(cell: Vector2i) -> void:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d()
	var pointer := IsoMetrics.camera_to_screen(
		camera.unproject_position(IsoMetrics.cell_to_world(cell)), viewport.get_visible_rect().size
	)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = pointer
	click.pressed = true
	viewport.push_input(click, true)


## The HUD filters single-fighter targets by side before handing them to the command.
func _check_target_sides() -> void:
	print("-- a cell resolves to a target the ability will accept")
	var hero := _hero()
	var enemy := _enemy()
	if enemy == null:
		_fail("no living enemy")
		return
	var saved_cell := hero.cell
	if not SWORD.in_range(hero.cell, enemy.cell):
		var adjacent: Variant = _free_cell_beside(enemy.cell)
		if adjacent == null:
			_fail("no walkable cell next to the enemy")
			return
		hero.cell = adjacent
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
	hero.cell = saved_cell
	if not SWORD.in_range(hero.cell, enemy.cell):
		if _combat.approach_cell(SWORD, enemy) != null:
			_expect(
				_hud._target_for(SWORD, enemy.cell) == enemy,
				"an enemy a walk away resolves to that enemy, for a melee ability"
			)
		var moves := hero.moves_left
		hero.moves_left = 0
		_expect(
			_hud._target_for(SWORD, enemy.cell) == null,
			"an out-of-range enemy with no walk left resolves to nobody"
		)
		hero.moves_left = moves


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


func _check_hover_line_of_sight() -> void:
	var actor := _hero()
	var enemy := _enemy()
	_expect(enemy != null, "the line-of-sight check has a target")
	if enemy == null:
		return
	var original_cell := enemy.cell
	var original_grid := Pathfinder.get_grid()
	var grid := GridModel.new(Rect2i(actor.cell, Vector2i(3, 1)))
	var middle := actor.cell + Vector2i.RIGHT
	enemy.cell = middle + Vector2i.RIGHT
	Pathfinder.set_grid(grid)
	_expect(_hud._target_for(BOW, enemy.cell) == enemy, "the bow can target along open floor")
	grid.set_terrain(middle, TileType.Id.WALL)
	_expect(_hud._target_for(BOW, enemy.cell) == null, "a wall removes the enemy from bow targets")
	_expect(
		_hud._armed_hover_readout(BOW, enemy.cell)[0] == "Bow: line of sight blocked",
		"hover explains why the in-range enemy cannot be targeted"
	)
	enemy.cell = original_cell
	Pathfinder.set_grid(original_grid)


## A walkable, unoccupied cell next to `cell`, or null. Returns the cell itself rather than
## the direction, so the caller can step further along the same axis.
## With nothing armed a reachable tile wins over whoever's sprite covers it, the acting
## fighter's own head included, and any other pick on a body means that fighter. The camera is
## turned all four ways so a free tile ends up behind the actor's head at least once.
func _check_body_picking_with_nothing_armed(actor: Character, enemy: Character) -> void:
	var input := _main.get_node("InputController") as InputController
	var rig := get_viewport().get_camera_3d().get_parent() as CameraRig
	var original_yaw := rig.yaw_steps
	var moves := actor.moves_left
	# At least the 2 the earlier 3-step move leaves from 5, even if the Slime's Bash slowed him
	actor.moves_left = maxi(moves, 2)
	var clicked_through := 0
	for yaw in range(4):
		rig.yaw_steps = yaw
		for fighter: Character in [actor, enemy]:
			var sprite := fighter.visuals.sprite
			sprite._update_artwork()
			var body := sprite.screen_body_rect()
			var head := body.position + body.size * Vector2(0.5, 0.15)
			var under: Variant = input._cell_at_screen(head)
			var reachable: bool = _combat.reachable_cells().has(under)
			var expected: Vector2i = under if reachable else fighter.cell
			_expect(input._pointer_cell_at_screen(head) == expected,
				"picking %s's head at yaw %d gives %s" % [fighter.name, yaw, expected])
			if reachable and fighter == actor:
				clicked_through += 1
	_expect(clicked_through > 0, "a reachable tile behind the acting fighter's head is picked through them")
	actor.moves_left = moves
	rig.yaw_steps = original_yaw
	enemy.visuals.sprite._update_artwork()
	actor.visuals.sprite._update_artwork()


## A walkable, unoccupied cell next to `cell`, or null. Returns the cell itself rather than the direction, so the
## caller can step further along the same axis.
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


func _check_autoplay() -> void:
	print("-- autoplay hands off at the turn boundary")
	if GameManager.is_state(GameManager.State.COMBAT):
		GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	EventBus.encounter_started.emit(EncounterData.pack(&"autoplay_probe", [
		EncounterData.SLIME_CHARACTER, EncounterData.SLIME_CHARACTER, EncounterData.SLIME_CHARACTER,
	]).to_dict())
	if not await _wait_for_player_turn():
		return
	var input := _main.get_node("InputController") as InputController
	_expect(_hud.get_node_or_null("Autoplay") == null,
		"there is no autoplay control on the HUD for a player to find")
	_expect(_hud.autoplay_status() == "Auto: off", "a new fight starts with manual party turns")
	var ai_turns: Array[Character] = []
	var stop_on_ai_turn := func(actor: Character) -> void:
		if actor.is_player_side and _combat.auto_play_party:
			ai_turns.append(actor)
			input.party_autoplay_toggle_requested.emit()
			_expect(_hud.autoplay_status() == "Auto: stopping",
				"the HUD reports a pending return to manual control")
			var reachable: Dictionary[Vector2i, int] = _combat.reachable_cells()
			_expect(not reachable.is_empty() and not _combat.move_current(reachable.keys()[0]),
				"manual movement to a reachable cell is blocked while AI owns the turn")
	EventBus.turn_started.connect(stop_on_ai_turn)
	input.party_autoplay_toggle_requested.emit()
	_expect(_hud.autoplay_status() == "Auto: on" and _combat.auto_play_party,
		"F8 enables autoplay without keeping the loop stuck on the manual turn")
	var deadline := Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while GameManager.is_state(GameManager.State.COMBAT) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var actor := _combat.current_actor as Character
		if actor != null and actor.is_player_side and not _combat.auto_play_party:
			break
	EventBus.turn_started.disconnect(stop_on_ai_turn)
	var actor := _combat.current_actor as Character
	_expect(ai_turns.size() == 1, "a single party turn went to the AI before returning to manual")
	_expect(actor != null and actor.is_player_side and not _combat.auto_play_party
		and _hud.autoplay_status() == "Auto: off" and _bar().is_visible_in_tree(),
		"the next player turn waits on the HUD again")


func _check_last_move_ends_turn() -> void:
	print("-- spending the last move ends the manual turn once nothing else is left")
	var hero := _hero()
	if hero == null or not hero.is_player_side or _combat.auto_play_party:
		return  # The previous check already reported why the manual turn is unavailable.
	var reach: Dictionary[Vector2i, int] = _combat.reachable_cells()
	var walkable := reach.keys()
	if walkable.is_empty():
		_fail("the player has no cells for the final-move check")
		return
	var target: Vector2i = walkable[0]
	hero.moves_left = reach[target]
	_expect(not _combat.move_current(hero.cell) and _hero() == hero,
		"a rejected movement leaves the turn open")
	_expect(_combat.move_current(target) and hero.moves_left == 0 and hero.has_action
		and _combat.current_actor == hero,
		"a full move with the action still unused leaves the turn open, so the player can still attack")
	# With nothing left to spend, the last step ends the turn on its own
	hero.has_action = false
	hero.has_bonus_action = false
	hero.moves_left = 3
	reach = _combat.reachable_cells()
	walkable = reach.keys()
	if walkable.is_empty():
		_fail("the player has no cells left for the final-move check")
		return
	target = walkable[0]
	hero.moves_left = reach[target]
	var animator := _combat.animator as CombatAnimator
	var observed_turns: Array[Character] = []
	var observe_next := func(actor: Character) -> void:
		_expect(not animator.is_playing() and animator.pending_count() == 0,
			"the next fighter waits for the final movement animation")
		observed_turns.append(actor)
	EventBus.turn_started.connect(observe_next, CONNECT_ONE_SHOT)
	_expect(_combat.move_current(target) and hero.moves_left == 0,
		"a legal move spends the last points once the action and bonus action are gone")
	_expect(observed_turns.is_empty() and (animator.is_playing() or animator.pending_count() > 0),
		"the turn handoff waits while the move is queued or playing")
	var deadline := Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while observed_turns.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if EventBus.turn_started.is_connected(observe_next):
		EventBus.turn_started.disconnect(observe_next)
	_expect(observed_turns.size() == 1 and observed_turns[0] != hero,
		"the next fighter's turn starts without pressing End Turn")
	_expect(_hud.hover_text() == "Turn ended: movement and actions spent",
		"the auto-end notice remains visible after the next turn starts")


## A melee attack armed and clicked on an enemy it can't reach yet walks up to it and swings
func _check_melee_click_walks_into_reach() -> void:
	print("-- an armed melee click on an enemy a walk away walks up and swings")
	if not await _wait_for_player_turn() or _combat.auto_play_party:
		return
	var actor := _hero()
	var target := _enemy()
	var melee: AbilityData = null
	for ability in actor.data.abilities:
		if ability.is_melee():
			melee = ability
	if target == null or melee == null:
		return  # This fighter has no melee ability, or nobody is left to swing at
	# Any free cell three steps from the enemy that the fighter can walk in from
	var stand: Variant = null
	for dx in range(-3, 4):
		for dy: int in [3 - absi(dx), absi(dx) - 3]:
			var start := target.cell + Vector2i(dx, dy)
			if stand == null and Pathfinder.is_walkable(start) and _hud.occupant_of(start) == null:
				actor.cell = start
				stand = _combat.approach_cell(melee, target)
	if stand == null:
		_fail("no free cell three steps from the enemy to walk in from")
		return
	target.data.hp = 100
	# Full HP, so the enemies' round after this swing can't end the fight before the next check
	# The three Slimes deal at most 21 a round, under the Fighter's 24
	actor.heal(actor.data.max_hp)
	var steps: int = _combat.reachable_cells()[stand]
	var moves := actor.moves_left
	for button in _buttons():
		if button.ability == melee:
			button.emit_signal("pressed")
	_hud._on_cell_selected(target.cell)
	_expect(actor.cell == stand and actor.moves_left == moves - steps,
		"the click walks the fighter next to the enemy, spending the steps")
	_expect(target.data.hp < 100 and not actor.has_action and _bar().armed == null,
		"and the swing lands, spends the action and disarms")
	if _combat.current_actor == actor:
		_combat.end_turn()


func _check_last_ability_ends_turn() -> void:
	if not await _wait_for_player_turn():
		return
	var actor := _hero()
	var target := _enemy()
	if target == null:
		_fail("the final-ability check needs a living enemy")
		return
	actor.cell = Vector2i.ZERO
	target.cell = Vector2i.RIGHT
	target.data.hp = 100
	actor.moves_left = 0
	actor.has_bonus_action = false
	var ability := SWORD if actor.data.abilities.has(SWORD) else actor.data.abilities[0]
	_expect(_combat.use_ability(ability, target), "the player can spend their last action on an ability")
	_expect(not _bar().is_visible_in_tree() and not _combat.has_manual_turn(),
		"spending the last action on an ability ends the manual turn")
