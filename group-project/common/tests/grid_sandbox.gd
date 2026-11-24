## Interactive sandbox for the grid (`levels/grid/`): poke at the real world grid with the
## mouse and watch what the model, the pathfinder and the click pipe make of it.
##
## Run it from the project root, or open the scene and press F6:
##     godot --path . common/tests/grid_sandbox.tscn
##
## It is built from the real pieces, not copies: `world.tscn` (renderer, `TileController`,
## `CellCursor`, camera, archers), a real `InputController` bound the way `Main` binds it,
## and a `GridOverlay` for the highlights. Hover and clicks arrive on
## `EventBus.cell_hovered` / `cell_clicked`, the same pipe the game listens to.
##
## The hotkeys below are a debug tool's own, read straight off the keyboard like
## `free_look.gd` and `debug_harness.gd`, so they stay out of the project's input actions.
## Nothing in the game should copy that.
##
##   1 / 2 / 3   mode: Move, Paint, Area
##   Click       Move: select a character, then click a blue cell to walk there
##               Paint: toggle floor / wall      Area: list who the shape hits
##   [ / ]       move budget (Move) or radius (Area)
##   F           cycle area shape: diamond, square, cross
##   G / R       load a sample generated dungeon / reset to the placeholder layout
##   P           print the grid as ASCII to Output
##   H           hide / show the readout     Right-click deselect     Esc quit
extends Node

const WORLD_SCENE := preload("res://levels/world.tscn")

enum Mode { MOVE, PAINT, AREA }

const MODE_NAMES: Dictionary = {Mode.MOVE: "Move", Mode.PAINT: "Paint", Mode.AREA: "Area"}
const SHAPE_NAMES: Dictionary = {
	GridModel.AreaShape.DIAMOND: "diamond",
	GridModel.AreaShape.SQUARE: "square",
	GridModel.AreaShape.CROSS: "cross",
}

const COLOR_REACH := Color(0.25, 0.55, 1.0, 0.35)
const COLOR_PATH := Color(0.3, 1.0, 0.4, 0.55)
const COLOR_PATH_FAR := Color(1.0, 0.3, 0.25, 0.55)
const COLOR_AREA := Color(1.0, 0.6, 0.15, 0.45)
const COLOR_SELECTED := Color(1.0, 0.9, 0.2, 0.6)
const COLOR_HOVER := Color(1.0, 1.0, 1.0, 0.3)

const MAX_BUDGET := 12
const MAX_RADIUS := 5

const HELP := "1/2/3 mode  click  [ ] budget/radius  F shape  G dungeon  R reset  P print  H hide  RMB deselect  Esc quit"

var _world: Node3D
var _tiles: TileController
var _overlay: GridOverlay
var _input: InputController
var _hud: Label
var _hud_panel: PanelContainer

var _mode: Mode = Mode.MOVE
## The world character being moved, or null.
var _selected: Billboard = null
## The hovered cell, or null when the cursor is off the grid.
var _hover: Variant = null
var _budget: int = 4
var _radius: int = 1
var _shape: GridModel.AreaShape = GridModel.AreaShape.DIAMOND
## Cells the selected character can reach, mapped to steps. Recomputed on every refresh.
var _reach: Dictionary[Vector2i, int] = {}
## The last thing a click or a key did, shown at the bottom of the HUD.
var _message: String = "Click a character to select it."


func _ready() -> void:
	_world = WORLD_SCENE.instantiate()
	add_child(_world)
	_tiles = _world.get_node("TileController")

	_overlay = GridOverlay.new()
	_overlay.name = "GridOverlay"
	_world.add_child(_overlay)
	_overlay.model = _tiles.model

	_input = InputController.new()
	_input.name = "InputController"
	add_child(_input)
	(_world.get_node("CellCursor") as CellCursor).bind_input(_input)

	# TileController announced its first grid while the world entered the tree, before
	# these were connected, which is why the overlay was handed the model above.
	EventBus.grid_ready.connect(_on_grid_ready)
	EventBus.cell_hovered.connect(_on_cell_hovered)
	EventBus.cell_hover_cleared.connect(_on_hover_cleared)
	EventBus.cell_clicked.connect(_on_cell_clicked)
	_input.cancel_pressed.connect(deselect)
	# Nothing here owns a pause menu, so the pause key quits instead.
	_input.pause_pressed.connect(get_tree().quit)

	_build_hud()
	refresh()
	print("grid sandbox: " + HELP)


func grid() -> GridModel:
	return _tiles.model


# -- input ---------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.physical_keycode:
		KEY_1:
			set_mode(Mode.MOVE)
		KEY_2:
			set_mode(Mode.PAINT)
		KEY_3:
			set_mode(Mode.AREA)
		KEY_BRACKETLEFT:
			_adjust(-1)
		KEY_BRACKETRIGHT:
			_adjust(1)
		KEY_F:
			_shape = ((_shape + 1) % SHAPE_NAMES.size()) as GridModel.AreaShape
			_message = "Area shape: %s." % SHAPE_NAMES[_shape]
		KEY_G:
			load_sample_dungeon()
		KEY_R:
			reset_layout()
		KEY_P:
			print(ascii_map())
			_message = "Printed the grid to Output."
		KEY_H:
			_hud_panel.visible = not _hud_panel.visible
		_:
			return
	get_viewport().set_input_as_handled()
	refresh()


func set_mode(mode: Mode) -> void:
	_mode = mode
	_message = "%s mode." % MODE_NAMES[mode]
	refresh()


func _adjust(delta: int) -> void:
	if _mode == Mode.AREA:
		_radius = clampi(_radius + delta, 0, MAX_RADIUS)
		_message = "Radius %d." % _radius
	else:
		_budget = clampi(_budget + delta, 1, MAX_BUDGET)
		_message = "Move budget %d." % _budget


func _on_cell_hovered(cell: Vector2i, _info: Dictionary) -> void:
	hover(cell)


func _on_hover_cleared() -> void:
	_hover = null
	refresh()


func _on_cell_clicked(cell: Vector2i, info: Dictionary) -> void:
	match _mode:
		Mode.MOVE:
			_click_move(cell, info)
		Mode.PAINT:
			_click_paint(cell, info)
		Mode.AREA:
			_click_area(cell)
	refresh()


func _on_grid_ready(next: GridModel) -> void:
	_overlay.model = next
	refresh()


# -- actions (public, so a script can drive the sandbox) -----------------------------------

func hover(cell: Vector2i) -> void:
	_hover = cell
	refresh()


func select(character: Billboard) -> void:
	_selected = character
	_message = "Selected %s. Blue cells are within %d steps." % [character.name, _budget]
	refresh()


func deselect() -> void:
	if _selected == null:
		return
	_selected = null
	_message = "Deselected."
	refresh()


func load_sample_dungeon() -> void:
	GameManager.load_dungeon(sample_dungeon())
	_message = "Loaded the sample dungeon through GameManager.load_dungeon."
	# Loading a dungeon does not move anyone: placing characters is the spawn logic's job,
	# which does not exist yet. Say so rather than leave someone hidden inside a wall.
	var stranded: Array[Node] = []
	for character: Node in _world.get_node("Characters").get_children():
		if "cell" in character and not grid().is_walkable(character.cell):
			stranded.append(character)
	if not stranded.is_empty():
		_message += " Off the floor: %s." % _names(stranded)


func reset_layout() -> void:
	GameManager.current_dungeon = null
	_tiles.set_model(TileController.placeholder_layout())
	_message = "Reset to the placeholder layout."


func _click_move(cell: Vector2i, info: Dictionary) -> void:
	var occupants: Array = info["occupants"]
	if not occupants.is_empty():
		if occupants[0] is Billboard:
			select(occupants[0])
		else:
			_message = "%s is not a world character." % (occupants[0] as Node).name
		return
	if _selected == null:
		_message = "Nobody on %s. Click a character first." % cell
		return
	if not _reach.has(cell):
		_message = "%s is out of reach or blocked." % cell
		return
	var steps: int = _reach[cell]
	_selected.cell = cell  # the cell setter keeps the grid's occupant registry in step
	_message = "%s walked %d step%s to %s." % [_selected.name, steps, "" if steps == 1 else "s", cell]


func _click_paint(cell: Vector2i, info: Dictionary) -> void:
	if not (info["occupants"] as Array).is_empty():
		_message = "Someone is standing on %s. Not painting under them." % cell
		return
	var next := TileType.Id.WALL if grid().terrain_at(cell) == TileType.Id.FLOOR else TileType.Id.FLOOR
	grid().set_terrain(cell, next)
	_message = "%s is now %s." % [cell, TileType.name_of(next)]


func _click_area(cell: Vector2i) -> void:
	var hit := grid().occupants_in(grid().cells_in_area(cell, _radius, _shape))
	_message = "%s r%d at %s hits: %s" % [SHAPE_NAMES[_shape], _radius, cell, _names(hit)]


# -- view ----------------------------------------------------------------------------------

func refresh() -> void:
	if _selected != null and not is_instance_valid(_selected):
		_selected = null
	_reach = {}
	_overlay.clear_all()

	if _mode == Mode.MOVE and _selected != null:
		_reach = Pathfinder.reachable(_selected.cell, _budget)
		var reach_cells: Array[Vector2i] = []
		reach_cells.assign(_reach.keys())
		_overlay.show_cells(&"reach", reach_cells, COLOR_REACH)
		if _hover != null and _hover != _selected.cell:
			var path := Pathfinder.find_path(_selected.cell, _hover)
			if not path.is_empty():
				path.remove_at(0)
				_overlay.show_cells(&"path", path, COLOR_PATH if _reach.has(_hover) else COLOR_PATH_FAR)
		_overlay.show_cells(&"selected", [_selected.cell] as Array[Vector2i], COLOR_SELECTED)

	if _mode == Mode.AREA and _hover != null:
		_overlay.show_cells(&"area", grid().cells_in_area(_hover, _radius, _shape), COLOR_AREA)

	if _hover != null:
		_overlay.show_cells(&"hover", [_hover] as Array[Vector2i], COLOR_HOVER)

	_hud.text = _hud_text()


func _hud_text() -> String:
	var g := grid()
	var lines: PackedStringArray = []
	lines.append("GRID SANDBOX  %s mode  |  grid %s from %s" % [
		MODE_NAMES[_mode], g.rect, "sample dungeon" if GameManager.current_dungeon != null else "placeholder",
	])

	if _hover == null:
		lines.append("hover: off the grid")
	else:
		var info := g.describe(_hover)
		lines.append("hover %s: %s%s | occupants: %s" % [
			_hover, info["terrain"], "" if info["walkable"] else " (blocked)", _names(info["occupants"]),
		])

	match _mode:
		Mode.MOVE:
			if _selected == null:
				lines.append("budget %d | no one selected" % _budget)
			else:
				var route := ""
				if _hover != null and _hover != _selected.cell:
					var path := Pathfinder.find_path(_selected.cell, _hover)
					if path.is_empty():
						route = " | no route to %s" % _hover
					else:
						var steps := path.size() - 1
						route = " | route to %s: %d step%s%s" % [
							_hover, steps, "" if steps == 1 else "s", "" if _reach.has(_hover) else " (out of reach)",
						]
				lines.append("budget %d | %s at %s, %d cells reachable%s" % [
					_budget, _selected.name, _selected.cell, _reach.size(), route,
				])
		Mode.PAINT:
			lines.append("click toggles floor / wall; the renderer and pathfinder follow live")
		Mode.AREA:
			var hits := "-"
			if _hover != null:
				hits = _names(g.occupants_in(g.cells_in_area(_hover, _radius, _shape)))
			lines.append("%s radius %d | hits: %s" % [SHAPE_NAMES[_shape], _radius, hits])

	lines.append(_message)
	lines.append(HELP)
	return "\n".join(lines)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	# The view is 640x480 artwork pixels scaled up, so small type is still readable.
	_hud_panel = PanelContainer.new()
	_hud_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_panel.position = Vector2(4, 4)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.55)
	style.set_content_margin_all(3)
	_hud_panel.add_theme_stylebox_override(&"panel", style)
	layer.add_child(_hud_panel)
	_hud = Label.new()
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_theme_font_size_override(&"font_size", 7)
	_hud.add_theme_constant_override(&"line_spacing", 0)
	_hud_panel.add_child(_hud)


static func _names(nodes: Array) -> String:
	if nodes.is_empty():
		return "none"
	var names: PackedStringArray = []
	for node: Node in nodes:
		names.append(node.name)
	return ", ".join(names)


# -- generation and dumping ----------------------------------------------------------------

## Two rooms joined by a corridor, laid out so the world's three characters all stand on
## floor: the left room holds (7, 9), the corridor (10, 7) and the right room (14, 4).
static func sample_dungeon() -> DungeonData:
	var data := DungeonData.new()
	data.seed_value = 179
	var cells: Array[Vector2i] = []
	for area: Rect2i in [Rect2i(2, 7, 7, 5), Rect2i(9, 7, 2, 1), Rect2i(11, 2, 7, 7)]:
		for y: int in range(area.position.y, area.end.y):
			for x: int in range(area.position.x, area.end.x):
				cells.append(Vector2i(x, y))
	data.walkable_cells = cells
	return data


## The grid as text: `#` wall, `.` floor, a blank for void, and an occupant's first letter
## over its cell. Handy for pasting a layout into a test.
func ascii_map() -> String:
	var g := grid()
	var rows: PackedStringArray = ["grid %s" % g.rect]
	for y: int in range(g.rect.position.y, g.rect.end.y):
		var row := ""
		for x: int in range(g.rect.position.x, g.rect.end.x):
			var cell := Vector2i(x, y)
			var here := g.occupant_at(cell)
			if here != null:
				row += String(here.name).left(1)
			else:
				match g.terrain_at(cell):
					TileType.Id.WALL:
						row += "#"
					TileType.Id.FLOOR:
						row += "."
					_:
						row += " "
		rows.append(row)
	return "\n".join(rows)
