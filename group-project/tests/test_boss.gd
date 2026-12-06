extends SceneTree
## Headless checks for an enemy calling adds partway through a fight (#56), exits with 1 when any check fails
## Run from the repo root: godot --headless --path group-project --script res://tests/test_boss.gd

const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const TurnQueueScript := preload("res://combat/turn_queue.gd")
const FIGHTER := preload("res://entities/stats/fighter.tres")
## Frames to wait on a fight before calling it stuck, about twenty seconds at 60 fps
const MAX_FRAMES := 1200

var _failures := 0
var _main: Node
var _combat: Node
var _bus: Node
var _game: Node


func _initialize() -> void:
	_test_queue_slots_by_initiative()
	_test_boss_encounter_brings_adds()
	_main = load("res://common/scenes/main.tscn").instantiate()
	root.add_child(_main)
	await process_frame
	_bus = root.get_node("EventBus")
	_game = root.get_node("GameManager")
	_combat = _main.get_node("Combat")
	# Both sides through the AI, handed back the way F4 does, whatever the shipped scenes set
	var hud := _main.get_node_or_null(^"UI/CombatHud")
	if hud != null:
		hud.drive_player_turns = false
	_combat.auto_play_party = true
	await _test_adds_join_once_under_threshold()
	await _test_knocked_out_caller_brings_none()
	print("Boss tests: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	quit(1 if _failures > 0 else 0)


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


func _test_boss_encounter_brings_adds() -> void:
	var boss: Dictionary = EncounterData.boss_stub().enemies[0]
	_check(boss.get("adds_at") == 0.5 and boss.get("adds", []).size() == 2, "the boss fight brings two adds at half HP")


## Starts a fight against one enemy that calls two slimes at half HP, and runs on_first_turn as the first turn starts
func _fight(on_first_turn: Callable) -> Array:
	var encounter := {"enemies": [{
		"id": &"caller",
		"character": EncounterData.BOSS_CHARACTER,
		"adds_at": 0.5,
		"adds": [
			{"id": &"add_1", "character": EncounterData.SLIME_CHARACTER},
			{"id": &"add_2", "character": EncounterData.SLIME_CHARACTER},
		],
	}]}
	var joined := []
	var on_joined := func(fighters: Array) -> void: joined.append(fighters)
	_bus.fighters_joined.connect(on_joined)
	var first_turn := func(_actor: Node) -> void: on_first_turn.call()
	_bus.turn_started.connect(first_turn, CONNECT_ONE_SHOT)
	_bus.encounter_started.emit(encounter)
	return [joined, on_joined]


func _test_adds_join_once_under_threshold() -> void:
	var fight := _fight(func() -> void: _combat._enemies[0].data.hp = 25)
	var joined: Array = fight[0]
	for _frame in MAX_FRAMES:
		if not joined.is_empty():
			break
		await process_frame
	_check(joined.size() == 1 and joined[0].size() == 2, "both adds join once the caller is under half HP")
	if joined.is_empty():
		_end_fight(fight)
		return
	var caller: Character = _combat._enemies[0]
	var adds: Array = joined[0]
	_check(_combat._enemies.size() == 3, "the adds fight on the enemy side")
	var cells := {}
	for fighter: Character in _combat._party + _combat._enemies:
		cells[fighter.cell] = true
	_check(cells.size() == _combat._party.size() + _combat._enemies.size(), "adds never land on another fighter's cell")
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
		await process_frame
	_bus.turn_started.disconnect(count_turn)
	_check(joined.size() == 1, "adds come only once")
	_end_fight(fight)


func _test_knocked_out_caller_brings_none() -> void:
	await process_frame
	var ended := []
	var on_ended := func(won: bool) -> void: ended.append(won)
	_bus.combat_ended.connect(on_ended)
	var fight := _fight(func() -> void: _combat._enemies[0].apply_damage(999))
	for _frame in MAX_FRAMES:
		if not ended.is_empty():
			break
		await process_frame
	_bus.combat_ended.disconnect(on_ended)
	_check(ended == [true] and fight[0].is_empty(), "a caller knocked out from full brings no adds and the fight is won")
	_end_fight(fight)


## Stops the fight if it's still on and heals the party, so the next fight starts from the same place
func _end_fight(fight: Array) -> void:
	_bus.fighters_joined.disconnect(fight[1])
	if _game.current_state == _game.State.COMBAT:
		_game.change_state(_game.State.EXPLORATION)
	root.get_node("PartyManager").heal_party_after_combat()
