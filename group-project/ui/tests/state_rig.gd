## Tester rig: walk the game through every `GameManager` state by clicking, and look at
## Macie's three GUI sheets next to the regions the code actually cuts out of them.
##
##     godot --path . ui/tests/state_rig.tscn
##
## It hosts the real `common/scenes/main.tscn` underneath, so what you see in each state is
## the shipping UI and not a mock-up. The drawer on the right drives it.
##
## Two rules it keeps, because a rig that cheats teaches the wrong thing:
##
##  - It never writes `GameManager.current_state`. Every move goes through
##    `change_state`, so a transition that is not in `GameManager.TRANSITIONS` cannot
##    happen here either. A state that is more than one hop away is reached by walking the
##    shortest legal route, one hop at a time, with the route printed as it goes.
##  - The sheet overlay reads its regions out of the live `Theme` rather than from a list
##    typed in here, so it cannot drift from what ships. Re-cut a stylebox and the box
##    moves with it.
##
## `ui/tests/state_rig_contract.tscn` holds the routing half of that headless.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")

## Seconds between hops while walking a multi-step route, so the readout is readable
## rather than a blur. Created with `process_always`, because the walk may pass through
## PAUSE, which pauses the tree.
const HOP_DELAY_SEC := 0.35

const DRAWER_WIDTH := 208
const COLLAPSED_WIDTH := 24

## The sheets, in the order the drawer lists them.
const SHEETS := [
	{
		&"key": &"combat",
		&"label": "Combat",
		&"paths": ["res://ui/assets/combat_sheet.png"],
		&"note": (
			"Shipping. Theme styleboxes, menu panels/buttons, and TurnOrderBar "
			+ "markers are cut from here."
		),
	},
	{
		&"key": &"dialogue",
		&"label": "Dialogue",
		&"paths": ["res://ui/assets/dialogue_sheet.png"],
		&"note": (
			"Shipping in DialogueBox (ui/dialogue/dialogue_box.gd); regions are "
			+ "cut on the node rather than in Theme."
		),
	},
	{
		&"key": &"pause",
		&"label": "Pause",
		&"paths": ["res://ui/assets/pause_sheet.png"],
		&"note": (
			"Shipping in PartyPanel (ui/pause/party_panel.gd); regions are cut "
			+ "on the node rather than in Theme."
		),
	},
]

## Drawn behind a sheet so its transparency reads as transparent rather than as black art.
const CHECKER_SIZE := 8
const CHECKER_A := Color(0.14, 0.15, 0.18)
const CHECKER_B := Color(0.10, 0.11, 0.14)

## What a tester should be looking at in each state. Every state in `GameManager.State` has
## an entry so the rig's drawer describes the live surfaces for that state.
const STATE_NOTES := {
	GameManager.State.MAIN_MENU: (
		"World hidden; Menus/MainMenu panel shown with title and Start button."
	),
	GameManager.State.EXPLORATION: (
		"World, grid, PartyHud (top-left roster), and PartyFollow follower line. "
		+ "Click an archer to select it, then click a floor cell to walk."
	),
	GameManager.State.DIALOGUE: (
		"World visible with DialogueBox on screen (portrait, speaker, text, choices). "
		+ "Entering DIALOGUE alone leaves it blank; use Preview dialogue to talk to Rook."
	),
	GameManager.State.COMBAT: (
		"Combat scene with CombatView camera, GridOverlay highlights, and CombatHud "
		+ "(turn order bar, unit panel, ability bar, End turn). Use Start encounter; "
		+ "entering COMBAT alone starts no battle."
	),
	GameManager.State.PAUSE: (
		"PauseMenu (Resume, Restart Game) and PartyPanel bottom strip over the "
		+ "underlying view; tree paused. Hover a filled PartyPanel slot to slide up its stats."
	),
	GameManager.State.GAME_OVER: "GameOverMenu: Retry Battle and Restart Game.",
	GameManager.State.VICTORY: "VictoryMenu: Play Again.",
	GameManager.State.LEVEL_UP: (
		"World visible under the LevelUpPicker. It opens by itself after XP leaves a member "
		+ "owing a pick, and closes back to exploration once every pick is made. Entering "
		+ "LEVEL_UP alone shows no cards."
	),
}

enum Mode { STATES, SHEETS, SURFACES }

var _main: Node = null
var _hud: CombatHud = null

var _drawer: PanelContainer = null
var _body: VBoxContainer = null
var _scroll: ScrollContainer = null
var _title: Label = null
var _collapse: Button = null
var _collapsed: bool = false

var _readout: Label = null
var _trail: Label = null
var _states_panel: VBoxContainer = null
var _sheets_panel: VBoxContainer = null
var _surfaces_panel: VBoxContainer = null
var _mode_buttons: Dictionary = {}
var _mode: Mode = Mode.STATES

var _state_buttons: Dictionary = {}
var _state_note: Label = null

var _surface_view: Control = null
var _surface_host: Control = null
var _surface_note: Label = null
var _surface_buttons: Dictionary = {}
var _surface: StringName = &""
var _dice: DiceOverlay = null
var _switching_surface: bool = false
var _sample_actor: Character = null
var _sheet_view: Control = null
var _sheet_image: TextureRect = null
var _sheet_overlay: Control = null
var _sheet_note: Label = null
var _sheet_legend: Label = null
var _sheet_buttons: Dictionary = {}
var _sheet_present: Dictionary = {}
var _show_regions: bool = true
var _sheet_key: StringName = &"combat"
var _sheet_regions: Array = []

var _walking: bool = false


# -- Route ---------------------------------------------------------------------
# Static and UI-free so the contract can exercise it headless.

## Shortest legal route from `from` to `to`, as the states to pass through, `to` last and
## `from` left out. Empty if there is no route, or if you are already there. Breadth-first
## over `GameManager.TRANSITIONS`, which is the only table that decides what is legal.
static func route(from: int, to: int) -> Array[int]:
	var result: Array[int] = []
	if from == to:
		return result
	var came_from := {from: from}
	var frontier: Array[int] = [from]
	while not frontier.is_empty():
		var state: int = frontier.pop_front()
		for next in GameManager.TRANSITIONS.get(state, []):
			if came_from.has(next):
				continue
			came_from[next] = state
			if next == to:
				var step: int = to
				while step != from:
					result.push_front(step)
					step = came_from[step]
				return result
			frontier.append(next)
	return result


static func state_name(state: int) -> String:
	return String(GameManager.State.keys()[state])


# -- Boot ----------------------------------------------------------------------

func _ready() -> void:
	_main = MAIN.instantiate()
	_hud = _main.get_node_or_null(^"UI/CombatHud") as CombatHud
	if _hud != null:
		# Set before the HUD's `_ready`: it claims the party's turns off the AI there, and
		# the battle loop reads `auto_play_party` once. On by default here because the whole
		# point of the rig is to stop on a player turn and look at the panels -- with it off
		# the AI plays both sides and the HUD flickers past.
		_hud.drive_player_turns = true
	add_child(_main)
	_build_drawer()
	_refresh()
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.combat_ended.connect(_on_combat_ended)
	EventBus.turn_started.connect(_on_turn_started)
	print("[StateRig] up | hosting main.tscn | state=%s" % state_name(GameManager.current_state))


## `ui/menus.gd` wires Game Over's Retry to `get_tree().current_scene.request_retry()`,
## and under the rig the current scene is the rig, not `Main`. Pass it down so his menu
## works here exactly as it does in the real build.
func request_retry() -> void:
	if _main != null and _main.has_method("request_retry"):
		_main.request_retry()


# -- Drawer --------------------------------------------------------------------

func _build_drawer() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 128
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)

	# The sheet viewer sits under the drawer and over the game, so collapsing the drawer
	# shows a 640-wide sheet whole.
	_sheet_view = _build_sheet_view()
	layer.add_child(_sheet_view)
	_surface_view = _build_surface_view()
	layer.add_child(_surface_view)

	_drawer = PanelContainer.new()
	_drawer.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_drawer.offset_left = -DRAWER_WIDTH
	_drawer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(_drawer)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", UiDesign.PAD)
	margin.add_theme_constant_override("margin_right", UiDesign.PAD)
	margin.add_theme_constant_override("margin_top", UiDesign.PAD)
	margin.add_theme_constant_override("margin_bottom", UiDesign.PAD)
	_drawer.add_child(margin)

	var shell := VBoxContainer.new()
	shell.add_theme_constant_override("separation", UiDesign.PAD)
	margin.add_child(shell)

	var header := HBoxContainer.new()
	shell.add_child(header)
	_title = Label.new()
	_title.text = "State rig"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_collapse = Button.new()
	_collapse.text = ">>"
	_collapse.tooltip_text = "Hide the drawer and leave the screen to the game"
	_collapse.pressed.connect(_toggle_collapsed)
	header.add_child(_collapse)

	# The drawer holds more than 480px of controls in Sheets mode, so it scrolls rather
	# than running off the bottom of a screen whose height is fixed by the camera contract.
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shell.add_child(_scroll)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", UiDesign.PAD)
	_scroll.add_child(_body)

	_readout = Label.new()
	_readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(_readout)

	_trail = Label.new()
	_trail.theme_type_variation = &"Figures"
	_trail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(_trail)

	_body.add_child(HSeparator.new())

	var modes := HBoxContainer.new()
	_body.add_child(modes)
	for entry in [[Mode.STATES, "States"], [Mode.SHEETS, "Sheets"], [Mode.SURFACES, "UI"]]:
		var button := Button.new()
		button.text = entry[1]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true
		button.pressed.connect(_set_mode.bind(entry[0]))
		modes.add_child(button)
		_mode_buttons[entry[0]] = button

	_states_panel = _build_states_panel()
	_body.add_child(_states_panel)
	_sheets_panel = _build_sheets_panel()
	_body.add_child(_sheets_panel)
	_surfaces_panel = _build_surfaces_panel()
	_body.add_child(_surfaces_panel)
	_set_mode(Mode.STATES)


## Collapses to the button and nothing else, so a 640-wide sheet or the right-hand end of
## the combat HUD can be seen whole. The button stays because it is the way back.
func _toggle_collapsed() -> void:
	_collapsed = not _collapsed
	_scroll.visible = not _collapsed
	_title.visible = not _collapsed
	_collapse.text = "<<" if _collapsed else ">>"
	_drawer.offset_left = -(COLLAPSED_WIDTH if _collapsed else DRAWER_WIDTH)


func _set_mode(mode: Mode) -> void:
	_mode = mode
	_states_panel.visible = mode == Mode.STATES
	_sheets_panel.visible = mode == Mode.SHEETS
	_surfaces_panel.visible = mode == Mode.SURFACES
	_sheet_view.visible = mode == Mode.SHEETS
	_surface_view.visible = mode == Mode.SURFACES
	for key in _mode_buttons:
		(_mode_buttons[key] as Button).disabled = key == mode


# -- States --------------------------------------------------------------------

func _build_states_panel() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UiDesign.PAD)

	# What the tester should be looking at here, and what is missing from it.
	_state_note = Label.new()
	_state_note.theme_type_variation = &"Figures"
	_state_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_state_note)

	# Two columns: seven full-width buttons plus the actions below them overflow 480px.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", UiDesign.PAD)
	grid.add_theme_constant_override("v_separation", UiDesign.PAD)
	box.add_child(grid)
	for state in GameManager.State.values():
		var button := Button.new()
		button.text = state_name(state).capitalize()
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.clip_text = true
		button.pressed.connect(_go_to.bind(state))
		grid.add_child(button)
		_state_buttons[state] = button

	box.add_child(HSeparator.new())

	var encounter := Button.new()
	encounter.text = "Start encounter"
	encounter.tooltip_text = (
		"Routes to exploration, then emits EventBus.encounter_started -- the same way "
		+ "Main enters a fight. Entering COMBAT on its own only changes state; it starts "
		+ "no battle, so the HUD has nothing to show."
	)
	encounter.pressed.connect(_start_encounter.bind(false))
	box.add_child(encounter)

	var boss := Button.new()
	boss.text = "Start boss fight"
	boss.tooltip_text = "GameManager.start_boss_encounter() -- the boss stub, is_boss true."
	boss.pressed.connect(_start_encounter.bind(true))
	box.add_child(boss)

	var preview_dialogue := Button.new()
	preview_dialogue.text = "Preview dialogue"
	preview_dialogue.tooltip_text = (
		"Routes to exploration if needed and runs DialogueRunner.request_talk(&\"rook\") "
		+ "so DialogueBox shows live lines, choices, and portrait."
	)
	preview_dialogue.pressed.connect(_preview_dialogue)
	box.add_child(preview_dialogue)

	var drive := CheckButton.new()
	drive.text = "Player turns"
	drive.button_pressed = true
	drive.tooltip_text = (
		"On: CombatHud takes the party's turns off the AI so a player turn waits for "
		+ "grid clicks or End turn. Off: the AI plays both sides and the fight runs itself."
	)
	drive.toggled.connect(_set_drive_player_turns)
	box.add_child(drive)

	return box


func _go_to(state: int) -> void:
	if _walking or state == GameManager.current_state:
		return
	var hops := route(GameManager.current_state, state)
	if hops.is_empty():
		_trail.text = "No legal route from %s to %s." % [
			state_name(GameManager.current_state), state_name(state)
		]
		return
	await _walk(hops)


func _walk(hops: Array[int]) -> void:
	_walking = true
	_refresh()
	var from := GameManager.current_state
	var names: PackedStringArray = [state_name(from)]
	for hop in hops:
		names.append(state_name(hop))
	print("[StateRig] route %s" % " -> ".join(names))
	for i in hops.size():
		var hop: int = hops[i]
		_trail.text = "Walking %s  (step %d of %d)" % [
			" > ".join(names), i + 1, hops.size()
		]
		# PAUSE is left through `resume_from_pause`, which is the call the pause menu makes
		# and the only one that restores `previous_state`. Where the route leaves PAUSE for
		# exactly that state, take the real door rather than a sideways `change_state`.
		var moved: bool
		if (
			GameManager.current_state == GameManager.State.PAUSE
			and hop == GameManager.previous_state
		):
			moved = GameManager.resume_from_pause()
		elif hop == GameManager.State.PAUSE:
			moved = GameManager.request_pause()
		else:
			moved = GameManager.change_state(hop)
		if not moved:
			_trail.text = "Refused: %s -> %s. The route is stale; try again." % [
				state_name(GameManager.current_state), state_name(hop)
			]
			break
		if i < hops.size() - 1:
			await get_tree().create_timer(HOP_DELAY_SEC).timeout
	_walking = false
	_refresh()


func _start_encounter(is_boss: bool) -> void:
	if _walking:
		return
	# `Main` answers `encounter_started` with `change_state(COMBAT)`, so the state we are
	# in has to be one COMBAT is reachable from.
	if not GameManager.can_change_to(GameManager.State.COMBAT):
		var hops := route(GameManager.current_state, GameManager.State.EXPLORATION)
		if not hops.is_empty():
			await _walk(hops)
	if is_boss:
		GameManager.start_boss_encounter()
	else:
		EventBus.encounter_started.emit({})
	_refresh()


## Routes to EXPLORATION if needed, clears any prior interrupted talk, and starts Rook's
## sample conversation through DialogueRunner so DialogueBox renders live content.
func _preview_dialogue() -> void:
	if _walking:
		return
	var runner := _main.get_node_or_null(^"DialogueRunner") if _main != null else null
	if runner == null or not runner.has_method(&"request_talk"):
		return
	if not GameManager.is_state(GameManager.State.EXPLORATION):
		var hops := route(GameManager.current_state, GameManager.State.EXPLORATION)
		if hops.is_empty():
			return
		await _walk(hops)
		if not GameManager.is_state(GameManager.State.EXPLORATION):
			return
	if runner.has_method(&"_end"):
		runner._end()
	runner.request_talk(&"rook")
	_refresh()


func _set_drive_player_turns(on: bool) -> void:
	if _hud == null:
		return
	_hud.drive_player_turns = on
	var combat := _main.get_node_or_null(^"Combat")
	if combat != null:
		combat.auto_play_party = not on
	_refresh()


# -- Sheets --------------------------------------------------------------------

# -- Surfaces ------------------------------------------------------------------
# Every UI surface the project has, each reachable in one click. Three of them -- the
# combat HUD, the tooltips and the menus -- are only ever on screen in one state, so
# reaching them means getting the game into that state first; the button does that rather
# than asking the tester to know it. The theme board and the dice overlay belong to no
# state at all and had no way to be seen before this.

func _build_surfaces_panel() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UiDesign.PAD)

	for entry in [
		[&"hud", "Combat HUD"],
		[&"tooltip", "Tooltips"],
		[&"theme", "Theme board"],
		[&"dice", "Dice overlay"],
		[&"menus", "Menus"],
	]:
		var button := Button.new()
		button.text = entry[1]
		button.pressed.connect(_show_surface.bind(entry[0]))
		box.add_child(button)
		_surface_buttons[entry[0]] = button

	box.add_child(HSeparator.new())

	_surface_note = Label.new()
	_surface_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_surface_note)

	return box


## Host for the surfaces that are not part of any state: the theme board and the dice
## overlay. The ones that are -- HUD, tooltips, menus -- are shown by putting the game in
## their state and leaving this empty, so what the tester sees is the shipping surface and
## not a copy of it built here.
func _build_surface_view() -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.visible = false
	root.process_mode = Node.PROCESS_MODE_ALWAYS
	_surface_host = Control.new()
	_surface_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_surface_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_surface_host)
	return root


func _show_surface(key: StringName) -> void:
	# Clearing the screen can take several hops, and only the pressed button was disabled
	# while it did, so a second surface clicked during the walk added its demo alongside
	# the first and the tooltips ended up stacked on the theme board.
	if _switching_surface:
		return
	_switching_surface = true
	_surface = key
	for child in _surface_host.get_children():
		_surface_host.remove_child(child)
		child.queue_free()
	for surface_key in _surface_buttons:
		(_surface_buttons[surface_key] as Button).disabled = surface_key == key
	match key:
		&"hud":
			_surface_note.text = (
				"Turn order bar, unit panel, ability bar with uses pips, End turn. "
				+ "Starting a fight so there is an actor to show."
			)
			_start_encounter(false)
		&"tooltip":
			await _clear_screen()
			_surface_note.text = (
				"Every figure the UI shows lives in a tooltip, not on a control face. "
				+ "Hover or focus a button below. The figures are composed per hover "
				+ "from the same data the command layer checks."
			)
			_surface_host.add_child(_build_tooltip_demo())
		&"theme":
			await _clear_screen()
			_surface_note.text = (
				"Every stylebox and text colour in `game_theme.tres`, drawn directly, "
				+ "so the five button states can be compared side by side instead of "
				+ "one at a time under a cursor."
			)
			_surface_host.add_child(_build_theme_board())
		&"dice":
			await _clear_screen()
			_surface_note.text = (
				"Dominic's overlay: a 272x150 art target in a SubViewport, upscaled by "
				+ "the largest whole factor that fits. Press to roll again."
			)
			_surface_host.add_child(_build_dice_demo())
		&"menus":
			_surface_note.text = (
				"Main menu, pause, game over and victory are states in ui/menus.tscn, "
				+ "so the States tab is where they live. Routing to PAUSE now."
			)
			await _go_to(GameManager.State.PAUSE)
	_switching_surface = false


## The three surfaces that belong to no state are shown over an empty screen rather than
## over whatever the last one left up -- a demo of the tooltips with the combat HUD still
## behind them is a demo of two things at once.
func _clear_screen() -> void:
	if GameManager.is_state(GameManager.State.EXPLORATION):
		return
	# A walk already in flight owns the route; `_go_to` would refuse and return at once,
	# leaving the demo drawn over whatever state that walk is passing through.
	while _walking:
		await get_tree().process_frame
	await _go_to(GameManager.State.EXPLORATION)


## A row of real `AbilityButton`s on a real actor, so the tooltips are the shipping ones
## rather than a sample of the same words.
func _build_tooltip_demo() -> Control:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", UiDesign.PAD)
	panel.add_child(rows)

	var heading := Label.new()
	heading.text = "Hover an ability"
	rows.add_child(heading)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", UiDesign.PAD)
	rows.add_child(bar)
	var actor := _tooltip_actor()
	for path in [
		"res://combat/abilities/sword.tres",
		"res://combat/abilities/bow.tres",
		"res://combat/abilities/fireball.tres",
		"res://combat/abilities/health_potion.tres",
	]:
		if not ResourceLoader.exists(path):
			continue
		var button := AbilityButton.new()
		button.setup(load(path) as AbilityData, actor)
		bar.add_child(button)

	var plain := Button.new()
	plain.text = "Plain tooltip"
	plain.tooltip_text = (
		"A control with no figures of its own still gets the themed panel, because the "
		+ "theme styles Godot's built-in tooltip too."
	)
	rows.add_child(plain)
	return panel


## A stand-in fighter for the tooltip demo, with a turn's worth of resources so the
## figures read as they would mid-turn rather than as an actor who has spent everything.
func _tooltip_actor() -> Character:
	if _sample_actor != null and is_instance_valid(_sample_actor):
		return _sample_actor
	var stats := load("res://entities/stats/fighter.tres") as CharacterStats
	var data := PartyMemberData.new(&"sample", "Sample", stats)
	_sample_actor = Character.new()
	add_child(_sample_actor)
	_sample_actor.setup(data, Vector2i.ZERO, true)
	_sample_actor.start_turn()
	return _sample_actor


## Every stylebox in the project theme, drawn under its own name. A button's five states
## are otherwise only visible one at a time, under a cursor, which is exactly the
## comparison that matters when one of them is faked.
func _build_theme_board() -> Control:
	var board := Control.new()
	board.set_anchors_preset(Control.PRESET_FULL_RECT)
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.draw.connect(_draw_theme_board.bind(board))
	return board


func _draw_theme_board(canvas: Control) -> void:
	var theme := ThemeDB.get_project_theme()
	if theme == null:
		return
	var font := theme.default_font
	var box_size := Vector2(132, 40)
	var at := Vector2(UiDesign.PANEL_MARGIN, UiDesign.PANEL_MARGIN + UiDesign.FONT_SIZE)
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), UiDesign.INK)
	for type in theme.get_stylebox_type_list():
		for name in theme.get_stylebox_list(type):
			var box := theme.get_stylebox(name, type)
			if box == null:
				continue
			if at.x + box_size.x > canvas.size.x - UiDesign.PANEL_MARGIN:
				at = Vector2(UiDesign.PANEL_MARGIN, at.y + box_size.y + UiDesign.FONT_SIZE * 2)
			canvas.draw_style_box(box, Rect2(at, box_size))
			if font != null:
				canvas.draw_string(
					font, at + Vector2(0, box_size.y + UiDesign.FONT_SIZE), "%s/%s" % [type, name],
					HORIZONTAL_ALIGNMENT_LEFT, box_size.x, UiDesign.FONT_SIZE, UiDesign.TEXT_DIM
				)
			at.x += box_size.x + UiDesign.PAD


func _build_dice_demo() -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var roll_button := Button.new()
	roll_button.text = "Roll"
	roll_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	roll_button.anchor_left = 0.5
	roll_button.anchor_right = 0.5
	roll_button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	roll_button.offset_top = -48
	roll_button.offset_bottom = -16
	root.add_child(roll_button)

	_dice = DiceOverlay.new()
	root.add_child(_dice)
	roll_button.pressed.connect(_roll_dice)
	_roll_dice()
	return root


func _roll_dice() -> void:
	if _dice == null or not is_instance_valid(_dice):
		return
	var ability := load("res://combat/abilities/sword.tres") as AbilityData
	var stats := load("res://entities/stats/fighter.tres") as CharacterStats
	await _dice.play(ability.roll(stats, RandomNumberGenerator.new()))


func _build_sheets_panel() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UiDesign.PAD)

	for sheet in SHEETS:
		var button := Button.new()
		var key: StringName = sheet[&"key"]
		button.text = sheet[&"label"]
		button.pressed.connect(_show_sheet.bind(key))
		var present := _resolve_sheet(sheet) != ""
		_sheet_present[key] = present
		if not present:
			button.disabled = true
			button.tooltip_text = "Not on this branch: %s" % sheet[&"note"]
		box.add_child(button)
		_sheet_buttons[key] = button

	box.add_child(HSeparator.new())

	var regions := CheckButton.new()
	regions.text = "Regions"
	regions.button_pressed = true
	regions.tooltip_text = (
		"Box every region the shipping code cuts out of this sheet. Read live from the "
		+ "project Theme and from TurnOrderBar, so it cannot disagree with what ships."
	)
	regions.toggled.connect(_set_show_regions)
	box.add_child(regions)

	_sheet_note = Label.new()
	_sheet_note.theme_type_variation = &"Figures"
	_sheet_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_sheet_note)

	# The sheet gets numbered badges and the names live here. Eleven names drawn on the
	# art itself overlap into porridge -- the first attempt did exactly that.
	_sheet_legend = Label.new()
	_sheet_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_sheet_legend)

	return box


func _build_sheet_view() -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.visible = false
	root.process_mode = Node.PROCESS_MODE_ALWAYS

	var backdrop := Control.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.draw.connect(_draw_checker.bind(backdrop))
	root.add_child(backdrop)

	_sheet_image = TextureRect.new()
	_sheet_image.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_sheet_image.stretch_mode = TextureRect.STRETCH_KEEP
	_sheet_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sheet_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_sheet_image)

	_sheet_overlay = Control.new()
	_sheet_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet_overlay.draw.connect(_draw_regions.bind(_sheet_overlay))
	root.add_child(_sheet_overlay)

	return root


func _show_sheet(key: StringName) -> void:
	_sheet_key = key
	for sheet in SHEETS:
		if sheet[&"key"] != key:
			continue
		var path := _resolve_sheet(sheet)
		if path == "":
			_sheet_image.texture = null
			_sheet_note.text = "Missing. %s" % sheet[&"note"]
			_sheet_regions = []
			_sheet_legend.text = ""
		else:
			var texture: Texture2D = load(path)
			_sheet_image.texture = texture
			_sheet_regions = _regions_for(texture)
			_sheet_note.text = "%s\n%dx%d, %d region(s) named in code.\n%s" % [
				path.trim_prefix("res://"),
				texture.get_width(),
				texture.get_height(),
				_sheet_regions.size(),
				sheet[&"note"],
			]
			var lines: PackedStringArray = []
			for i in _sheet_regions.size():
				lines.append("%d %s" % [i + 1, _sheet_regions[i][&"label"]])
			_sheet_legend.text = "\n".join(lines)
		break
	for sheet_key in _sheet_buttons:
		(_sheet_buttons[sheet_key] as Button).disabled = (
			sheet_key == key or not _sheet_present.get(sheet_key, false)
		)
	_sheet_overlay.queue_redraw()


func _set_show_regions(on: bool) -> void:
	_show_regions = on
	_sheet_overlay.queue_redraw()


## First path that exists, or "" if none do. `ResourceLoader.exists` rather than
## `FileAccess.file_exists`, because an unimported PNG is on disk but not loadable.
static func _resolve_sheet(sheet: Dictionary) -> String:
	for path in sheet[&"paths"]:
		if ResourceLoader.exists(path):
			return path
	return ""


## Every region the shipping code cuts out of `texture`, deduplicated by rect so the four
## styleboxes that share one piece of art read as one box with the names joined.
##
## Read live rather than listed here: the project Theme is the thing that decides what a
## panel or a button is cut from, and `TurnOrderBar` is the thing that decides where the
## three turn markers are. A list typed into this file would be a fourth opinion.
static func _regions_for(texture: Texture2D) -> Array:
	var by_rect := {}
	var theme := ThemeDB.get_project_theme()
	if theme != null:
		for type in theme.get_stylebox_type_list():
			for name in theme.get_stylebox_list(type):
				var box := theme.get_stylebox(name, type) as StyleBoxTexture
				if box == null or box.texture != texture:
					continue
				var rect: Rect2 = box.region_rect
				var label: String = "%s/%s" % [type, name]
				by_rect[rect] = (
					"%s %s" % [by_rect[rect], label] if by_rect.has(rect) else label
				)
	if TurnOrderBar.SHEET == texture:
		by_rect[TurnOrderBar.DONE_REGION] = "turn done"
		by_rect[TurnOrderBar.CURRENT_REGION] = "turn current"
		by_rect[TurnOrderBar.WAITING_REGION] = "turn waiting"
	var regions: Array = []
	for rect in by_rect:
		regions.append({&"rect": rect, &"label": by_rect[rect]})
	# Reading order, so the badge numbers and the legend beside them are the same from one
	# run to the next. Dictionary order is insertion order and the Theme's is not stable.
	regions.sort_custom(func(a, b):
		var ra: Rect2 = a[&"rect"]
		var rb: Rect2 = b[&"rect"]
		if ra.position.y != rb.position.y:
			return ra.position.y < rb.position.y
		return ra.position.x < rb.position.x
	)
	return regions


func _draw_checker(canvas: Control) -> void:
	var size := canvas.size
	canvas.draw_rect(Rect2(Vector2.ZERO, size), CHECKER_A)
	var columns := int(ceil(size.x / CHECKER_SIZE))
	var rows := int(ceil(size.y / CHECKER_SIZE))
	for y in rows:
		for x in columns:
			if (x + y) % 2 == 0:
				continue
			canvas.draw_rect(
				Rect2(x * CHECKER_SIZE, y * CHECKER_SIZE, CHECKER_SIZE, CHECKER_SIZE),
				CHECKER_B
			)


func _draw_regions(canvas: Control) -> void:
	if not _show_regions:
		return
	var font := ThemeDB.get_project_theme().default_font
	for i in _sheet_regions.size():
		var rect: Rect2 = _sheet_regions[i][&"rect"]
		canvas.draw_rect(rect, UiDesign.ACCENT, false, 1.0)
		if font == null:
			continue
		# A badge, not the name. Names go in the drawer's legend: eleven of them drawn on
		# a 640px sheet overlap each other into an unreadable stripe.
		var badge := str(i + 1)
		var text_size := font.get_string_size(badge, HORIZONTAL_ALIGNMENT_LEFT, -1, UiDesign.FONT_SIZE)
		var at := rect.position + (rect.size - text_size) * 0.5
		at.y += text_size.y * 0.5
		canvas.draw_rect(
			Rect2(at - Vector2(1, text_size.y), text_size + Vector2(2, 1)), UiDesign.INK
		)
		canvas.draw_string(
			font, at, badge, HORIZONTAL_ALIGNMENT_LEFT, -1, UiDesign.FONT_SIZE,
			UiDesign.ACCENT
		)


# -- Readout -------------------------------------------------------------------

func _on_state_changed(_state: int) -> void:
	_refresh()


func _on_combat_ended(won: bool) -> void:
	_trail.text = "Combat ended: %s." % ("won" if won else "lost")
	_refresh()


func _on_turn_started(actor: Node) -> void:
	if actor is Character:
		var who := actor as Character
		_trail.text = "Turn: %s (%s)" % [
			who.data.display_name if who.data != null else "?",
			"party" if who.is_player_side else "enemy",
		]
	_refresh()


func _refresh() -> void:
	var input := _main.get_node_or_null(^"InputController") as InputController
	var context := (
		String(InputController.Context.keys()[input.context]) if input != null else "?"
	)
	_readout.text = "%s  <- %s\ninput: %s%s" % [
		state_name(GameManager.current_state),
		state_name(GameManager.previous_state),
		context,
		"  (tree paused)" if get_tree().paused else "",
	]
	if _state_note != null:
		_state_note.text = STATE_NOTES.get(GameManager.current_state, "")
	for state in _state_buttons:
		var button := _state_buttons[state] as Button
		var here: bool = state == GameManager.current_state
		var hops := route(GameManager.current_state, state)
		button.disabled = _walking or here or hops.is_empty()
		if here:
			button.text = "* %s" % state_name(state).capitalize()
			button.tooltip_text = "Where you are."
		else:
			button.text = state_name(state).capitalize()
			if hops.is_empty():
				button.tooltip_text = "Unreachable from %s." % state_name(
					GameManager.current_state
				)
			elif hops.size() == 1:
				button.tooltip_text = "One hop, legal from here."
			else:
				var names: PackedStringArray = []
				for hop in hops:
					names.append(state_name(hop))
				button.tooltip_text = "%d hops: %s" % [hops.size(), " > ".join(names)]
