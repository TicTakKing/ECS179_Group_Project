## Checks that `GameManager.State.MAIN_MENU` now has a panel answering it (board item
## #57): `ui/menus.tscn` carries a `MainMenu` panel, `ui/menus.gd::_show_for()` raises it
## for that state and only that state, its Start button takes the one transition
## MAIN_MENU allows, and the panel fits the 640x480 design viewport.
##
## Run it from the project root:
##     godot --headless --path . ui/tests/main_menu_contract.tscn
##
## Exits non-zero on failure. Headless is fine: the panel is laid out, not drawn.
##
## The checks worth having are the ones that would otherwise pass by accident. A panel
## that is simply never shown looks identical to a correct one if the only assertion is
## "it is hidden during exploration" -- which was the bug: the state was in the enum and
## in `TRANSITIONS` with no UI behind it. So each visibility check is made after
## deliberately setting `visible` to the wrong value, and fails unless `_show_for()`
## wrote over it.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")

var _failures: int = 0
var _main: Node = null
var _menus: Control = null


func _ready() -> void:
	_main = MAIN.instantiate()
	add_child(_main)
	await get_tree().process_frame
	_menus = _main.get_node("UI/Menus") as Control
	if _menus == null:
		printerr("main menu contract: UI/Menus is gone from main.tscn")
		get_tree().quit(1)
		return
	_expect(GameManager.is_state(GameManager.State.MAIN_MENU), "the game boots into MAIN_MENU")
	var title_screen := _menus.get_node_or_null("MainMenu") as Control
	_expect(title_screen != null and title_screen.visible, "the title screen is visible at boot")
	_check_structure()
	_check_transition_exists()
	await _check_show_for()
	await _check_fits()
	await _check_start_button()
	_check_enter()
	_check_no_overrides()
	if _failures == 0:
		print("main menu contract: all checks passed")
	else:
		printerr("main menu contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


## The panel is named after its state the way the other three are, because `_show_for()`
## and every test that reads these menus finds them by name.
func _check_structure() -> void:
	print("-- the panel exists, named like the other three")
	for name in ["MainMenu", "PauseMenu", "GameOverMenu", "VictoryMenu"]:
		_expect(_menus.get_node_or_null(name) != null, "Menus has a %s" % name)
	_expect(
		_menus.get_node_or_null("MainMenu/Box/VBox/Start") is Button,
		"the main menu has a Start button"
	)
	var title := _menus.get_node_or_null("MainMenu/Box/VBox/Title") as Label
	_expect(title != null and not title.text.is_empty(), "the main menu has a title")
	# Nothing is drawn behind the first screen, so a half-transparent backdrop would show
	# the exploration scene through it.
	var backdrop := _menus.get_node_or_null("MainMenu/Backdrop") as ColorRect
	if backdrop == null:
		_fail("the main menu has no Backdrop")
	else:
		_expect(backdrop.color == UiDesign.INK, "the backdrop is UiDesign.INK")
		_expect(is_equal_approx(backdrop.color.a, 1.0), "the backdrop is opaque")


## The button promises a transition. If the table ever loses the edge the button becomes a
## dead end, so assert the edge rather than only the button.
func _check_transition_exists() -> void:
	print("-- the state machine still allows the move the button makes")
	var allowed: Array = GameManager.TRANSITIONS.get(GameManager.State.MAIN_MENU, [])
	_expect(
		GameManager.State.EXPLORATION in allowed,
		"TRANSITIONS lets MAIN_MENU reach EXPLORATION"
	)


## One panel up per state, and the right one. Each pass is preceded by setting every
## panel's `visible` to the answer we do not want, so a `_show_for()` that had forgotten
## MAIN_MENU would be caught instead of agreeing with a default.
func _check_show_for() -> void:
	print("-- _show_for raises one panel per state")
	var panels := {
		GameManager.State.MAIN_MENU: "MainMenu",
		GameManager.State.PAUSE: "PauseMenu",
		GameManager.State.GAME_OVER: "GameOverMenu",
		GameManager.State.VICTORY: "VictoryMenu",
	}
	for state in panels:
		for name in panels.values():
			# The wrong answer on purpose: the expected panel starts hidden and the rest
			# start shown, so every assertion below needs a write from `_show_for()`.
			(_menus.get_node(name) as Control).visible = panels[state] != name
		_menus._show_for(state)
		await get_tree().process_frame
		for name in panels.values():
			var wanted: bool = panels[state] == name
			_expect(
				(_menus.get_node(name) as Control).visible == wanted,
				"%s is %s in %s" % [
					name, "up" if wanted else "down", _state_name(state)
				]
			)
	# A state with no panel of its own leaves all four down. EXPLORATION is the state a
	# real run spends most of its time in, so a main menu stuck on screen would be the
	# visible failure.
	for name in panels.values():
		(_menus.get_node(name) as Control).visible = true
	_menus._show_for(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	for name in panels.values():
		_expect(
			not (_menus.get_node(name) as Control).visible,
			"%s is down during EXPLORATION" % name
		)


## The layout is fixed and the viewport does not grow, so a longer title or a bigger font
## pushes the box off the screen with nothing to stop it.
func _check_fits() -> void:
	print("-- the panel fits the design viewport")
	_menus._show_for(GameManager.State.MAIN_MENU)
	await get_tree().process_frame
	await get_tree().process_frame
	var panel := _menus.get_node("MainMenu") as Control
	var box := _menus.get_node("MainMenu/Box") as Control
	_expect(panel.visible, "the panel is up, so the box below is really laid out")
	var view := Rect2(Vector2.ZERO, Vector2(UiDesign.DESIGN_SIZE))
	var rect := box.get_global_rect()
	_expect(rect.size.x > 0.0 and rect.size.y > 0.0, "the box has a size")
	_expect(
		rect.position.x >= -0.5 and rect.position.y >= -0.5
		and rect.end.x <= view.size.x + 0.5 and rect.end.y <= view.size.y + 0.5,
		"the box fits the %dx%d viewport (%d,%d %dx%d)" % [
			view.size.x, view.size.y,
			rect.position.x, rect.position.y, rect.size.x, rect.size.y
		]
	)


## Pressing Start has to leave the game exploring. Driven through `emit_signal` rather
## than a synthetic click so the check is about the wiring, not about input routing.
func _check_start_button() -> void:
	print("-- Start begins the game")
	if not GameManager.is_state(GameManager.State.MAIN_MENU):
		if not GameManager.change_state(GameManager.State.MAIN_MENU):
			_fail(
				"cannot reach MAIN_MENU from %s to test the button"
				% _state_name(GameManager.current_state)
			)
			return
	var start := _menus.get_node("MainMenu/Box/VBox/Start") as Button
	_expect(start.pressed.get_connections().size() > 0, "Start has something connected")
	start.pressed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while GameManager.is_state(GameManager.State.MAIN_MENU) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_expect(
		GameManager.is_state(GameManager.State.EXPLORATION),
		"Start leaves the game in EXPLORATION, got %s"
			% _state_name(GameManager.current_state)
	)


## `ui/menus.tscn` is exempt from the project-wide no-overrides rule in
## `theme_contract.gd`, because vijit's screens build their look in code. The new panel
## takes its look from the same theme the file builds, so it holds the line anyway.
func _check_no_overrides() -> void:
	print("-- the new panel carries no theme overrides")
	var offenders: Array[String] = []
	var panel := _menus.get_node("MainMenu") as Control
	for node in _descendants(panel):
		var control := node as Control
		if control == null:
			continue
		for property in control.get_property_list():
			var name := String(property["name"])
			if not name.begins_with("theme_override_"):
				continue
			if control.get(name) != null:
				offenders.append("%s sets %s" % [control.name, name])
	for offender in offenders:
		_fail(offender)
	if offenders.is_empty():
		print("  ok: MainMenu and its children track the theme")


func _check_enter() -> void:
	print("-- Enter starts the game without button focus")
	if not GameManager.change_state(GameManager.State.MAIN_MENU):
		_fail("cannot return to the title screen to test Enter")
		return

	# Use a detached loader so completion is controlled independently of worker timing.
	var loader := DungeonLoader.new()
	var original_loader := _main.get_node("World/DungeonLoader") as DungeonLoader
	_menus.bind_dungeon_loader(loader)
	var start := _menus.get_node("MainMenu/Box/VBox/Start") as Button
	_expect(get_viewport().gui_get_focus_owner() == null, "no control has keyboard focus")

	_send_enter(true, true)
	_expect(not start.disabled, "an echo cannot start the game")
	_send_enter(true)
	_expect(GameManager.is_state(GameManager.State.MAIN_MENU), "Enter waits for generation")
	_expect(start.disabled and start.text == "Loading...", "Start shows the pending request")
	_send_enter(false)
	_send_enter(true)
	_send_enter(false)
	_expect(loader.generation_finished.get_connections().size() == 1, "repeated Enter queues only one start")

	loader.is_generating = false
	loader.generation_finished.emit()
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "generation completion begins exploration")
	_expect(not start.disabled and start.text == "Start", "Start resets after loading")
	_send_enter(true)
	_send_enter(false)
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "Enter during exploration leaves the state alone")

	_menus.bind_dungeon_loader(original_loader)
	loader.free()


func _send_enter(pressed: bool, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ENTER
	event.physical_keycode = KEY_ENTER
	event.pressed = pressed
	event.echo = echo
	get_viewport().push_input(event)


func _descendants(node: Node) -> Array[Node]:
	var found: Array[Node] = [node]
	for child in node.get_children():
		found.append_array(_descendants(child))
	return found


func _state_name(state: int) -> String:
	return String(GameManager.State.keys()[state])
