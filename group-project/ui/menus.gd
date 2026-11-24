extends Control
## Pause / Game Over / Victory menus. Shows the panel for the current state.
## Placeholder look; restyle with Macie's assets in the editor (ui/menus.tscn).

@onready var _pause: Control = $PauseMenu
@onready var _game_over: Control = $GameOverMenu
@onready var _victory: Control = $VictoryMenu


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.state_changed.connect(_show_for)
	$PauseMenu/VBox/Resume.pressed.connect(GameManager.resume_from_pause)
	$PauseMenu/VBox/Restart.pressed.connect(GameManager.restart_game)
	$GameOverMenu/VBox/Retry.pressed.connect(func(): get_tree().current_scene.request_retry())
	$GameOverMenu/VBox/Restart.pressed.connect(GameManager.restart_game)
	$VictoryMenu/VBox/PlayAgain.pressed.connect(GameManager.restart_game)
	_show_for(GameManager.current_state)


func _show_for(state: int) -> void:
	_pause.visible = state == GameManager.State.PAUSE
	_game_over.visible = state == GameManager.State.GAME_OVER
	_victory.visible = state == GameManager.State.VICTORY


## Esc toggles pause where the state machine allows it.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if GameManager.is_state(GameManager.State.PAUSE):
		GameManager.resume_from_pause()
	elif GameManager.can_change_to(GameManager.State.PAUSE):
		GameManager.request_pause()
	else:
		return
	get_viewport().set_input_as_handled()
