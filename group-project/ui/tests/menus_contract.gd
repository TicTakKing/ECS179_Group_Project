## Checks the menus contract (board item #25): a menu that opens takes the keyboard, a menu
## that closes gives it back, and every button is reachable by focus without a mouse.
##
## Run it from the project root:
##     godot --headless --path . ui/tests/menus_contract.tscn
##
## Headless is fine: focus is a property, not a pixel. The failure worth catching is the
## quiet one -- `InputController` stands down while any Control holds the keyboard, so a
## button still focused after the pause menu closes leaves the player unable to walk, with
## nothing on screen to explain why.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")

var _failures: int = 0
var _menus: Control = null


func _ready() -> void:
	var main := MAIN.instantiate()
	add_child(main)
	_menus = main.get_node("UI/Menus")
	await get_tree().process_frame
	_check_closed()
	await _check_opens()
	await _check_closes()
	_check_focus_ring()
	await _check_focus_is_not_stolen()
	if _failures == 0:
		print("menus contract: all checks passed")
	else:
		printerr("menus contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _focus_owner() -> Control:
	return get_viewport().gui_get_focus_owner()


func _check_closed() -> void:
	print("-- nothing open")
	_expect(not _menus.get_node("Scrim").visible, "no scrim while no menu is up")
	_expect(_focus_owner() == null, "and nothing is holding the keyboard")


func _check_opens() -> void:
	print("-- pausing")
	GameManager.request_pause()
	await get_tree().process_frame
	_expect(_menus.get_node("PauseMenu").visible, "the pause menu is up")
	_expect(_menus.get_node("Scrim").visible, "with the scrim behind it")
	_expect(
		_focus_owner() == _menus.get_node("PauseMenu/VBox/Resume"),
		"and the first button has the keyboard, so a gamepad can act without a mouse"
	)


func _check_closes() -> void:
	print("-- resuming")
	GameManager.resume_from_pause()
	await get_tree().process_frame
	_expect(not _menus.get_node("PauseMenu").visible, "the menu is down")
	_expect(not _menus.get_node("Scrim").visible, "and so is the scrim")
	# The one that matters: InputController refuses world input while a Control holds the
	# keyboard, so a button left focused here means the player cannot walk afterwards.
	_expect(_focus_owner() == null, "and the keyboard is handed back to the world")


## Focus is taken only when a menu opens and handed back only when one closes. Doing
## either on every state change would snatch the keyboard off whatever the fight had
## focused, and re-grabbing would throw away a selection the player had already moved.
func _check_focus_is_not_stolen() -> void:
	print("-- focus is taken and given back once, not on every state change")
	GameManager.request_pause()
	await get_tree().process_frame
	var second := _menus.get_node("PauseMenu/VBox/Restart") as Button
	second.grab_focus()
	# A repeat of the same state must not drag the cursor back to the first button.
	EventBus.state_changed.emit(GameManager.State.PAUSE)
	await get_tree().process_frame
	_expect(
		_focus_owner() == second,
		"a repeated state change leaves the player's selection where they put it"
	)
	GameManager.resume_from_pause()
	await get_tree().process_frame
	_expect(_focus_owner() == null, "closing hands the keyboard back")
	# Something else in the UI takes focus, and a state change with no menu in it must
	# leave that alone.
	var elsewhere := Button.new()
	add_child(elsewhere)
	elsewhere.grab_focus()
	EventBus.state_changed.emit(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	_expect(
		_focus_owner() == elsewhere,
		"a state change with no menu in it does not snatch focus from the rest of the UI"
	)
	elsewhere.queue_free()


func _check_focus_ring() -> void:
	print("-- focus order is declared, not inherited from tree order")
	for name in ["PauseMenu", "GameOverMenu", "VictoryMenu"]:
		var buttons: Array[Button] = []
		for child in _menus.get_node("%s/VBox" % name).get_children():
			if child is Button:
				buttons.append(child as Button)
		if buttons.is_empty():
			_fail("%s has no buttons" % name)
			continue
		var wrapped := true
		for i in buttons.size():
			var below := buttons[i].get_node_or_null(buttons[i].focus_neighbor_bottom)
			var above := buttons[i].get_node_or_null(buttons[i].focus_neighbor_top)
			if below != buttons[(i + 1) % buttons.size()]:
				wrapped = false
			if above != buttons[(i - 1 + buttons.size()) % buttons.size()]:
				wrapped = false
		_expect(
			wrapped,
			"%s's %d buttons form a ring, so holding a direction cannot walk off the end"
				% [name, buttons.size()]
		)
