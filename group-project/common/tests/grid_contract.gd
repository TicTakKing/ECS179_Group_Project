## Checks the grid contract (`levels/grid/`) without a window: terrain and bounds, area
## queries, the occupant registry, the `DungeonData` hand-off, pathfinding over the grid,
## and the world wiring -- renderer, character registration, `dungeon_loaded` and clicks.
##
## Run it from the project root:
##     godot --headless --path . common/tests/grid_contract.tscn
## It exits non-zero on failure.
extends Node

var _failures: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_check_model()
	_check_areas()
	await _check_occupants()
	_check_dungeon_data()
	_check_pathfinder()
	_check_reachable()
	_check_overlay()
	await _check_world()
	Pathfinder.set_grid(null)
	if _failures == 0:
		print("grid contract: all checks passed")
	else:
		printerr("grid contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_failures += 1
		printerr("  FAIL: %s" % message)


func _check_model() -> void:
	print("-- terrain and bounds")
	var grid := GridModel.new(Rect2i(0, 0, 5, 4))
	_expect(grid.in_bounds(Vector2i(4, 3)) and not grid.in_bounds(Vector2i(5, 0)) \
			and not grid.in_bounds(Vector2i(-1, 0)), "bounds are the rect, end exclusive")
	_expect(grid.terrain_at(Vector2i(9, 9)) == TileType.Id.VOID and not grid.is_walkable(Vector2i(9, 9)),
			"off-grid reads as unwalkable void")
	_expect(grid.is_walkable(Vector2i(2, 2)), "new grid is floor")

	var changes: Array[Vector2i] = []
	grid.cell_changed.connect(func(cell: Vector2i) -> void: changes.append(cell))
	grid.set_terrain(Vector2i(1, 1), TileType.Id.WALL)
	grid.set_terrain(Vector2i(1, 1), TileType.Id.WALL)
	_expect(changes == ([Vector2i(1, 1)] as Array[Vector2i]), "cell_changed fires once per real change")
	_expect(not grid.is_walkable(Vector2i(1, 1)) and grid.height_at(Vector2i(1, 1)) == 1,
			"a wall is unwalkable and one cell tall")
	_expect(grid.neighbors(Vector2i(0, 0)).size() == 2, "a corner has two in-bounds neighbours")

	var offset := GridModel.new(Rect2i(-3, -2, 4, 4))
	offset.set_terrain(Vector2i(-3, -2), TileType.Id.WALL)
	_expect(offset.terrain_at(Vector2i(-3, -2)) == TileType.Id.WALL
			and offset.terrain_at(Vector2i(0, 1)) == TileType.Id.FLOOR, "negative-origin grids index correctly")


func _check_areas() -> void:
	print("-- area queries")
	var grid := GridModel.new(Rect2i(0, 0, 7, 7))
	var center := Vector2i(3, 3)
	_expect(grid.cells_in_area(center, 0).size() == 1, "radius 0 is the center alone")
	_expect(grid.cells_in_area(center, 2, GridModel.AreaShape.DIAMOND).size() == 13, "diamond r2 covers 13 cells")
	_expect(grid.cells_in_area(center, 1, GridModel.AreaShape.SQUARE).size() == 9, "square r1 covers 9 cells")
	_expect(grid.cells_in_area(center, 2, GridModel.AreaShape.CROSS).size() == 9, "cross r2 covers 9 cells")
	_expect(grid.cells_in_area(Vector2i(0, 0), 1).size() == 3, "areas are clipped to the grid")


func _check_occupants() -> void:
	print("-- occupants")
	var grid := GridModel.new(Rect2i(0, 0, 5, 5))
	var a := Node.new()
	var b := Node.new()
	add_child(a)
	add_child(b)
	var changed: Array[Vector2i] = []
	grid.occupancy_changed.connect(func(cell: Vector2i) -> void: changed.append(cell))

	grid.move_occupant(a, Vector2i(1, 1))
	_expect(grid.occupant_at(Vector2i(1, 1)) == a and grid.cell_of(a) == Vector2i(1, 1), "placing registers both ways")
	grid.move_occupant(a, Vector2i(2, 1))
	_expect(not grid.is_occupied(Vector2i(1, 1)) and grid.occupant_at(Vector2i(2, 1)) == a, "moving vacates the old cell")
	_expect(changed == ([Vector2i(1, 1), Vector2i(1, 1), Vector2i(2, 1)] as Array[Vector2i]),
			"occupancy_changed reports every touched cell")

	grid.move_occupant(b, Vector2i(2, 1))
	_expect(grid.occupants_at(Vector2i(2, 1)).size() == 2, "two occupants can share a cell")
	var hit := grid.occupants_in(grid.cells_in_area(Vector2i(2, 2), 1))
	_expect(hit.size() == 2 and hit.has(a) and hit.has(b), "a splash finds everyone in it, once each")

	a.queue_free()
	await get_tree().process_frame
	_expect(grid.occupants_at(Vector2i(2, 1)) == ([b] as Array[Node]) and grid.occupied_cells().size() == 1,
			"a node leaving the tree drops off the grid")

	grid.clear_occupants()
	_expect(grid.occupied_cells().is_empty(), "clear_occupants empties the registry")
	b.queue_free()


func _check_dungeon_data() -> void:
	print("-- DungeonData hand-off")
	var data := DungeonData.new()
	data.walkable_cells = [Vector2i(-2, 0), Vector2i(-1, 0), Vector2i(0, 0), Vector2i(0, 1)] as Array[Vector2i]
	var grid := GridModel.from_dungeon_data(data)
	_expect(grid.rect == Rect2i(-3, -1, 5, 4), "rect is the walkable bounds plus a one-cell ring (got %s)" % grid.rect)
	var all_floor := true
	for cell: Vector2i in data.walkable_cells:
		all_floor = all_floor and grid.terrain_at(cell) == TileType.Id.FLOOR
	_expect(all_floor, "every walkable cell is floor")
	_expect(grid.terrain_at(Vector2i(-3, 0)) == TileType.Id.WALL
			and grid.terrain_at(Vector2i(1, -1)) == TileType.Id.WALL, "cells touching floor, diagonals too, are wall")
	_expect(grid.terrain_at(Vector2i(-3, 2)) == TileType.Id.VOID, "cells touching no floor are void")
	_expect(not GridModel.from_dungeon_data(DungeonData.new()).rect.has_area(), "an empty layout gives an empty grid")


func _check_pathfinder() -> void:
	print("-- pathfinder")
	Pathfinder.set_grid(null)
	_expect(Pathfinder.find_path(Vector2i(0, 0), Vector2i(3, 0))
			== ([Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)] as Array[Vector2i]),
			"with no grid it routes straight over open floor, one cell per step")

	# A wall down column 3 with one gap at the bottom.
	var grid := GridModel.new(Rect2i(0, 0, 7, 5))
	grid.fill_rect(Rect2i(3, 0, 1, 4), TileType.Id.WALL)
	Pathfinder.set_grid(grid)
	var start := Vector2i(1, 1)
	var goal := Vector2i(5, 1)
	var path := Pathfinder.find_path(start, goal)
	_expect(_is_valid_route(grid, path, start, goal), "route is connected and avoids walls")
	_expect(path.size() == 11, "route is the shortest detour through the gap (got %d cells)" % path.size())
	_expect(Pathfinder.find_path(start, Vector2i(3, 1)).is_empty(), "no route onto a wall")
	_expect(Pathfinder.find_path(start, Vector2i(9, 9)).is_empty(), "no route off the grid")
	_expect(Pathfinder.find_path(start, goal, {Vector2i(3, 4): true}).is_empty(), "the blocked dict closes the gap")
	_expect(Pathfinder.find_path(start, goal).size() == 11, "blockers are only for that one query")

	var blocker := Node.new()
	add_child(blocker)
	grid.move_occupant(blocker, Vector2i(3, 4))
	_expect(Pathfinder.find_path(start, goal).is_empty(), "an occupant in the gap blocks the route")
	grid.move_occupant(blocker, goal)
	path = Pathfinder.find_path(start, goal)
	_expect(not path.is_empty() and path[-1] == goal, "an occupied destination can still be walked up to")
	grid.remove_occupant(blocker)
	blocker.queue_free()

	grid.set_terrain(Vector2i(3, 4), TileType.Id.WALL)
	_expect(Pathfinder.find_path(start, goal).is_empty() and not Pathfinder.is_walkable(Vector2i(3, 4)),
			"terrain changes reach the pathfinder")


func _check_reachable() -> void:
	print("-- reachable (move range)")
	Pathfinder.set_grid(null)
	var open := Pathfinder.reachable(Vector2i(0, 0), 2)
	_expect(open.size() == 13 and open[Vector2i(0, 0)] == 0 and open[Vector2i(1, 1)] == 2,
			"with no grid, range 2 is the 13-cell open diamond")

	# The same wall down column 3, gap at the bottom.
	var grid := GridModel.new(Rect2i(0, 0, 7, 5))
	grid.fill_rect(Rect2i(3, 0, 1, 4), TileType.Id.WALL)
	Pathfinder.set_grid(grid)
	var start := Vector2i(2, 1)
	var reach := Pathfinder.reachable(start, 4)
	_expect(not reach.has(Vector2i(3, 1)), "walls are never reachable")
	_expect(reach.get(Vector2i(3, 4), -1) == 4, "the gap is 4 steps away, the long way round")
	_expect(not reach.has(Vector2i(4, 1)), "nothing past the wall within 4 steps")
	var all_in_budget := true
	for cell: Vector2i in reach:
		all_in_budget = all_in_budget and reach[cell] <= 4 and reach[cell] == Pathfinder.find_path(start, cell).size() - 1
	_expect(all_in_budget, "every reachable cell's step count matches its shortest path")

	var blocker := Node.new()
	add_child(blocker)
	grid.move_occupant(blocker, Vector2i(2, 3))
	reach = Pathfinder.reachable(start, 4)
	_expect(not reach.has(Vector2i(2, 3)) and reach.get(Vector2i(3, 4), -1) == -1,
			"an occupant is neither a destination nor passed through")
	_expect(not Pathfinder.reachable(start, 4, {Vector2i(1, 1): true}).has(Vector2i(1, 1)), "blocked cells are left out")
	grid.remove_occupant(blocker)
	blocker.queue_free()
	Pathfinder.set_grid(null)


func _check_overlay() -> void:
	print("-- overlay")
	var grid := GridModel.new(Rect2i(0, 0, 4, 4))
	grid.set_terrain(Vector2i(2, 2), TileType.Id.WALL)
	var layers: Array[Dictionary] = [
		{"cells": [Vector2i(0, 0), Vector2i(1, 0)] as Array[Vector2i], "color": Color.BLUE},
		{"cells": [Vector2i(1, 0), Vector2i(2, 2)] as Array[Vector2i], "color": Color.RED},
	]
	var mesh := GridOverlay.build_mesh(grid, layers)
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_expect(vertices.size() == 4 * 6, "one quad per highlighted cell, a cell in two layers drawn twice")
	var colors: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	_expect(colors[0] == Color.BLUE and colors[-1] == Color.RED, "layers draw in order, later on top")
	var top := -INF
	for v: Vector3 in vertices:
		top = maxf(top, v.y)
	_expect(is_equal_approx(top, IsoMetrics.CELL + GridOverlay.LIFT), "a wall's highlight sits on top of the wall")
	_expect(GridOverlay.build_mesh(grid, [] as Array[Dictionary]) == null, "nothing highlighted, no mesh")

	var overlay := GridOverlay.new()
	add_child(overlay)
	overlay.model = grid
	overlay.show_cells(&"a", [Vector2i(0, 0)] as Array[Vector2i], Color.WHITE)
	overlay.rebuild()
	_expect(overlay.mesh != null and overlay.has_layer(&"a"), "show_cells draws a layer")
	overlay.clear_all()
	overlay.rebuild()
	_expect(overlay.mesh == null and not overlay.has_layer(&"a"), "clear_all empties it")
	overlay.queue_free()


func _is_valid_route(grid: GridModel, path: Array[Vector2i], start: Vector2i, goal: Vector2i) -> bool:
	if path.is_empty() or path[0] != start or path[-1] != goal:
		return false
	for i: int in path.size():
		if not grid.is_walkable(path[i]):
			return false
		if i > 0 and Pathfinder.distance(path[i - 1], path[i]) != 1:
			return false
	return true


func _check_world() -> void:
	print("-- world wiring")
	var world: Node = load("res://levels/world.tscn").instantiate()
	add_child(world)
	await get_tree().process_frame

	var tiles: TileController = world.get_node("TileController")
	var renderer: GridRenderer = world.get_node("GridRenderer")
	var hero: Billboard = world.get_node("Characters/Hero")
	var grid := tiles.model
	_expect(grid != null and grid.rect == Rect2i(Vector2i.ZERO, IsoMetrics.VIEW_TILES),
			"the world starts on the one-screen placeholder layout")
	_expect(renderer.mesh != null and renderer.mesh.get_surface_count() == 1, "the renderer built a floor mesh")
	_expect(Pathfinder.get_grid() == grid, "grid_ready handed the grid to Pathfinder")
	_expect(not Pathfinder.is_walkable(Vector2i(5, 6)), "placeholder walls are unwalkable")
	_expect(grid.occupant_at(Vector2i(10, 7)) == hero, "world characters are registered where they stand")
	hero.cell = Vector2i(11, 7)
	_expect(grid.occupant_at(Vector2i(11, 7)) == hero and not grid.is_occupied(Vector2i(10, 7)),
			"moving a character updates the registry")

	# Clicks: drive the cursor through a real InputController's signals.
	var input := InputController.new()
	add_child(input)
	(world.get_node("CellCursor") as CellCursor).bind_input(input)
	var clicks: Array[Dictionary] = []
	var on_click := func(_cell: Vector2i, info: Dictionary) -> void: clicks.append(info)
	EventBus.cell_clicked.connect(on_click)
	input.cell_selected.emit(Vector2i(11, 7))
	input.cell_selected.emit(Vector2i(-5, 40))
	_expect(clicks.size() == 1, "off-grid clicks are filtered out")
	_expect(clicks.size() == 1 and clicks[0]["occupants"].has(hero) and clicks[0]["walkable"],
			"a click carries the cell's terrain and occupants")
	EventBus.cell_clicked.disconnect(on_click)

	# Generation hand-off: loading a dungeon swaps the whole grid.
	var data := DungeonData.new()
	var cells: Array[Vector2i] = []
	for x: int in range(2, 12):
		cells.append(Vector2i(x, 7))
	data.walkable_cells = cells
	var old_mesh := renderer.mesh
	GameManager.load_dungeon(data)
	_expect(tiles.model != grid and tiles.model.rect == Rect2i(1, 6, 12, 3), "dungeon_loaded rebuilds the grid from DungeonData")
	_expect(renderer.mesh != old_mesh and renderer.mesh != null, "the renderer redrew the new grid")
	_expect(Pathfinder.get_grid() == tiles.model and Pathfinder.find_path(Vector2i(2, 7), Vector2i(10, 7)).size() > 0,
			"the pathfinder follows the new grid")
	_expect(tiles.model.occupant_at(hero.cell) == hero and not grid.has_occupant(hero),
			"characters move over to the new grid")

	GameManager.current_dungeon = null
	input.queue_free()
	world.queue_free()
	await get_tree().process_frame
