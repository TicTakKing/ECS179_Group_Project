extends Node
## Grid pathfinding service: 4-way shortest paths over the world's `GridModel`, via
## `AStarGrid2D`.
##
## Callers -- MoveCommand, AIPort, exploration click-to-move -- only ever see this interface,
## so the backing can change (Dominic's `PathGrid`, weighted terrain, diagonals) without
## touching them. The grid arrives on `EventBus.grid_ready`, and terrain changes are picked
## up from the model's `cell_changed`.
##
## Until a grid has been handed over it routes over open floor -- every cell walkable, a
## straight line one cell per step -- because some callers (headless tests, combat without
## a battle grid) run with no world loaded. Every step is in the path, because
## `MoveCommand` charges the move budget per step.

var _grid: GridModel = null
var _astar := AStarGrid2D.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.grid_ready.connect(set_grid)


## The grid paths are routed over. Null puts the open-floor fallback back.
func set_grid(grid: GridModel) -> void:
	if _grid != null and _grid.cell_changed.is_connected(_on_cell_changed):
		_grid.cell_changed.disconnect(_on_cell_changed)
	_grid = grid
	if _grid == null or not _grid.rect.has_area():
		return

	_astar.region = _grid.rect
	_astar.cell_size = Vector2.ONE
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.update()
	for y: int in range(_grid.rect.position.y, _grid.rect.end.y):
		for x: int in range(_grid.rect.position.x, _grid.rect.end.x):
			var cell := Vector2i(x, y)
			_astar.set_point_solid(cell, not _grid.is_walkable(cell))
	_grid.cell_changed.connect(_on_cell_changed)


func get_grid() -> GridModel:
	return _grid


## Route from `from` to `to`, both ends included, or an empty array when there is none.
##
## Other occupants block the way, and so does every cell keyed in `blocked`. Neither
## blocks the two ends: the mover stands on `from`, and `to` may be someone to walk up to
## and attack. Whether ending on an occupied cell is allowed is the caller's rule.
func find_path(from: Vector2i, to: Vector2i, blocked: Dictionary = {}) -> Array[Vector2i]:
	if from == to:
		return [from] as Array[Vector2i]
	if not _has_grid():
		return _straight_path(from, to)
	if not _grid.in_bounds(from) or not _grid.in_bounds(to) or not _grid.is_walkable(to):
		return [] as Array[Vector2i]

	# Blockers are made solid for this one query and put back afterwards, rather than kept
	# solid, because occupants move between every call.
	var added: Array[Vector2i] = []
	for cell: Variant in blocked.keys():
		if cell is Vector2i:
			_block(cell, from, to, added)
	for cell: Vector2i in _grid.occupied_cells():
		_block(cell, from, to, added)

	var path: Array[Vector2i] = _astar.get_id_path(from, to)

	for cell: Vector2i in added:
		_astar.set_point_solid(cell, false)
	return path


## Every cell a mover on `from` can reach in at most `max_steps` steps, mapped to the steps it
## takes, `from` itself included at 0. Walls, other occupants and cells keyed in `blocked`
## are neither entered nor passed through, so these are exactly the cells a move could end
## on -- the move-range highlight combat UI shows. With no grid it is the open diamond.
func reachable(from: Vector2i, max_steps: int, blocked: Dictionary = {}) -> Dictionary[Vector2i, int]:
	var steps: Dictionary[Vector2i, int] = {}
	steps[from] = 0
	var frontier: Array[Vector2i] = [from]
	for step: int in range(1, max_steps + 1):
		var next: Array[Vector2i] = []
		for cell: Vector2i in frontier:
			for side: Vector2i in neighbors(cell):
				if steps.has(side) or not is_walkable(side) or blocked.has(side):
					continue
				if _has_grid() and _grid.is_occupied(side):
					continue
				steps[side] = step
				next.append(side)
		frontier = next
	return steps


func is_walkable(cell: Vector2i) -> bool:
	return not _has_grid() or _grid.is_walkable(cell)


func distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func neighbors(cell: Vector2i) -> Array[Vector2i]:
	if _has_grid():
		return _grid.neighbors(cell)
	return [
		cell + Vector2i.UP,
		cell + Vector2i.DOWN,
		cell + Vector2i.LEFT,
		cell + Vector2i.RIGHT,
	] as Array[Vector2i]


func _has_grid() -> bool:
	return _grid != null and _grid.rect.has_area()


## Open-floor fallback: x first, then y, one cell per step.
func _straight_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [from]
	var cell := from
	while cell != to:
		var d := to - cell
		cell += Vector2i(signi(d.x), 0) if d.x != 0 else Vector2i(0, signi(d.y))
		path.append(cell)
	return path


func _block(cell: Vector2i, from: Vector2i, to: Vector2i, added: Array[Vector2i]) -> void:
	if cell == from or cell == to or not _grid.in_bounds(cell) or _astar.is_point_solid(cell):
		return
	_astar.set_point_solid(cell, true)
	added.append(cell)


func _on_cell_changed(cell: Vector2i) -> void:
	_astar.set_point_solid(cell, not _grid.is_walkable(cell))
