extends Node
## Grid pathfinding service: 4-way shortest paths over the world's `GridModel`, routed by
## Dominic's `PathGrid` so combat, the AI and exploration share one algorithm.
##
## Callers -- MoveCommand, AIPort, exploration click-to-move -- only ever see this interface,
## so the backing can change (weighted terrain, diagonals) without touching them. The grid
## arrives on `EventBus.grid_ready`. The `PathGrid` is derived from the model's walkable
## cells and rebuilt on the next query after any `cell_changed`, so it never goes stale.
##
## Until a grid has been handed over it routes over open floor -- every cell walkable, a
## straight line one cell per step -- because some callers (headless tests, combat without
## a battle grid) run with no world loaded. Every step is in the path, because
## `MoveCommand` charges the move budget per step.

var _grid: GridModel = null
## Walkability derived from `_grid`; null means rebuild it on the next query.
var _paths: PathGrid = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.grid_ready.connect(set_grid)


## The grid paths are routed over. Null puts the open-floor fallback back.
func set_grid(grid: GridModel) -> void:
	if _grid != null and _grid.cell_changed.is_connected(_on_cell_changed):
		_grid.cell_changed.disconnect(_on_cell_changed)
	_grid = grid
	_paths = null
	if _grid != null:
		_grid.cell_changed.connect(_on_cell_changed)


func get_grid() -> GridModel:
	return _grid


## Route from `from` to `to`, both ends included, or an empty array when there is none.
##
## Other occupants block the way unless their cells are in `passable_occupants`, and so
## does every cell keyed in `blocked`. Neither
## blocks the two ends: the mover stands on `from`, and `to` may be someone to walk up to
## and attack. Whether ending on an occupied cell is allowed is the caller's rule.
func find_path(from: Vector2i, to: Vector2i, blocked: Dictionary[Vector2i, bool] = {},
		passable_occupants: Dictionary[Vector2i, bool] = {}, max_steps: int = -1) -> Array[Vector2i]:
	if max_steps >= 0 and distance(from, to) > max_steps:
		return [] as Array[Vector2i]
	if from == to:
		return [from] as Array[Vector2i]
	if not _has_grid():
		return _straight_path(from, to)
	if not _grid.in_bounds(from) or not _grid.in_bounds(to):
		return [] as Array[Vector2i]
	return _path_grid().path(from, to, _blockers(from, to, blocked, passable_occupants), max_steps)


## Every cell reachable from `from` within `max_steps`, mapped to its step count, `from` included at 0.
## Occupants and `blocked` can't be entered or passed through. This is the combat UI's move highlight.
func reachable(from: Vector2i, max_steps: int, blocked: Dictionary[Vector2i, bool] = {}) -> Dictionary[Vector2i, int]:
	var stops: Dictionary[Vector2i, bool] = blocked.duplicate()
	if _has_grid():
		for cell: Vector2i in _grid.occupied_cells():
			stops[cell] = true
		stops.erase(from)
		return _path_grid().reachable(from, max_steps, stops)
	# Open floor: every cell within range is walkable.
	var cells: Array[Vector2i] = []
	for dy: int in range(-max_steps, max_steps + 1):
		for dx: int in range(-max_steps, max_steps + 1):
			if absi(dx) + absi(dy) <= max_steps:
				cells.append(from + Vector2i(dx, dy))
	stops.erase(from)
	return PathGrid.new(cells).reachable(from, max_steps, stops)


func is_walkable(cell: Vector2i) -> bool:
	return not _has_grid() or _grid.is_walkable(cell)


## Whether walls leave the line between two cells open, the sight rule for abilities that need a clear line
## Always open with no grid, like the open-floor fallback
func has_clear_line(from: Vector2i, to: Vector2i) -> bool:
	return not _has_grid() or _path_grid().has_clear_line(from, to)


func distance(a: Vector2i, b: Vector2i) -> int:
	return PathGrid.distance(a, b)


func _has_grid() -> bool:
	return _grid != null and _grid.rect.has_area()


func _path_grid() -> PathGrid:
	if _paths == null:
		var cells: Array[Vector2i] = []
		for y: int in range(_grid.rect.position.y, _grid.rect.end.y):
			for x: int in range(_grid.rect.position.x, _grid.rect.end.x):
				var cell := Vector2i(x, y)
				if _grid.is_walkable(cell):
					cells.append(cell)
		_paths = PathGrid.new(cells)
	return _paths


## `blocked` plus every occupied cell, leaving both ends open.
func _blockers(from: Vector2i, to: Vector2i, blocked: Dictionary[Vector2i, bool],
		passable_occupants: Dictionary[Vector2i, bool]) -> Dictionary[Vector2i, bool]:
	var out: Dictionary[Vector2i, bool] = blocked.duplicate()
	for cell: Vector2i in _grid.occupied_cells():
		if not passable_occupants.has(cell):
			out[cell] = true
	out.erase(from)
	out.erase(to)
	return out


## Open-floor fallback: x first, then y, one cell per step.
func _straight_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [from]
	var cell := from
	while cell != to:
		var d := to - cell
		cell += Vector2i(signi(d.x), 0) if d.x != 0 else Vector2i(0, signi(d.y))
		path.append(cell)
	return path


func _on_cell_changed(_cell: Vector2i) -> void:
	_paths = null
