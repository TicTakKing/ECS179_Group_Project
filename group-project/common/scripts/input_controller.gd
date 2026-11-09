extends Node
## Gates gameplay input by GameManager state. Logan/UI wire real actions later.

func can_explore_move() -> bool:
	return GameManager.is_state(GameManager.State.EXPLORATION)


func can_open_combat_menu() -> bool:
	return GameManager.is_state(GameManager.State.COMBAT)


func can_advance_dialogue() -> bool:
	return GameManager.is_state(GameManager.State.DIALOGUE)


func can_pause() -> bool:
	return GameManager.can_change_to(GameManager.State.PAUSE)


func request_pause_if_allowed() -> void:
	if can_pause():
		GameManager.request_pause()
