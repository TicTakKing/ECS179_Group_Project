## Checks the input contract (board item #14) without a human at the keyboard: every named
## action exists, intents fire only in the right context, a lock actually suppresses them,
## and a cursor position maps back to the cell it was taken from.
##
## Run it from the project root:
##     godot --headless --path . common/tests/input_contract.tscn
##
## Headless is fine: nothing here draws. The picking check is pure projection math, which
## is the part that can silently break -- `Camera3D` knows nothing about the #17 clip-space
## stretch, so a regression there shows up as a cursor that selects the wrong cell toward
## the top and bottom of the screen rather than as an error.
extends Node

const ACTIONS: Array[StringName] = [
	&"move_left", &"move_right", &"move_up", &"move_down",
	&"confirm", &"cancel", &"pause", &"select",
	&"camera_rotate_left", &"camera_rotate_right",
	&"camera_zoom_in", &"camera_zoom_out",
]

var _failures: int = 0
var _confirms: int = 0
var _pauses: int = 0
var _steps: Array[Vector2i] = []


func _ready() -> void:
	await get_tree().process_frame
	_check_actions()
	await _check_controller()
	_check_picking()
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
			if has_pad:
				_fail("select must not have a gamepad binding: it would collide with confirm")
		else:
			if not has_key:
				_fail("action %s has no keyboard binding" % action)
			if not has_pad:
				_fail("action %s has no gamepad binding" % action)
		print("  ok: %s (%d events)" % [action, events.size()])


func _check_controller() -> void:
	print("-- controller")
	var controller := InputController.new()
	add_child(controller)
	controller.confirm_pressed.connect(func() -> void: _confirms += 1)
	controller.navigate_requested.connect(func(step: Vector2i) -> void: _steps.append(step))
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
	_expect(_steps.is_empty(), "nor from COMBAT, where the same keys step a unit")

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

	rig.queue_free()
