extends RefCounted
## Boss fight checks (#56), loaded by test_boss.gd once the project autoloads are in the tree

const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const TurnQueueScript := preload("res://combat/turn_queue.gd")
const FIGHTER := preload("res://entities/stats/fighter.tres")
const MEND := preload("res://combat/abilities/mend.tres")
## Frames to wait on a fight before calling it stuck, about twenty seconds at 60 fps
const MAX_FRAMES := 1200

var _tree: SceneTree
var _failures := 0
var _main: Node
var _combat: Node
var _bus: Node
var _game: Node
var _party: Node


func run(tree: SceneTree) -> int:
	_tree = tree
	var scene := load("res://common/scenes/main.tscn") as PackedScene
	if scene == null or not scene.can_instantiate():
		push_error("Boss tests require a loadable main scene")
		return 1
	_main = scene.instantiate()
	if _main == null:
		push_error("Boss tests could not instantiate the main scene")
		return 1
	_bus = _tree.root.get_node_or_null("EventBus")
	_game = _tree.root.get_node_or_null("GameManager")
	_party = _tree.root.get_node_or_null("PartyManager")
	_combat = _main.get_node_or_null("Combat")
	if (_bus == null or not _bus.has_signal("encounter_started")
			or _game == null or not _game.has_method("start_boss_encounter")
			or _party == null or not _party.has_method("reset")
			or _combat == null or not _combat.has_method("start_battle")
			or not _main.has_method("_on_encounter_started")):
		push_error("Boss tests require a working Main, Combat, EventBus, GameManager, and PartyManager")
		_main.free()
		return 1
	_test_queue_slots_by_initiative()
	_test_take_form_keeps_share()
	_test_boss_encounter_config()
	_tree.root.add_child(_main)
	await _tree.process_frame
	_game.change_state(_game.State.EXPLORATION)
	# Run both sides through the AI regardless of the shipped scene settings.
	var hud := _main.get_node_or_null(^"UI/CombatHud")
	if hud != null:
		hud.drive_player_turns = false
	_combat.auto_play_party = true
	# Only outcomes are checked here, so fights resolve without waiting on animations
	_combat.pace_to_animations = false
	await _test_adds_join_once_under_threshold()
	await _test_knocked_out_caller_brings_none()
	await _test_join_clears_blocked_and_emits()
	_test_turn_bar_takes_joiners_in_order()
	await _test_forms_follow_the_thresholds()
	await _test_unrecruited_join_the_boss()
	await _test_turns_wait_for_their_animations()
	_party.reset()
	print("Boss tests: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	return 1 if _failures > 0 else 0


func _check(passed: bool, label: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + label)


func _fighter(initiative: int) -> Character:
	var actor := CHARACTER_SCENE.instantiate() as Character
	actor.setup(PartyMemberData.new(&"test", "Test", FIGHTER))
	actor.initiative = initiative
	return actor


func _test_queue_slots_by_initiative() -> void:
	var first := _fighter(15)
	var second := _fighter(10)
	var third := _fighter(5)
	var queue = TurnQueueScript.new([first, second, third] as Array[Character])
	queue.next_actor()
	var late := _fighter(12)
	_check(queue.add(late) == 1, "an add slots in by initiative")
	_check(queue.next_actor() == late and queue.next_actor() == second,
			"an add slotted after the fighter who just acted gets its turn this round")
	var early := _fighter(20)
	queue.add(early)
	_check(queue.next_actor() == third and queue.next_actor() == early,
			"an add slotted ahead of the next fighter up waits for the next round")
	var tied := _fighter(10)
	_check(queue.add(tied) == 4, "an add goes behind a fighter it ties with")
	for actor in [first, second, third, late, early, tied]:
		actor.free()

	# Both fighters have acted, so the round is over but the next one hasn't been picked yet
	var lead := _fighter(15)
	var last := _fighter(10)
	var round_end = TurnQueueScript.new([lead, last] as Array[Character])
	round_end.next_actor()
	round_end.next_actor()
	var straggler := _fighter(5)
	round_end.add(straggler)
	_check(round_end.next_actor() == straggler and round_end.next_actor() == lead,
			"an add slotted behind the round's last fighter still acts this round")
	for actor in [lead, last, straggler]:
		actor.free()


func _test_take_form_keeps_share() -> void:
	var boss := PartyMemberData.new(&"boss", "Boss", EncounterData.BOSS)
	boss.hp = 30
	boss.take_form(EncounterData.BOSS_ARCHER)
	_check(boss.stats == EncounterData.BOSS_ARCHER and boss.hp == 25, "half of 60 HP is half of the archer form's 50, got %d" % boss.hp)
	boss.hp = 1
	boss.take_form(EncounterData.BOSS_MAGE)
	_check(boss.hp == 1, "a form change never knocks out a standing fighter, got %d" % boss.hp)
	boss.hp = 31
	boss.take_form(EncounterData.BOSS_HEALER)
	_check(boss.hp == 36, "31 of 46 is 35.04 of the healer form's 52, rounded up to 36, got %d" % boss.hp)
	_check(boss.abilities.has(MEND) and boss.uses_left.get(MEND) == 3, "a form brings its own limited abilities, fully stocked")


func _test_boss_encounter_config() -> void:
	var boss: Dictionary = EncounterData.boss_stub().enemies[0]
	var forms: Array = boss.get("phases", []).map(func(phase: Dictionary) -> Array: return [phase["below"], phase["stats"]])
	_check(forms == [[0.75, EncounterData.BOSS_ARCHER], [0.5, EncounterData.BOSS_MAGE], [0.25, EncounterData.BOSS_HEALER]],
			"the boss turns archer at 75%, mage at 50% and healer at 25%")
	var adds: Array = boss.get("adds", []).map(func(add: Dictionary) -> Array: return [add["id"], add.get("unless_recruited")])
	_check(boss.get("adds_at") == 0.5 and adds == [[&"rook", true], [&"mira", true], [&"vella", true]],
			"Rook, Mira and Vella join the boss at half HP unless the party recruited them")
	var backup: Array = boss.get("backup", []).map(func(add: Dictionary) -> String: return add["character"].display_name)
	_check(backup == ["Spitter", "Shaman", "Enemy", "Spitter", "Enemy"], "five generic enemies back the boss up")


## Starts a fight on a decoy and a caller with two slimes at half HP, running on_first_turn as the first turn starts
## The decoy spawns on the first cell an add would take, so knocking it out shows whether adds avoid downed bodies
func _fight(on_first_turn: Callable) -> Array:
	var encounter := {"enemies": [
		{"id": &"decoy", "character": EncounterData.SLIME_CHARACTER},
		{
			"id": &"caller",
			"character": EncounterData.BOSS_CHARACTER,
			"adds_at": 0.5,
			"adds": [
				{"id": &"add_1", "character": EncounterData.SLIME_CHARACTER},
				{"id": &"add_2", "character": EncounterData.SLIME_CHARACTER},
			],
		},
	]}
	var joined := []
	var on_joined := func(fighters: Array) -> void: joined.append(fighters)
	_bus.fighters_joined.connect(on_joined)
	var first_turn := func(_actor: Node) -> void: on_first_turn.call()
	_bus.turn_started.connect(first_turn, CONNECT_ONE_SHOT)
	_bus.encounter_started.emit(encounter)
	return [joined, on_joined]


func _test_adds_join_once_under_threshold() -> void:
	var fight := _fight(func() -> void:
		_caller().data.hp = 25
		_decoy().apply_damage(999)
	)
	var joined: Array = fight[0]
	for _frame in MAX_FRAMES:
		if not joined.is_empty():
			break
		await _tree.process_frame
	_check(joined.size() == 1 and joined[0].size() == 2, "both adds join once the caller is under half HP")
	if joined.is_empty():
		_end_fight(fight)
		return
	var caller := _caller()
	var adds: Array = joined[0]
	_check(_combat._enemies.size() == 4, "the adds fight on the enemy side")
	# Only the adds' cells, since a living fighter may already have walked onto the downed decoy
	var shared := false
	for add: Character in adds:
		for fighter: Character in _combat._party + _combat._enemies:
			shared = shared or (fighter != add and fighter.cell == add.cell)
	_check(not shared, "adds never land on another fighter's cell, the downed decoy's included")
	# Straight at the search too, centred beside the downed decoy so the decoy's own cell is the first one it tries
	_check(_combat._free_cell_near(_decoy().cell + Vector2i(1, 0)) != _decoy().cell,
			"a free cell is never one a downed fighter lies on")
	var hud := _main.get_node_or_null(^"UI/CombatHud")
	if hud != null:
		_check(hud._turn_order._actors == _combat._queue._order, "the turn bar shows the adds in their turn order places")
	for add: Character in adds:
		_check(_combat.turn_order().has(add), "an add takes a place in the turn order")
		_check(PathGrid.distance(add.cell, caller.cell) <= _combat.ADD_REACH, "an add lands beside its caller")
	# A few more turns go by with the caller still under the threshold, and nobody else arrives
	var turns := [0]
	var count_turn := func(_actor: Node) -> void: turns[0] += 1
	_bus.turn_started.connect(count_turn)
	for _frame in MAX_FRAMES:
		if turns[0] >= 4 or _game.current_state != _game.State.COMBAT:
			break
		await _tree.process_frame
	_bus.turn_started.disconnect(count_turn)
	_check(joined.size() == 1, "adds come only once")
	_end_fight(fight)


func _test_knocked_out_caller_brings_none() -> void:
	await _tree.process_frame
	var ended := []
	var on_ended := func(won: bool) -> void: ended.append(won)
	_bus.combat_ended.connect(on_ended)
	var fight := _fight(func() -> void:
		_caller().apply_damage(999)
		_decoy().apply_damage(999)
	)
	for _frame in MAX_FRAMES:
		if not ended.is_empty():
			break
		await _tree.process_frame
	_bus.combat_ended.disconnect(on_ended)
	_check(ended == [true] and fight[0].is_empty(), "a caller knocked out from full brings no adds and the fight is won")
	_end_fight(fight)


func _test_join_clears_blocked_and_emits() -> void:
	await _tree.process_frame
	_recruit([])
	var joined_events := []
	var on_joined := func(fighters: Array) -> void: joined_events.append(fighters)
	_bus.fighters_joined.connect(on_joined)

	var rounds: Array[int] = []
	var last_pos_synced := [false]
	var fast_stats := CharacterStats.new()
	fast_stats.display_name = "FastJoiner"
	fast_stats.base_hp = 10
	fast_stats.dexterity = 50
	var fast_joiner: Array = []

	var on_round := func(round_num: int) -> void:
		rounds.append(round_num)
		if round_num == 2 and fast_joiner.is_empty():
			_combat.blocked_cells[Vector2i(6, 6)] = true
			fast_joiner.append_array(_combat.join([{
				"spec": {
					"id": &"round2_joiner",
					"name": "FastJoiner",
					"stats": fast_stats,
					"phases": [{"below": 0.5, "stats": EncounterData.BOSS_ARCHER}],
				},
				"cell": Vector2i(6, 6),
			}]))
			var actor: Character = _combat._queue._order[_combat._last_position]
			last_pos_synced[0] = actor != null and _combat._queue.position_of(actor) == _combat._last_position
	_combat.round_started.connect(on_round)

	var direct_joined: Array[Character] = []
	_bus.turn_started.connect(func(_actor: Node) -> void:
		_combat.blocked_cells[Vector2i(5, 5)] = true
		direct_joined.append_array(_combat.join([{
			"spec": {"id": &"direct_joiner", "character": EncounterData.SLIME_CHARACTER},
			"cell": Vector2i(5, 5),
		}]))
	, CONNECT_ONE_SHOT)

	var encounter := {
		"id": &"join_check",
		"is_boss": false,
		"enemies": [{"id": &"boss", "character": EncounterData.BOSS_CHARACTER}],
	}
	_bus.encounter_started.emit(encounter)
	for _frame in MAX_FRAMES:
		if not rounds.is_empty() or _game.current_state != _game.State.COMBAT:
			break
		await _tree.process_frame
	var round_on_entry: int = _combat.round_number
	await _turns(1)
	_bus.fighters_joined.disconnect(on_joined)
	_combat.round_started.disconnect(on_round)

	_check(direct_joined.size() == 1, "join() spawns and returns each joined enemy")
	_check(not _combat.blocked_cells.has(Vector2i(5, 5)), "join() clears the joined cell from blocked_cells")
	_check(joined_events.size() >= 1 and joined_events[0] == direct_joined, "join() emits EventBus.fighters_joined")
	_check(rounds == [2], "round_started fires at round 2 and never on round 1, got %s" % [rounds])
	_check(fast_joiner.size() == 1 and not _combat.blocked_cells.has(Vector2i(6, 6)),
			"join() inside round_started spawns the joiner and clears its blocked cell")
	_check(not fast_joiner.is_empty() and _combat._pending_forms.has(fast_joiner[0]),
			"join() registers phase hooks for mid-fight joiners")
	_check(last_pos_synced[0], "join() inside round_started keeps _last_position aligned with the wrapping actor")
	_check(round_on_entry == 2 and _combat.round_number == 2,
			"wrapping actor stays on round 2 after a high-initiative joiner slots ahead of it")
	_stop_fight()


## Two fighters joining together, the second slotting in ahead of the first, which a bar inserting as listed gets wrong
## Runs between fights, on a queue and a bar of its own
func _test_turn_bar_takes_joiners_in_order() -> void:
	var hud := _main.get_node_or_null(^"UI/CombatHud")
	if hud == null:
		return
	var first := _fighter(15)
	var second := _fighter(10)
	var third := _fighter(5)
	var standing: Array[Character] = [first, second, third]
	var queue = TurnQueueScript.new(standing)
	var fight_queue = _combat._queue
	_combat._queue = queue
	hud._turn_order.set_combatants(standing)
	var middle := _fighter(12)
	var ahead := _fighter(20)
	queue.add(middle)
	queue.add(ahead)
	hud._on_fighters_joined([middle, ahead])
	_check(hud._turn_order._actors == queue._order, "fighters joining together each take their own place on the turn bar")
	hud._turn_order.set_combatants([] as Array[Character])
	_combat._queue = fight_queue
	for actor in [first, second, third, middle, ahead]:
		actor.free()


func _test_forms_follow_the_thresholds() -> void:
	await _tree.process_frame
	_recruit([&"rook", &"mira", &"vella"])
	var changes := []
	var on_form := func(_actor: Node, form: Resource) -> void: changes.append(form)
	_bus.form_changed.connect(on_form)
	var seen := []
	# Driven straight at the check, inside the first turn, so the AI's own blows can't land between the two drops
	_bus.turn_started.connect(func(_actor: Node) -> void:
		var boss: Character = _combat._enemies[0]
		boss.data.hp = 42
		_combat._take_forms()
		seen.append([boss.data.stats, boss.data.hp])
		boss.data.hp = 10
		_combat._take_forms()
		seen.append([boss.data.stats, boss.data.hp])
	, CONNECT_ONE_SHOT)
	_bus.encounter_started.emit(_boss_fight())
	await _turns(4)
	_bus.form_changed.disconnect(on_form)
	_check(seen.size() == 2 and seen[0] == [EncounterData.BOSS_ARCHER, 35], "at 70% the boss takes its archer form, 42 of 60 HP landing on 35 of 50")
	_check(seen.size() == 2 and seen[1] == [EncounterData.BOSS_HEALER, 11],
			"a blow from 70% to 20% goes straight to the healer form, 10 of 50 HP landing on 11 of 52")
	_check(changes == [EncounterData.BOSS_ARCHER, EncounterData.BOSS_HEALER], "each form comes once, the mage form skipped")
	_stop_fight()


func _test_unrecruited_join_the_boss() -> void:
	for case in [
		[[], ["Rook", "Mira", "Vella"]],
		[[&"rook"], ["Mira", "Vella"]],
		[[&"rook", &"mira"], ["Vella"]],
		[[&"rook", &"mira", &"vella"], ["Spitter", "Shaman", "Enemy", "Spitter", "Enemy"]],
	]:
		await _tree.process_frame
		_recruit(case[0])
		var names := []
		var on_joined := func(fighters: Array) -> void:
			# Display names, since two of one kind can't share a node name
			for fighter: Character in fighters:
				names.append(fighter.data.display_name)
		_bus.fighters_joined.connect(on_joined)
		var forms := []
		var on_form := func(_actor: Node, form: Resource) -> void: forms.append(form)
		_bus.form_changed.connect(on_form)
		# The call made here, before any blow lands, since a big first hit could otherwise knock the boss
		# out from half HP and a knocked-out boss calls nobody
		_bus.turn_started.connect(func(_actor: Node) -> void:
			_combat._enemies[0].data.hp = 30
			_combat._call_adds()
		, CONNECT_ONE_SHOT)
		_bus.encounter_started.emit(_boss_fight())
		await _turns(3)
		_bus.fighters_joined.disconnect(on_joined)
		_bus.form_changed.disconnect(on_form)
		_check(names == case[1], "with %s recruited, %s join the boss, got %s" % [case[0], case[1], names])
		# The Hero alone hits for at most 12 through the boss's armor, so 30 of 60 can't fall past 25% this turn
		if case[0].is_empty():
			_check(not forms.is_empty() and forms[0] == EncounterData.BOSS_MAGE,
					"the fight itself moves the boss on between turns, from half HP straight to its mage form")
		_stop_fight()


## With pacing on, as the game ships, no turn starts while the animator is still showing the turns before it (#111)
func _test_turns_wait_for_their_animations() -> void:
	await _tree.process_frame
	_recruit([&"rook", &"mira", &"vella"])
	_combat.pace_to_animations = true
	var animator: CombatAnimator = _combat.animator
	var turns := [0]
	var early := [0]
	var count_turn := func(_actor: Node) -> void:
		turns[0] += 1
		if animator.is_playing() or animator.pending_count() > 0:
			early[0] += 1
	var ended := []
	var on_ended := func(won: bool) -> void: ended.append(won)
	_bus.turn_started.connect(count_turn)
	_bus.combat_ended.connect(on_ended)
	_bus.encounter_started.emit(_boss_fight())
	# Real seconds rather than frames, since a paced fight runs at the animations' speed
	var start := Time.get_ticks_msec()
	while ended.is_empty() and Time.get_ticks_msec() - start < 90000:
		await _tree.process_frame
	_bus.turn_started.disconnect(count_turn)
	_bus.combat_ended.disconnect(on_ended)
	_combat.pace_to_animations = false
	_check(animator != null, "combat.tscn hands the manager its animator")
	_check(not ended.is_empty() and turns[0] > 1, "a paced fight still plays through to the end")
	_check(early[0] == 0, "no turn starts while earlier turns are still playing, %d of %d did" % [early[0], turns[0]])
	_stop_fight()


## The real boss encounter, won as an ordinary fight so the run doesn't stop on the victory screen
func _boss_fight() -> Dictionary:
	var boss := EncounterData.boss_stub().to_dict()
	boss["is_boss"] = false
	return boss


## The Hero, plus the NPCs with these ids
func _recruit(ids: Array) -> void:
	_party.reset()
	for id: StringName in ids:
		_party.add_member(CharacterDefinition.find(id).create_member())


## Waits for count more turns to start, or for the fight to end
func _turns(count: int) -> void:
	var started := [0]
	var count_turn := func(_actor: Node) -> void: started[0] += 1
	_bus.turn_started.connect(count_turn)
	for _frame in MAX_FRAMES:
		if started[0] >= count or _game.current_state != _game.State.COMBAT:
			break
		await _tree.process_frame
	_bus.turn_started.disconnect(count_turn)


func _stop_fight() -> void:
	if _game.current_state == _game.State.COMBAT:
		_game.change_state(_game.State.EXPLORATION)
	_party.heal_party_after_combat()


func _decoy() -> Character:
	return _combat._enemies[0]


func _caller() -> Character:
	return _combat._enemies[1]


## Stops the fight if it's still on and heals the party, so the next fight starts from the same place
func _end_fight(fight: Array) -> void:
	_bus.fighters_joined.disconnect(fight[1])
	if _game.current_state == _game.State.COMBAT:
		_game.change_state(_game.State.EXPLORATION)
	_tree.root.get_node("PartyManager").heal_party_after_combat()
