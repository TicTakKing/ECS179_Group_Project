## Holds the test hooks (#38): that the four debug actions exist in the input map, that
## `InputController` turns each into a `debug_requested` intent, and that F1 in a real
## `main.tscn` leaves the combat HUD on screen waiting on a player turn.
##
##     godot --headless --path . common/tests/debug_hooks_contract.tscn
##
## Exits non-zero on failure. This is the one path a tester has into COMBAT, so it is worth
## an assertion: every emitter of `encounter_started` in a normal run is out of reach today
## and the HUD reads as missing when it is only unreachable.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")

var _failures: PackedStringArray = []
var _main: Node = null
var _hud: CombatHud = null
var _input: InputController = null


func _ready() -> void:
	_check_actions_exist()
	await _build()
	if _main == null or _hud == null or _input == null:
		printerr("debug hooks contract: setup failed")
		get_tree().quit(1)
		return
	await _check_each_action_is_heard()
	await _check_hud_comes_up()
	if _failures.is_empty():
		print("debug hooks contract: OK")
		get_tree().quit(0)
		return
	for failure in _failures:
		printerr("debug hooks contract: %s" % failure)
	get_tree().quit(1)


func _fail(message: String) -> void:
	_failures.append(message)


## The actions live in `project.godot`, not in the script, so the script compiling proves
## nothing about them. A missing action makes `is_action_pressed` push an error and the
## hook silently never fires.
func _check_actions_exist() -> void:
	for action: StringName in InputController.DEBUG_ACTIONS:
		if not InputMap.has_action(action):
			_fail("no '%s' action in the input map" % action)
		elif InputMap.action_get_events(action).is_empty():
			_fail("'%s' is in the input map with nothing bound to it" % action)


func _build() -> void:
	_main = MAIN.instantiate()
	add_child(_main)
	for i in 20:
		await get_tree().process_frame
	_hud = _main.get_node_or_null(^"UI/CombatHud") as CombatHud
	_input = _main.get_node_or_null(^"InputController") as InputController


## Every action reaches `debug_requested`, under its own name. A hook bound to a key that
## nothing listens for looks identical to one that is broken.
func _check_each_action_is_heard() -> void:
	# `Main` is taken off the signal for this check. Pressing the keys for real would run
	# the hooks, and `debug_encounter` starts a fight -- which is the next check's job and
	# would be already done by the time it ran. This one is only about whether the press
	# becomes an intent at all.
	_input.debug_requested.disconnect(_main._on_debug_requested)
	var heard: Array[StringName] = []
	var tap := func(action: StringName): heard.append(action)
	_input.debug_requested.connect(tap)
	for action: StringName in InputController.DEBUG_ACTIONS:
		for event in InputMap.action_get_events(action):
			Input.parse_input_event(_pressed(event))
			await get_tree().process_frame
			break
	_input.debug_requested.disconnect(tap)
	_input.debug_requested.connect(_main._on_debug_requested)
	for action: StringName in InputController.DEBUG_ACTIONS:
		if not action in heard:
			_fail("pressing '%s' emitted no debug_requested" % action)


## The reason these exist. Combat has a view to pick cells against now (#49), so the party's
## turns ship with the HUD and F1 alone has to leave it up and waiting. F4 is what it always
## was, a toggle; what it is for has reversed, and it is now the way to a fight that plays
## itself in front of a tester.
func _check_hud_comes_up() -> void:
	var start := _main.get_node("UI/Menus/MainMenu/Box/VBox/Start") as Button
	start.pressed.emit()
	if _hud.visible:
		_fail("the HUD is visible outside combat")
	if not _hud.drive_player_turns:
		_fail("the party's turns do not start with the HUD")
	var combat := _main.get_node_or_null(^"Combat")
	if combat != null and combat.auto_play_party:
		_fail("the battle loop is still set to play the party itself")
	_input.debug_requested.emit(&"debug_encounter")
	# Real seconds rather than frames, since a monster ahead in initiative plays its turn out before the party's comes up
	var started_at := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started_at < 10000:
		await get_tree().process_frame
		if combat != null and combat.current_actor != null and combat.current_actor.is_player_side:
			break
	if not GameManager.is_state(GameManager.State.COMBAT):
		_fail("debug_encounter did not reach COMBAT")
	if not _hud.visible:
		_fail("the HUD is not on screen in combat")
	if combat != null and combat.current_actor == null:
		_fail("the fight is not holding on an actor, so the HUD has nothing to show")
	# Both halves have to move together, or the HUD lets go of turns the loop still waits
	# for and the fight stalls with nobody able to play it.
	_input.debug_requested.emit(&"debug_player_turns")
	await get_tree().process_frame
	if _hud.drive_player_turns:
		_fail("debug_player_turns did not hand the party's turns back to the AI")
	if combat != null and not combat.auto_play_party:
		_fail("the battle loop was not handed them back")


static func _pressed(event: InputEvent) -> InputEvent:
	var copy := event.duplicate() as InputEvent
	if copy is InputEventKey:
		(copy as InputEventKey).pressed = true
	return copy
