extends Node
## Singleton state machine. Allowed edges live in one table — no ad-hoc transitions.

const DungeonDataScript := preload("res://common/scripts/dungeon_data.gd")
const EncounterDataScript := preload("res://common/scripts/encounter_data.gd")

enum State {
	MAIN_MENU,
	EXPLORATION,
	DIALOGUE,
	COMBAT,
	PAUSE,
	GAME_OVER,
	VICTORY,
	## Last, since scenes store states as numbers (combat.tscn has active_state = 3)
	LEVEL_UP,
}

## Single source of truth: from_state -> allowed next states.
const TRANSITIONS: Dictionary = {
	State.MAIN_MENU: [State.EXPLORATION],
	State.EXPLORATION: [
		State.DIALOGUE,
		State.COMBAT,
		State.PAUSE,
		State.VICTORY,
		State.MAIN_MENU,
		State.LEVEL_UP,
	],
	State.DIALOGUE: [State.EXPLORATION, State.COMBAT, State.PAUSE],
	State.COMBAT: [
		State.EXPLORATION,
		State.GAME_OVER,
		State.VICTORY,
		State.PAUSE,
	],
	State.PAUSE: [
		State.EXPLORATION,
		State.DIALOGUE,
		State.COMBAT,
		State.MAIN_MENU,
	],
	State.GAME_OVER: [State.COMBAT, State.MAIN_MENU],
	State.VICTORY: [State.MAIN_MENU],
	State.LEVEL_UP: [State.EXPLORATION],
}

var current_state: State = State.MAIN_MENU
var previous_state: State = State.MAIN_MENU
var current_dungeon = null
var next_dungeon_seed: int = 0
## What an endless run remembers, or null in story mode
var endless: EndlessRun = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func can_change_to(new_state: State) -> bool:
	if new_state == current_state:
		return false
	var allowed: Array = TRANSITIONS.get(current_state, [])
	return new_state in allowed


func change_state(new_state: State) -> bool:
	if new_state == current_state:
		return false
	if not can_change_to(new_state):
		push_error(
			"Invalid state change: %s -> %s"
			% [_state_name(current_state), _state_name(new_state)]
		)
		return false
	previous_state = current_state
	current_state = new_state
	_sync_tree_pause()
	EventBus.state_changed.emit(current_state)
	match current_state:
		State.VICTORY:
			EventBus.victory_reached.emit()
		State.GAME_OVER:
			EventBus.game_over_reached.emit()
		_:
			pass
	return true


func request_pause() -> bool:
	return change_state(State.PAUSE)


func resume_from_pause() -> bool:
	if current_state != State.PAUSE:
		push_error("resume_from_pause called while in %s" % _state_name(current_state))
		return false
	return change_state(previous_state)


func declare_victory() -> bool:
	return change_state(State.VICTORY)


func declare_game_over() -> bool:
	return change_state(State.GAME_OVER)


## Reset the party and reload the scene at the title screen.
func restart_game() -> void:
	var old_seed: int = current_dungeon.seed_value if current_dungeon != null else 1
	next_dungeon_seed = randi_range(1, 2147483647)
	if next_dungeon_seed == old_seed:
		next_dungeon_seed = (next_dungeon_seed % 2147483647) + 1
	current_dungeon = null
	# The title screen picks the mode again, so a run of either kind starts over as story
	endless = null
	PartyManager.reset()
	change_state(State.MAIN_MENU)
	get_tree().reload_current_scene()


func is_endless() -> bool:
	return endless != null


## 0 in story mode, otherwise the floor the endless run is on
func endless_depth() -> int:
	return endless.depth if endless != null else 0


## A new endless run: the party starts over on the endless class sheets. The title's Endless button calls this,
## then asks the loader for the first floor
func start_endless_run() -> void:
	PartyManager.reset(true)
	endless = EndlessRun.new(PartyManager.run_seed)


func load_dungeon(data) -> void:
	current_dungeon = data
	if endless != null and data != null and data.depth > 0:
		endless.depth = data.depth
	EventBus.dungeon_loaded.emit(data)
	var seed_value: int = data.seed_value if data else -1
	var valid: bool = data.is_valid_layout() if data else false
	print("[GameManager] dungeon loaded seed=%s valid=%s" % [seed_value, valid])


func start_boss_encounter(encounter: Dictionary = {}) -> void:
	var payload := encounter
	if payload.is_empty() and current_dungeon != null and not current_dungeon.boss_encounter.is_empty():
		payload = current_dungeon.boss_encounter.duplicate(true)
	if payload.is_empty():
		payload = EncounterDataScript.boss_stub().to_dict()
	payload["is_boss"] = true
	EventBus.boss_encounter_started.emit(payload)
	EventBus.encounter_started.emit(payload)


func is_state(state: State) -> bool:
	return current_state == state


func _sync_tree_pause() -> void:
	var should_pause := current_state == State.PAUSE
	var tree := get_tree()
	if tree == null:
		return
	var was_paused := tree.paused
	tree.paused = should_pause
	if was_paused != should_pause:
		EventBus.pause_toggled.emit(should_pause)


func _state_name(state: State) -> String:
	return String(State.keys()[state])
