extends Node
## Singleton state machine. Allowed edges live in one table — no ad-hoc transitions.

enum State {
	MAIN_MENU,
	EXPLORATION,
	DIALOGUE,
	COMBAT,
	PAUSE,
	GAME_OVER,
	VICTORY,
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
}

var current_state: State = State.MAIN_MENU
var previous_state: State = State.MAIN_MENU


func _ready() -> void:
	change_state(State.EXPLORATION)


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
	EventBus.state_changed.emit(current_state)
	return true


## Leave PAUSE only back to the state we paused from (still must be in TRANSITIONS).
func resume_from_pause() -> bool:
	if current_state != State.PAUSE:
		push_error("resume_from_pause called while in %s" % _state_name(current_state))
		return false
	return change_state(previous_state)


func is_state(state: State) -> bool:
	return current_state == state


func _state_name(state: State) -> String:
	return String(State.keys()[state])
