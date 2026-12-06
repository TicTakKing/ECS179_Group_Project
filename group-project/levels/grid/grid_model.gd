## The single source of truth for what is on each grid cell: its terrain and who stands on it.
##
## Everything that cares about the map reads this rather than keeping its own copy, which is
## what stops the floor, the pathfinder and the click handler from disagreeing about where a
## wall is. `GridRenderer` draws it, `Pathfinder` routes over it, `CellCursor` resolves
## clicks against it and combat asks it what a splash hits. It knows nothing about any of
## them -- no meshes, no HP, no input -- so any of them can change without touching it.
##
## Cells are `Vector2i` in the same space as `IsoMetrics.cell_to_world`, `Billboard.cell` and
## `DungeonData`. `rect` may start anywhere, negative cells included, so a generator's
## coordinates are used as they come.
class_name GridModel
extends RefCounted

## Footprints for `cells_in_area`.
enum AreaShape {
	DIAMOND,  ## Within `radius` steps (Manhattan distance) -- the usual splash.
	SQUARE,  ## Within `radius` on both axes (Chebyshev distance).
	CROSS,  ## Straight lines out along the four sides, `radius` cells long.
}

## A cell's terrain changed.
signal cell_changed(cell: Vector2i)
## Something arrived on or left this cell.
signal occupancy_changed(cell: Vector2i)

## The four edge-neighbour offsets. Movement is 4-way, matching `Pathfinder`.
const SIDES: Array[Vector2i] = [
	Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0),
]

## The cells this grid covers. Anything outside reads as `TileType.Id.VOID`.
var rect: Rect2i

## One `TileType.Id` per cell, row-major from `rect.position`.
var _terrain: PackedByteArray = PackedByteArray()

## Cell -> the nodes standing on it, and node -> its cell, kept in step. More than one node
## may share a cell: the registry records where things are, it does not enforce the rules
## about where they may be, so it can never disagree with where they actually are.
var _occupants: Dictionary[Vector2i, Array] = {}
var _cell_of: Dictionary[Node, Vector2i] = {}

## The `tree_exiting` hook each occupant was given, kept so it can be taken off again.
var _exit_hooks: Dictionary[Node, Callable] = {}


func _init(area: Rect2i = Rect2i(), fill: TileType.Id = TileType.Id.FLOOR) -> void:
	rect = area
	_terrain.resize(maxi(rect.get_area(), 0))
	_terrain.fill(fill)


# -- terrain -------------------------------------------------------------------------------

func in_bounds(cell: Vector2i) -> bool:
	return rect.has_point(cell)


func terrain_at(cell: Vector2i) -> TileType.Id:
	if not in_bounds(cell):
		return TileType.Id.VOID
	return _terrain[_index(cell)] as TileType.Id


func set_terrain(cell: Vector2i, id: TileType.Id) -> void:
	if not in_bounds(cell):
		push_error("GridModel.set_terrain: %s is outside %s" % [cell, rect])
		return
	var i := _index(cell)
	if _terrain[i] == id:
		return
	_terrain[i] = id
	cell_changed.emit(cell)


func fill_rect(area: Rect2i, id: TileType.Id) -> void:
	var clipped := area.intersection(rect)
	for y: int in range(clipped.position.y, clipped.end.y):
		for x: int in range(clipped.position.x, clipped.end.x):
			set_terrain(Vector2i(x, y), id)


func is_walkable(cell: Vector2i) -> bool:
	return TileType.is_walkable(terrain_at(cell))


func height_at(cell: Vector2i) -> int:
	return TileType.height(terrain_at(cell))


## Encodes `rect` as an R8 occlusion mask for shader raymarching (`255` where terrain blocks
## light, `0` for floor/void). Returns a 1x1 zero image when `rect` has no area.
func build_occluder_image() -> Image:
	if not rect.has_area():
		var empty := Image.create(1, 1, false, Image.FORMAT_R8)
		empty.set_pixel(0, 0, Color(0.0, 0.0, 0.0, 1.0))
		return empty
	var data := PackedByteArray()
	data.resize(rect.size.x * rect.size.y)
	var idx: int = 0
	for y: int in range(rect.position.y, rect.end.y):
		for x: int in range(rect.position.x, rect.end.x):
			var terrain := terrain_at(Vector2i(x, y))
			var blocks: bool = (
				terrain == TileType.Id.WALL
				or (not TileType.is_walkable(terrain) and TileType.height(terrain) > 0)
			)
			data[idx] = 255 if blocks else 0
			idx += 1
	return Image.create_from_data(rect.size.x, rect.size.y, false, Image.FORMAT_R8, data)


## The in-bounds edge neighbours of `cell`, walkable or not.
func neighbors(cell: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for side: Vector2i in SIDES:
		if in_bounds(cell + side):
			out.append(cell + side)
	return out


func _index(cell: Vector2i) -> int:
	var local := cell - rect.position
	return local.y * rect.size.x + local.x


# -- occupants -----------------------------------------------------------------------------

## Records `node` as standing on `to`, moving it off wherever it stood before. A node that
## leaves the scene tree drops off the grid by itself, so a freed character cannot linger as
## a ghost occupant.
func move_occupant(node: Node, to: Vector2i) -> void:
	if _cell_of.has(node):
		var from: Vector2i = _cell_of[node]
		if from == to:
			return
		_detach(node, from)
	else:
		var hook := func() -> void: remove_occupant(node)
		_exit_hooks[node] = hook
		node.tree_exiting.connect(hook)

	_cell_of[node] = to
	if not _occupants.has(to):
		_occupants[to] = []
	_occupants[to].append(node)
	occupancy_changed.emit(to)


func remove_occupant(node: Node) -> void:
	if not _cell_of.has(node):
		return
	var hook: Callable = _exit_hooks[node]
	if is_instance_valid(node) and node.tree_exiting.is_connected(hook):
		node.tree_exiting.disconnect(hook)
	_exit_hooks.erase(node)
	var from: Vector2i = _cell_of[node]
	_cell_of.erase(node)
	_detach(node, from)


## Drops every occupant. For when this grid is being replaced by another.
func clear_occupants() -> void:
	for node: Node in _cell_of.keys():
		remove_occupant(node)


func occupants_at(cell: Vector2i) -> Array[Node]:
	var out: Array[Node] = []
	out.assign(_occupants.get(cell, []))
	return out


## The first node on `cell`, or null. Most cells hold at most one.
func occupant_at(cell: Vector2i) -> Node:
	var here: Array = _occupants.get(cell, [])
	return here[0] if not here.is_empty() else null


func is_occupied(cell: Vector2i) -> bool:
	return _occupants.has(cell)


func occupied_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.assign(_occupants.keys())
	return out


func has_occupant(node: Node) -> bool:
	return _cell_of.has(node)


func cell_of(node: Node) -> Vector2i:
	return _cell_of.get(node, Vector2i.ZERO)


func _detach(node: Node, from: Vector2i) -> void:
	var here: Array = _occupants.get(from, [])
	here.erase(node)
	if here.is_empty():
		_occupants.erase(from)
	occupancy_changed.emit(from)


# -- queries -------------------------------------------------------------------------------

## The in-bounds cells around `center` covered by `shape` -- what a splash, an aura or a
## move range touches. Pure geometry: whether walls block it, and what it does to whoever
## stands there, is the caller's decision.
func cells_in_area(center: Vector2i, radius: int, shape: AreaShape = AreaShape.DIAMOND) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var covered: bool
			match shape:
				AreaShape.DIAMOND:
					covered = absi(dx) + absi(dy) <= radius
				AreaShape.SQUARE:
					covered = true
				AreaShape.CROSS:
					covered = dx == 0 or dy == 0
			var cell := center + Vector2i(dx, dy)
			if covered and in_bounds(cell):
				out.append(cell)
	return out


## Everyone standing on any of `cells`, each once.
func occupants_in(cells: Array[Vector2i]) -> Array[Node]:
	var out: Array[Node] = []
	for cell: Vector2i in cells:
		for node: Node in _occupants.get(cell, []):
			if not out.has(node):
				out.append(node)
	return out


## Everything a click or a tooltip wants to know about one cell.
func describe(cell: Vector2i) -> Dictionary:
	var terrain := terrain_at(cell)
	return {
		"cell": cell,
		"in_bounds": in_bounds(cell),
		"terrain": TileType.name_of(terrain),
		"walkable": TileType.is_walkable(terrain),
		"occupants": occupants_at(cell),
	}


# -- generation hand-off -------------------------------------------------------------------

## Builds a grid from the generator's output. This is the one place generation and the grid
## meet: the generator only has to fill `DungeonData`, and nothing else in the grid knows how
## the layout was made.
##
## Walkable cells become floor. Any other cell touching one, diagonals included, becomes
## wall, so every room is closed in; everything beyond that is void. The grid is the
## walkable cells' bounding box plus that one-cell wall ring.
##
## Spawns, encounters and rooms stay on `DungeonData` for whoever needs them -- the grid
## only describes the terrain.
static func from_dungeon_data(data: DungeonData) -> GridModel:
	if data == null or data.walkable_cells.is_empty():
		push_warning("GridModel.from_dungeon_data: no walkable cells, so the grid is empty")
		return GridModel.new(Rect2i(), TileType.Id.VOID)

	var low: Vector2i = data.walkable_cells[0]
	var high: Vector2i = low
	for cell: Vector2i in data.walkable_cells:
		low = low.min(cell)
		high = high.max(cell)
	var grid := GridModel.new(Rect2i(low - Vector2i.ONE, high - low + Vector2i(3, 3)), TileType.Id.VOID)

	for cell: Vector2i in data.walkable_cells:
		grid.set_terrain(cell, TileType.Id.FLOOR)
	for cell: Vector2i in data.walkable_cells:
		for dy: int in range(-1, 2):
			for dx: int in range(-1, 2):
				var around := cell + Vector2i(dx, dy)
				if grid.terrain_at(around) == TileType.Id.VOID:
					grid.set_terrain(around, TileType.Id.WALL)
	return grid
