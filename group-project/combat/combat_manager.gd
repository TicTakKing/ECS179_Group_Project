extends Node3D
## Runs battles via TurnQueue + CommandQueue. Actions come from AIPort (stub → real AI later).

const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const TurnQueueScript := preload("res://combat/turn_queue.gd")
const AIPortScript := preload("res://combat/ai_port.gd")
const TURN_DELAY_SEC := 0.2

var _party: Array[Character] = []
var _enemies: Array[Character] = []
var _queue = TurnQueueScript.new()
var _running: bool = false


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
	_queue.reset(_all_combatants())
	_running = true
	var is_boss := bool(encounter_data.get("is_boss", false))
	print(
		"[Combat] start | party=%d enemies=%d boss=%s"
		% [_party.size(), _enemies.size(), is_boss]
	)

	while _running:
		if _living_count(_enemies) == 0:
			_finish(true, is_boss)
			return
		if _living_count(_party) == 0 or PartyManager.is_party_wiped():
			_finish(false, is_boss)
			return

		var actor: Character = _queue.next_actor()
		if actor == null:
			_finish(false, is_boss)
			return

		actor.tick_status_effects()
		_take_turn(actor)
		await get_tree().create_timer(TURN_DELAY_SEC).timeout



func _on_state_changed(new_state: int) -> void:
	if new_state != GameManager.State.COMBAT and _running:
		_running = false
		_clear_fighters()


func _take_turn(actor: Character) -> void:
	var foes: Array[Character] = _enemies if actor.is_player_side else _party
	var allies: Array[Character] = _party if actor.is_player_side else _enemies
	var commands
	if actor.is_player_side:
		# Until combat UI exists, auto-act like a simple ally AI.
		commands = AIPortScript.build_player_auto_turn(actor, foes)
	else:
		commands = AIPortScript.build_turn(actor, allies, foes)
	commands.execute_all()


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
	var specs: Array = encounter_data.get(
		"enemies",
		[{"id": &"slime_1", "name": "Slime", "max_hp": 12, "speed": 8}]
	)
	var col := 0
	for spec in specs:
		var data := PartyMemberData.new(
			spec.get("id", &"enemy"),
			spec.get("name", "Enemy"),
			int(spec.get("max_hp", 10)),
			int(spec.get("speed", 8)),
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
