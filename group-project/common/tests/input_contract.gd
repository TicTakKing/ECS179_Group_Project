## Checks the input contract (board item #14) without a human at the keyboard: every named
## action exists, intents fire only in the right context, a lock actually suppresses them,
## a d-pad can move and commit a cell with no mouse in the room, and a cursor position maps
## back to the cell it was taken from.
##
## Run it from the project root:
##     godot --headless --path . common/tests/input_contract.tscn
##
## Headless is fine: nothing here draws. The picking check is pure projection math, which
## is the part that can silently break -- `Camera3D` knows nothing about the #17 clip-space
## stretch, so a regression there shows up as a cursor that selects the wrong cell toward
## the top and bottom of the screen rather than as an error.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")

const ACTIONS: Array[StringName] = [
	&"move_left", &"move_right", &"move_up", &"move_down",
	&"confirm", &"cancel", &"pause", &"select",
	&"camera_rotate_left", &"camera_rotate_right",
	&"camera_zoom_in", &"camera_zoom_out",
]

## The d-pad belongs to the cell cursor and to menu stepping, and to nothing else. It was
## not free: DPAD_UP and DPAD_DOWN were bound to the camera zoom, so a d-pad press in a
## fight zoomed the camera instead of moving the cursor. Zoom is on the triggers now.
const DPAD_ACTIONS: Dictionary[int, StringName] = {
	JOY_BUTTON_DPAD_UP: &"move_up",
	JOY_BUTTON_DPAD_DOWN: &"move_down",
	JOY_BUTTON_DPAD_LEFT: &"move_left",
	JOY_BUTTON_DPAD_RIGHT: &"move_right",
}


## Stands in for the fighter whose turn it is. All the cell cursor wants from an actor is
## somewhere to start, so a bare node with a cell is enough and no fight has to be run.
class CursorActor:
	extends Node
	var cell: Vector2i = Vector2i.ZERO


var _failures: int = 0
var _confirms: int = 0
var _pauses: int = 0
var _steps: Array[Vector2i] = []
var _hovers: Array[Vector2i] = []
var _selections: Array[Vector2i] = []
var _hover_clears: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_check_actions()
	await _check_controller()
	_check_picking()
	await _check_ui_routing()
	if _failures == 0:
		print("input contract: all checks passed")
	else:
		printerr("input contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _check_actions() -> void:
	print("-- input map")
	for action in ACTIONS:
		if not InputMap.has_action(action):
			_fail("action %s is missing from the input map" % action)
			continue
		var events := InputMap.action_get_events(action)
		if events.is_empty():
			_fail("action %s has no events bound" % action)
			continue
		# Every action must be reachable without a mouse and without a gamepad, except
		# `select`, which is inherently pointer-only until a gamepad cell cursor exists.
		var has_key := false
		var has_pad := false
		for event in events:
			has_key = has_key or event is InputEventKey
			has_pad = has_pad or event is InputEventJoypadButton or event is InputEventJoypadMotion
		if action == &"select":
			# A pad picks a cell by stepping the cursor onto it and pressing `confirm`, so
			# `select` stays pointer-only. A pad binding here would be dead code anyway:
			# `confirm` is handled first and consumes the press.
			if has_pad:
				_fail("select must not have a gamepad binding: it would collide with confirm")
		else:
			if not has_key:
				_fail("action %s has no keyboard binding" % action)
			if not has_pad:
				_fail("action %s has no gamepad binding" % action)
		print("  ok: %s (%d events)" % [action, events.size()])
	_check_dpad_is_the_cursors()


## One device, one job. Nothing may share the d-pad with the cell cursor: with the zoom
## still on DPAD_UP, stepping the cursor up zoomed the camera and the cursor never moved.
func _check_dpad_is_the_cursors() -> void:
	for button: int in DPAD_ACTIONS:
		var wanted: StringName = DPAD_ACTIONS[button]
		var bound := false
		for event in InputMap.action_get_events(wanted):
			if event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == button:
				bound = true
		_expect(bound, "%s carries d-pad button %d, so a pad can step the cursor" % [wanted, button])
	for action in ACTIONS:
		if not InputMap.has_action(action):
			continue
		for event in InputMap.action_get_events(action):
			if not (event is InputEventJoypadButton):
				continue
			var button: int = (event as InputEventJoypadButton).button_index
			if DPAD_ACTIONS.has(button) and DPAD_ACTIONS[button] != action:
				_fail("d-pad button %d is also bound to %s, which the cursor would fight"
						% [button, action])


func _check_controller() -> void:
	print("-- controller")
	var controller := InputController.new()
	add_child(controller)
	controller.confirm_pressed.connect(func() -> void: _confirms += 1)
	controller.navigate_requested.connect(func(step: Vector2i) -> void: _steps.append(step))
	controller.cell_hovered.connect(func(cell: Vector2i) -> void: _hovers.append(cell))
	controller.cell_selected.connect(func(cell: Vector2i) -> void: _selections.append(cell))
	controller.hover_cleared.connect(func() -> void: _hover_clears += 1)
	await get_tree().process_frame

	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	_expect(controller.context == InputController.Context.EXPLORATION,
			"context follows GameManager into EXPLORATION")

	_press(&"confirm")
	await get_tree().process_frame
	_expect(_confirms == 1, "confirm reaches a listener")

	controller.lock(&"test_tween")
	_expect(controller.is_locked(), "lock() locks")
	_press(&"confirm")
	await get_tree().process_frame
	_expect(_confirms == 1, "a lock suppresses confirm")

	controller.release(&"test_tween")
	_expect(not controller.is_locked(), "release() unlocks")
	_press(&"confirm")
	await get_tree().process_frame
	_expect(_confirms == 2, "confirm works again after release")

	# Menu navigation is the one intent that fires only outside the world contexts: in
	# EXPLORATION and COMBAT the same keys move a character, so a choice list must not also
	# be stepping through itself.
	_press(&"move_down")
	await get_tree().process_frame
	_expect(_steps.is_empty(), "the movement keys do not navigate menus from EXPLORATION")

	GameManager.change_state(GameManager.State.DIALOGUE)
	await get_tree().process_frame
	_expect(controller.context == InputController.Context.MENU,
			"DIALOGUE is a MENU context")
	_press(&"move_down")
	_press(&"move_up")
	_press(&"move_left")
	await get_tree().process_frame
	_expect(
		_steps == [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0)],
		"each movement key is one discrete step in a menu, in the direction it points"
	)
	# A menu is still a context, so a lock still has to hold it.
	_steps.clear()
	controller.lock(&"test_menu")
	_press(&"move_down")
	await get_tree().process_frame
	_expect(_steps.is_empty(), "a lock suppresses menu navigation too")
	controller.release(&"test_menu")

	GameManager.change_state(GameManager.State.COMBAT)
	await get_tree().process_frame
	_expect(controller.context == InputController.Context.COMBAT,
			"context follows GameManager into COMBAT")
	_steps.clear()
	_press(&"move_down")
	await get_tree().process_frame
	_expect(_steps.is_empty(), "nor from COMBAT, where the same keys step the cell cursor")

	# The gamepad cell cursor, driven by real `InputEventJoypadButton` presses rather than
	# by actions: an `InputEventAction` carries no device, so an action-only test would pass
	# with no d-pad bound at all, which is exactly the state this shipped in.
	#
	# No mouse has moved in this test, which is the point: before the cursor existed a pad
	# had nothing to select with. The step above left a cursor live, so it is put out first
	# -- what is checked here is the cold start, where nothing has pointed at the board yet.
	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	GameManager.change_state(GameManager.State.COMBAT)
	await get_tree().process_frame
	_hovers.clear()
	_selections.clear()
	var actor := CursorActor.new()
	actor.cell = Vector2i(9, 6)
	add_child(actor)
	EventBus.turn_started.emit(actor)
	await get_tree().process_frame
	_expect(
		_hovers.is_empty(),
		"a turn starting seeds the cursor without lighting a cell, so a mouse player sees nothing new"
	)
	_press_pad(JOY_BUTTON_DPAD_RIGHT)
	await get_tree().process_frame
	_expect(
		_hovers == [Vector2i(10, 6)],
		"a d-pad step moves the cursor off the acting fighter's cell (got %s)" % [_hovers]
	)
	_expect(
		controller.is_pad_driving(),
		"and the press marks the pad as the device in use, which is what the HUD asks"
	)
	_press_pad(JOY_BUTTON_DPAD_DOWN)
	await get_tree().process_frame
	_expect(
		_hovers == [Vector2i(10, 6), Vector2i(10, 7)],
		"and each further step moves it one cell, reported as a hover (got %s)" % [_hovers]
	)
	var confirms_before := _confirms
	_press_pad(JOY_BUTTON_A)
	await get_tree().process_frame
	_expect(
		_selections == [Vector2i(10, 7)],
		"the pad's A button picks the cell the cursor is standing on (got %s)" % [_selections]
	)
	_expect(
		_confirms == confirms_before,
		"and is not also reported as a bare confirm, which nothing in a fight wants twice"
	)
	# A pad is driving, so the cursor belongs on whoever is acting next rather than where
	# the last player left it.
	actor.cell = Vector2i(3, 3)
	EventBus.turn_started.emit(actor)
	await get_tree().process_frame
	_expect(
		_hovers.back() == Vector2i(3, 3),
		"a new turn moves a live cursor onto the next fighter (got %s)" % [_hovers.back()]
	)
	# A lock takes the highlight down -- a camera rotation or a walk tween owns the screen
	# -- but it is a pause in the turn, not the end of it, so the cursor comes back on the
	# cell it was on. Sending it back to the fighter would undo every step the player took.
	_hover_clears = 0
	controller.lock(&"test_rotate")
	_expect(_hover_clears == 1, "a lock puts the cursor out")
	controller.release(&"test_rotate")
	await get_tree().process_frame
	_expect(
		_hovers.back() == Vector2i(3, 3),
		"and the release lights it again on the same cell (got %s)" % [_hovers.back()]
	)
	_press_pad(JOY_BUTTON_DPAD_RIGHT)
	await get_tree().process_frame
	_expect(
		_hovers.back() == Vector2i(4, 3),
		"so the next step carries on from there, not from the fighter's cell (got %s)"
			% [_hovers.back()]
	)
	# A focused Control owns the keyboard: WASD / stick must not step the board behind it.
	var blocker := Button.new()
	add_child(blocker)
	blocker.grab_focus()
	_hovers.clear()
	_press(&"move_right")
	await get_tree().process_frame
	_expect(
		_hovers.is_empty(),
		"while a Control holds focus, movement keys do not step the cell cursor"
	)
	blocker.release_focus()
	blocker.queue_free()
	# Leaving the board is different: a pause is the player stepping away, so the cursor
	# does not come back with the fight and `confirm` means confirm again.
	GameManager.change_state(GameManager.State.PAUSE)
	await get_tree().process_frame
	GameManager.resume_from_pause()
	await get_tree().process_frame
	_selections.clear()
	confirms_before = _confirms
	_press_pad(JOY_BUTTON_A)
	await get_tree().process_frame
	_expect(
		_selections.is_empty() and _confirms == confirms_before + 1,
		"after a pause there is no cursor to pick, so confirm is a plain confirm"
	)
	actor.queue_free()

	# Two holders that happen to pick the same reason must not unlock each other.
	controller.lock(&"tween")
	controller.lock(&"tween")
	controller.release(&"tween")
	_expect(controller.is_locked(), "nested locks under one reason survive a single release")
	controller.release(&"tween")
	_expect(not controller.is_locked(), "the matching second release unlocks")

	# Pause is gated by GameManager, not by the controller's own opinion.
	controller.pause_pressed.connect(func() -> void: _pauses += 1)
	_press(&"pause")
	await get_tree().process_frame
	_expect(_pauses == 1, "pause fires from a state that allows PAUSE")

	GameManager.change_state(GameManager.State.VICTORY)
	await get_tree().process_frame
	_press(&"pause")
	await get_tree().process_frame
	_expect(_pauses == 1, "pause does not fire from VICTORY, which refuses PAUSE")

	# Leave the state machine where the rest of the game expects to find it. VICTORY only
	# leads to MAIN_MENU, so the way back to EXPLORATION is through it.
	GameManager.change_state(GameManager.State.MAIN_MENU)
	GameManager.change_state(GameManager.State.EXPLORATION)
	controller.queue_free()


func _press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)


## A real gamepad button, pressed and let go. The release matters: `Input` holds the action
## down until it arrives, and a button that is never released is a button that cannot be
## pressed a second time.
func _press_pad(button: int) -> void:
	var down := InputEventJoypadButton.new()
	down.button_index = button
	down.pressed = true
	Input.parse_input_event(down)
	var up := InputEventJoypadButton.new()
	up.button_index = button
	up.pressed = false
	Input.parse_input_event(up)


## A cursor placed exactly where a cell renders must pick that same cell back. This is the
## round trip that the clip-space stretch breaks if `screen_to_camera` is ever skipped.
func _check_picking() -> void:
	print("-- picking round trip")
	var rig := preload("res://levels/camera_rig.gd").new()
	var camera := Camera3D.new()
	camera.name = "Camera3D"
	rig.add_child(camera)
	add_child(rig)

	var viewport_size := Vector2(IsoMetrics.VIEW_PX)
	for cell in [Vector2i(10, 7), Vector2i(12, 9), Vector2i(8, 4)]:
		rig.focus_on_cell(cell)
		var world := IsoMetrics.cell_to_world(cell)
		# Where that cell actually lands on screen, including the stretch.
		var projected := camera.unproject_position(world)
		var on_screen := IsoMetrics.camera_to_screen(projected, viewport_size)
		# ...and back out again, the way InputController does it.
		var corrected := IsoMetrics.screen_to_camera(on_screen, viewport_size)
		var origin := camera.project_ray_origin(corrected)
		var direction := camera.project_ray_normal(corrected)
		var hit := origin + direction * (-origin.y / direction.y)
		var picked := IsoMetrics.world_to_cell(hit)
		_expect(picked == cell, "cell %s picks back as %s" % [cell, picked])

	# The cell cursor's steps are read against the camera for the same reason the cursor
	# is: "right" means right on the board the player is looking at. Square on that is
	# world X; a quarter turn of the rig has to turn the d-pad with it.
	var controller := InputController.new()
	add_child(controller)
	camera.current = true
	rig.rotation.y = 0.0
	_expect(
		controller._cell_delta_for(Vector2i(1, 0)) == Vector2i(1, 0),
		"square on, a step right is one cell along X"
	)
	rig.rotation.y = deg_to_rad(90.0)
	_expect(
		controller._cell_delta_for(Vector2i(1, 0)) == Vector2i(0, -1),
		"with the rig turned a quarter, the same step follows the view (got %s)"
			% [controller._cell_delta_for(Vector2i(1, 0))]
	)
	rig.rotation.y = 0.0
	controller.queue_free()
	rig.queue_free()


## The menus take Escape as an intent from the controller rather than reading it. This runs
## against the real `main.tscn`, because the thing worth catching is the wiring: a `Menus`
## that nobody binds swallows nothing and pausing stops working altogether.
func _check_ui_routing() -> void:
	print("-- the UI goes through the controller")
	# A frame first: the controller from the earlier check is only queued for deletion, and
	# two live controllers would both answer the same press.
	await get_tree().process_frame
	var main := MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	var menus := main.get_node("UI/Menus")
	_expect(
		not menus.has_method(&"_unhandled_input"),
		"ui/menus.gd reads no raw input of its own"
	)
	_press(&"pause")
	await get_tree().process_frame
	_expect(
		GameManager.is_state(GameManager.State.PAUSE) and menus.get_node("PauseMenu").visible,
		"a pause press routed through the controller brings the pause menu up"
	)
	_press(&"cancel")
	await get_tree().process_frame
	_expect(
		not GameManager.is_state(GameManager.State.PAUSE)
			and not menus.get_node("PauseMenu").visible,
		"and cancel -- the pad's B button -- closes it again"
	)
	_press_pad(JOY_BUTTON_START)
	await get_tree().process_frame
	_expect(
		GameManager.is_state(GameManager.State.PAUSE)
			and get_viewport().gui_get_focus_owner() == menus.get_node("PauseMenu/Buttons/Resume"),
		"pausing on a pad focuses Resume"
	)
	_press_pad(JOY_BUTTON_DPAD_RIGHT)
	await get_tree().process_frame
	_expect(
		get_viewport().gui_get_focus_owner() == menus.get_node("PauseMenu/Buttons/Restart"),
		"d-pad right steps to Restart"
	)
	_press_pad(JOY_BUTTON_B)
	await get_tree().process_frame
	_expect(
		not GameManager.is_state(GameManager.State.PAUSE)
			and get_viewport().gui_get_focus_owner() == null,
		"pad B closes pause and drops menu focus"
	)
	main.queue_free()
