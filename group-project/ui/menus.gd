extends Control
## Pause / Game Over / Victory menus. Shows the panel for the current state.
##
## Styling comes from the project theme, so there is nothing to set here. What is here is
## focus: a menu that nothing focuses can only be used with a mouse, and a menu that keeps
## focus after it closes kills world movement, because `InputController` stands down while
## a Control holds the keyboard.

@onready var _pause: Control = $PauseMenu
@onready var _game_over: Control = $GameOverMenu
@onready var _victory: Control = $VictoryMenu

## Which menu was up last time the state changed. Held so focus is taken only when a menu
## actually opens and handed back only when one actually closes: doing either on every
## state change would steal the keyboard from an ability button mid-fight, and re-grabbing
## would throw away a selection the player had already moved.
var _open: Control = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.state_changed.connect(_show_for)
	$PauseMenu/VBox/Resume.pressed.connect(GameManager.resume_from_pause)
	$PauseMenu/VBox/Restart.pressed.connect(GameManager.restart_game)
	$GameOverMenu/VBox/Retry.pressed.connect(func(): get_tree().current_scene.request_retry())
	$GameOverMenu/VBox/Restart.pressed.connect(GameManager.restart_game)
	$VictoryMenu/VBox/PlayAgain.pressed.connect(GameManager.restart_game)
	for menu in [_pause, _game_over, _victory]:
		_wire_focus(menu)
	_show_for(GameManager.current_state)


## Declares the focus ring for one menu instead of leaving it to tree order, and wraps it,
## so holding a direction cannot walk the player off the end of a three-item list.
func _wire_focus(menu: Control) -> void:
	var buttons: Array[Button] = []
	for child in menu.get_node("VBox").get_children():
		if child is Button:
			buttons.append(child as Button)
	for i in buttons.size():
		var previous := buttons[(i - 1 + buttons.size()) % buttons.size()]
		var next := buttons[(i + 1) % buttons.size()]
		buttons[i].focus_neighbor_top = previous.get_path()
		buttons[i].focus_previous = previous.get_path()
		buttons[i].focus_neighbor_bottom = next.get_path()
		buttons[i].focus_next = next.get_path()


func _show_for(state: int) -> void:
	_pause.visible = state == GameManager.State.PAUSE
	_game_over.visible = state == GameManager.State.GAME_OVER
	_victory.visible = state == GameManager.State.VICTORY
	var open: Control = null
	for menu in [_pause, _game_over, _victory]:
		if menu.visible:
			open = menu
	$Scrim.visible = open != null
	if open != null and open != _open:
		_focus_first(open)
	elif open == null and _open != null:
		# Released, not merely moved, and only on the way out of a menu: `InputController`
		# refuses world input while any Control holds the keyboard, so a button still
		# focused after the menu closes leaves the player unable to walk. Doing it on every
		# state change would instead snatch focus off whatever the fight had focused.
		get_viewport().gui_release_focus()
	_open = open


func _focus_first(menu: Control) -> void:
	for child in menu.get_node("VBox").get_children():
		if child is Button:
			(child as Button).grab_focus()
			return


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
