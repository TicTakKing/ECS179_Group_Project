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

## The sheets, in the order the drawer lists them. `paths` is tried in order: vijit's
## `ui/assets/` copies land with PR #33, and until then the combat sheet is the one under
## `common/assets/ui/`. Both are checked every run rather than one being assumed, so this
## keeps working across that merge without an edit.
const SHEETS := [
	{
		&"key": &"combat",
		&"label": "Combat",
		&"paths": [
			"res://ui/assets/combat_sheet.png",
			"res://common/assets/ui/combat_ui.png",
		],
		&"note": "Shipping. Theme styleboxes and the turn markers are cut from here.",
	},
	{
		&"key": &"dialogue",
		&"label": "Dialogue",
		&"paths": ["res://ui/assets/dialogue_sheet.png"],
		&"note": "vijit's dialogue box (PR #33). Nothing on this branch names a region in it.",
	},
	{
		&"key": &"pause",
		&"label": "Pause",
		&"paths": ["res://ui/assets/pause_sheet.png"],
		&"note": "vijit's pause party screen (PR #33). Nothing on this branch names a region in it.",
	},
]

## Drawn behind a sheet so its transparency reads as transparent rather than as black art.
const CHECKER_SIZE := 8
const CHECKER_A := Color(0.14, 0.15, 0.18)
const CHECKER_B := Color(0.10, 0.11, 0.14)

enum Mode { STATES, SHEETS }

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
var _mode_states: Button = null
var _mode_sheets: Button = null
var _mode: Mode = Mode.STATES

var _state_buttons: Dictionary = {}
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
	_mode_states = Button.new()
	_mode_states.text = "States"
	_mode_states.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_states.pressed.connect(_set_mode.bind(Mode.STATES))
	modes.add_child(_mode_states)
	_mode_sheets = Button.new()
	_mode_sheets.text = "Sheets"
	_mode_sheets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_sheets.pressed.connect(_set_mode.bind(Mode.SHEETS))
	modes.add_child(_mode_sheets)

	_states_panel = _build_states_panel()
	_body.add_child(_states_panel)
	_sheets_panel = _build_sheets_panel()
	_body.add_child(_sheets_panel)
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
	_sheet_view.visible = mode == Mode.SHEETS
	_mode_states.disabled = mode == Mode.STATES
	_mode_sheets.disabled = mode == Mode.SHEETS


# -- States --------------------------------------------------------------------

func _build_states_panel() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UiDesign.PAD)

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

	var drive := CheckButton.new()
	drive.text = "Player turns"
	drive.button_pressed = true
	drive.tooltip_text = (
		"On: the HUD takes the party's turns off the AI and a player turn waits, which is "
		+ "what holds the combat panels still to be looked at. Combat has no camera yet, "
		+ "so the only move available on that turn is ending it. Off: the AI plays both "
		+ "sides and the fight runs itself."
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
	_walk(hops)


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


func _set_drive_player_turns(on: bool) -> void:
	if _hud == null:
		return
	_hud.drive_player_turns = on
	var combat := _main.get_node_or_null(^"Combat")
	if combat != null:
		combat.auto_play_party = not on
	_refresh()


# -- Sheets --------------------------------------------------------------------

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
