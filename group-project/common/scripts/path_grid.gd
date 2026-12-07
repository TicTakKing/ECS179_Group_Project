class_name PathGrid
extends RefCounted
## Walkable cells with 4-way movement and distance in grid steps, shared by combat, the AI and exploration
## Combat caps reachable() at a unit's move range, exploration walks path() with no limit

const DIRECTIONS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

var _walkable: Dictionary[Vector2i, bool] = {}


func _init(walkable_cells: Array[Vector2i]) -> void:
	for cell in walkable_cells:
		_walkable[cell] = true


## Rectangle with every cell walkable except walls, for tests and hand-made rooms
static func from_size(width: int, height: int, walls: Array[Vector2i] = []) -> PathGrid:
	var cells: Array[Vector2i] = []
	for x in width:
		for y in height:
			var cell := Vector2i(x, y)
			if not walls.has(cell):
				cells.append(cell)
	return PathGrid.new(cells)


## Grid steps between two cells ignoring walls, which is how ability range is measured
static func distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func is_walkable(cell: Vector2i) -> bool:
	return _walkable.has(cell)


## Whether the straight line between the two cell centres crosses no unwalkable cell, units never blocking it
## A line through a corner gets past one wall there but not two, and it reads the same from either end
func has_clear_line(from: Vector2i, to: Vector2i) -> bool:
	var steps := Vector2i(absi(to.x - from.x), absi(to.y - from.y))
	var dir := Vector2i(signi(to.x - from.x), signi(to.y - from.y))
	var cell := from
	var taken := Vector2i.ZERO
	# Visits every cell whose inside the line crosses, in order, so no wall is skipped
	while taken != steps:
		# Which edge the line crosses next, the column's or the row's, in whole numbers so a corner is exact
		var side := (1 + 2 * taken.x) * steps.y - (1 + 2 * taken.y) * steps.x
		if side == 0:
			# Exactly through a corner, touching the two cells beside it only at that point
			if not is_walkable(cell + Vector2i(dir.x, 0)) and not is_walkable(cell + Vector2i(0, dir.y)):
				return false
			cell += dir
			taken += Vector2i.ONE
		elif side < 0:
			cell.x += dir.x
			taken.x += 1
		else:
			cell.y += dir.y
			taken.y += 1
		if cell != to and not is_walkable(cell):
			return false
	return true


## Steps to every cell reachable from from within max_steps, from itself included at 0
## Blocked cells can't be entered or passed through
func reachable(from: Vector2i, max_steps: int, blocked: Dictionary[Vector2i, bool]) -> Dictionary[Vector2i, int]:
	var sources: Array[Vector2i] = [from]
	var parents: Dictionary[Vector2i, Vector2i] = {}
	return _flood(sources, max_steps, blocked, parents)


## Steps from the nearest source to every cell it can walk to
## Sources count as 0 even when blocked, so occupied cells like enemy positions work
func steps_from(sources: Array[Vector2i], blocked: Dictionary[Vector2i, bool]) -> Dictionary[Vector2i, int]:
	var parents: Dictionary[Vector2i, Vector2i] = {}
	return _flood(sources, -1, blocked, parents)


## Shortest walkable route with both ends included, empty when to can't be reached
func path(from: Vector2i, to: Vector2i, blocked: Dictionary[Vector2i, bool],
		max_steps: int = -1) -> Array[Vector2i]:
	var sources: Array[Vector2i] = [from]
	var parents: Dictionary[Vector2i, Vector2i] = {}
	var route: Array[Vector2i] = []
	if not _flood(sources, max_steps, blocked, parents).has(to):
		return route
	route.append(to)
	while route[-1] != from:
		route.append(parents[route[-1]])
	route.reverse()
	return route


## Breadth-first flood filling parents with each cell's previous step, max_steps < 0 for no limit
func _flood(
	sources: Array[Vector2i],
	max_steps: int,
	blocked: Dictionary[Vector2i, bool],
	parents: Dictionary[Vector2i, Vector2i],
) -> Dictionary[Vector2i, int]:
	# BFS instead of AStarGrid2D because move range needs every cell within N steps, not one route
	var steps: Dictionary[Vector2i, int] = {}
	var frontier: Array[Vector2i] = []
	for source in sources:
		steps[source] = 0
		frontier.append(source)
	var next_index := 0
	while next_index < frontier.size():
		var cell := frontier[next_index]
		next_index += 1
		if max_steps >= 0 and steps[cell] >= max_steps:
			continue
		for direction in DIRECTIONS:
			var neighbor := cell + direction
			if steps.has(neighbor) or not _walkable.has(neighbor) or blocked.has(neighbor):
				continue
			steps[neighbor] = steps[cell] + 1
			parents[neighbor] = cell
			frontier.append(neighbor)
	return steps
