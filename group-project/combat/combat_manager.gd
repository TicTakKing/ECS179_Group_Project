extends Node3D
## Runs battles via TurnQueue + CommandQueue (Combat Rules 11/10: initiative, action / bonus / move).
## Enemy turns come from AIPort. Player turns: combat UI calls move_current / use_ability / end_turn.

const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const TurnQueueScript := preload("res://combat/turn_queue.gd")
const AIPortScript := preload("res://combat/ai_port.gd")
const MoveCommandScript := preload("res://combat/commands/move_command.gd")
const AbilityCommandScript := preload("res://combat/commands/ability_command.gd")
const TURN_DELAY_SEC := 0.2

signal _player_turn_ended

## Until combat UI exists, party members auto-act like enemies. Combat UI sets this false.
@export var auto_play_party: bool = true

## Whose turn it is (null between turns). UI reads this.
var current_actor: Character
var _party: Array[Character] = []
var _enemies: Array[Character] = []
var _queue = TurnQueueScript.new()
var _running: bool = false
## Bumped per battle so a stale loop from an aborted battle can't keep running.
var _battle_id: int = 0


func _ready() -> void:
	EventBus.state_changed.connect(_on_state_changed)


func start_battle(encounter_data: Dictionary = {}) -> void:
	if _running:
		push_warning("CombatManager: battle already running")
		return

	PartyManager.take_snapshot()
	_clear_fighters()
	_spawn_party()
	_spawn_enemies(encounter_data)
	for actor in _all_combatants():
		actor.initiative = randi_range(1, 20) + actor.data.stats.dexterity
	_queue.reset(_all_combatants())
	_running = true
	_battle_id += 1
	var battle := _battle_id
	var is_boss := bool(encounter_data.get("is_boss", false))
	print(
		"[Combat] start | party=%d enemies=%d boss=%s"
		% [_party.size(), _enemies.size(), is_boss]
	)

	while _running and battle == _battle_id:
		if _living_count(_enemies) == 0:
			_finish(true, is_boss)
			return
		if _living_count(_party) == 0:
			_finish(false, is_boss)
			return

		var actor: Character = _queue.next_actor()
		if actor == null:
			_finish(false, is_boss)
			return

		current_actor = actor
		actor.start_turn()
		actor.tick_status_effects()
		if not actor.is_knocked_out():
			EventBus.turn_started.emit(actor)
			if actor.is_player_side and not auto_play_party:
				await _player_turn_ended
			else:
				_take_turn(actor)
		current_actor = null
		# process_always=false: the timer freezes while the game is paused.
		await get_tree().create_timer(TURN_DELAY_SEC, false).timeout


## Player turn API (combat UI). Each returns false and spends nothing if the move/ability isn't allowed.
## Other living fighters block the route and the destination, the same rule AIPort uses.
func move_current(cell: Vector2i) -> bool:
	return _run_player_command(MoveCommandScript.new(current_actor, cell, _cells_of_others(current_actor)))


func use_ability(ability: AbilityData, target: Character) -> bool:
	return _run_player_command(AbilityCommandScript.new(current_actor, target, ability))


func end_turn() -> void:
	if _is_player_turn():
		_player_turn_ended.emit()


func _is_player_turn() -> bool:
	return _running and current_actor != null and current_actor.is_player_side and not auto_play_party


func _run_player_command(command) -> bool:
	if not _is_player_turn() or not command.can_execute():
		return false
	command.execute()
	if _living_count(_enemies) == 0:
		end_turn()
	return true


func _cells_of_others(actor: Character) -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for fighter in _all_combatants():
		if fighter != actor and is_instance_valid(fighter) and not fighter.is_knocked_out():
			cells[fighter.cell] = true
	return cells


func _on_state_changed(new_state: int) -> void:
	# PAUSE keeps the fight alive; it resumes on unpause.
	if new_state not in [GameManager.State.COMBAT, GameManager.State.PAUSE] and _running:
		_running = false
		_player_turn_ended.emit()  # release a loop waiting on the player
		_clear_fighters()


func _take_turn(actor: Character) -> void:
	var foes: Array[Character] = _enemies if actor.is_player_side else _party
	var allies: Array[Character] = _party if actor.is_player_side else _enemies
	AIPortScript.build_turn(actor, foes, allies).execute_all()


func _finish(won: bool, was_boss: bool = false) -> void:
	_running = false
	print("[Combat] end | won=%s boss=%s" % [won, was_boss])
	EventBus.combat_ended.emit(won)
	_clear_fighters()
	if won:
		PartyManager.heal_party_after_combat()
		if was_boss:
			GameManager.declare_victory()
		else:
			GameManager.change_state(GameManager.State.EXPLORATION)
	else:
		GameManager.declare_game_over()



func _spawn_party() -> void:
	var col := 0
	for member in PartyManager.members:
		var actor := CHARACTER_SCENE.instantiate() as Character
		add_child(actor)
		actor.setup(member, Vector2i(col, 0), true)
		_party.append(actor)
		col += 1


func _spawn_enemies(encounter_data: Dictionary) -> void:
	var specs: Array = encounter_data.get("enemies", EncounterData.slime_default().enemies)
	var col := 0
	for spec in specs:
		var data := PartyMemberData.new(
			spec.get("id", &"enemy"),
			spec.get("name", "Enemy"),
			spec.get("stats", EncounterData.SLIME),
		)
		var actor := CHARACTER_SCENE.instantiate() as Character
		add_child(actor)
		actor.setup(data, Vector2i(col, 3), false)
		_enemies.append(actor)
		col += 1


func _all_combatants() -> Array[Character]:
	var all: Array[Character] = []
	all.append_array(_party)
	all.append_array(_enemies)
	return all


func _living_count(side: Array[Character]) -> int:
	var n := 0
	for actor in side:
		if actor != null and is_instance_valid(actor) and not actor.is_knocked_out():
			n += 1
	return n


func _clear_fighters() -> void:
	for actor in _all_combatants():
		if is_instance_valid(actor):
			actor.queue_free()
	_party.clear()
	_enemies.clear()
