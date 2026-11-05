extends Node

enum State {
	MAIN_MENU,
	EXPLORATION,
	DIALOGUE,
	COMBAT,
	PAUSE,
	GAME_OVER,
	VICTORY,
}

var current_state: State = State.MAIN_MENU
var previous_state: State = State.MAIN_MENU


func _ready() -> void:
	change_state(State.EXPLORATION)


func change_state(new_state: State) -> void:
	if new_state == current_state:
		return
	previous_state = current_state
	current_state = new_state
	EventBus.state_changed.emit(current_state)


func is_state(state: State) -> bool:
	return current_state == state
