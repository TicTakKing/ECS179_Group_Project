class_name DungeonLoader extends Node

signal generation_finished

const MIN_PLAYABLE_CELLS := 7
const MAX_LAYOUT_ATTEMPTS := 3
const MAX_SEED := 2147483647
const MIN_REGULAR_ENCOUNTERS := 2
const MAX_REGULAR_ENCOUNTERS := 4
const TARGET_ENCOUNTER_SPACING := 8
const NPC_IDS: Array[StringName] = [&"rook", &"mira", &"vella"]

@export var template: Image
@export var color_palette: Image
@export var generation_seed: int = 0 # Zero chooses a new seed on launch.
@export var feature_seed: int = 6
@export var map_width: int
@export var map_height: int

var _initial_dungeon: DungeonData
var _pending_layout: DungeonData
var _attempts_remaining := 0
var _generating_second_floor := false
var is_generating := true


func _ready() -> void:
	if generation_seed == 0:
		_attempts_remaining = MAX_LAYOUT_ATTEMPTS - 1
	if GameManager.next_dungeon_seed != 0:
		generation_seed = GameManager.next_dungeon_seed
		GameManager.next_dungeon_seed = 0
	elif generation_seed == 0:
		generation_seed = randi_range(1, MAX_SEED)
	_initial_dungeon = GameManager.current_dungeon as DungeonData
	EventBus.state_changed.connect(_on_state_changed)
	var processor := get_child(0) as WFCProcessor
	processor.set_inputs(template, 3)
	processor.wfc_finished.connect(_postprocess)
	_generate()


func generate_next_floor() -> bool:
	var current := GameManager.current_dungeon as DungeonData
	if is_generating or current == null or current.exit_cell.x < 0:
		return false
	_initial_dungeon = current
	_attempts_remaining = MAX_LAYOUT_ATTEMPTS
	_generating_second_floor = true
	is_generating = true
	_generate_next_seed.call_deferred()
	return true


func _generate() -> void:
	var processor := get_child(0) as WFCProcessor
	processor.generate(map_width, map_height, generation_seed)


func _generate_next_seed() -> void:
	generation_seed = (generation_seed % MAX_SEED) + 1
	_attempts_remaining -= 1
	_generate()


func _postprocess(output: Image) -> void:
	if GameManager.current_dungeon != _initial_dungeon:
		_finish_generation()
		return
	if output == null or output.get_size() != Vector2i(map_width, map_height):
		_retry_or_finish("Dungeon generation failed. Keeping the existing map.")
		return
	if color_palette == null or color_palette.get_width() * color_palette.get_height() < 4:
		push_warning("Dungeon color palette is incomplete. Keeping the existing map.")
		_finish_generation()
		return

	var palette := color_palette.duplicate() as Image
	palette.convert(Image.FORMAT_RGBAF)
	var data := _build_layout(output, palette.get_data().to_color_array())
	if data == null:
		_retry_or_finish("Generated dungeon has too little walkable terrain. Keeping the existing map.")
		return
	if _generating_second_floor and _matches_current_floor(data):
		_retry_or_finish("Second floor matched the current layout. Keeping the existing map.")
		return
	_pending_layout = data
	_install_pending_layout()


func _matches_current_floor(data: DungeonData) -> bool:
	if data.walkable_cells.size() != _initial_dungeon.walkable_cells.size():
		return false
	var old_floor: Dictionary[Vector2i, bool] = {}
	for cell in _initial_dungeon.walkable_cells:
		old_floor[cell] = true
	return data.walkable_cells.all(func(cell: Vector2i) -> bool: return old_floor.has(cell))


func _retry_or_finish(message: String) -> void:
	if _attempts_remaining > 0:
		_generate_next_seed.call_deferred()
		return
	push_warning(message)
	_finish_generation()


func _on_state_changed(_state: int) -> void:
	if _pending_layout != null:
		_install_pending_layout.call_deferred()


func _install_pending_layout() -> void:
	# An explicit load supersedes this worker. Never swap the live grid during a fight or dialogue.
	if GameManager.current_dungeon != _initial_dungeon:
		_pending_layout = null
		_finish_generation()
		return
	if _pending_layout != null and (
		GameManager.is_state(GameManager.State.MAIN_MENU)
		or GameManager.is_state(GameManager.State.EXPLORATION)
	):
		var data := _pending_layout
		_pending_layout = null
		GameManager.load_dungeon(data)
		_finish_generation()


func _finish_generation() -> void:
	if not is_generating:
		return
	is_generating = false
	_generating_second_floor = false
	generation_finished.emit()


func _build_layout(output: Image, palette: PackedColorArray) -> DungeonData:
	var bounds := Rect2i(Vector2i.ZERO, output.get_size())
	var floor_cells: Array[Vector2i] = []
	var door_candidates: Array[Vector2i] = []
	var remaining: Dictionary[Vector2i, bool] = {}
	# WFC wraps when matching patterns, but exploration uses a bounded grid.
	for y in bounds.size.y:
		for x in bounds.size.x:
			var cell := Vector2i(x, y)
			var color := output.get_pixel(x, y)
			if color.is_equal_approx(palette[0]) or color.is_equal_approx(palette[3]):
				floor_cells.append(cell)
				remaining[cell] = true
			elif color.is_equal_approx(palette[2]):
				door_candidates.append(cell)
	if floor_cells.is_empty():
		return null
	var doorways := _open_connecting_doors(floor_cells, remaining, door_candidates, bounds.size)
	if floor_cells.size() < MIN_PLAYABLE_CELLS:
		return null

	var data := DungeonData.new()
	data.seed_value = generation_seed
	data.doorways = doorways
	data.player_spawn = floor_cells[0]
	var entrance := data.player_spawn
	while true:
		var room := _take_component(entrance, remaining)
		data.rooms.append({"cells": room})
		data.walkable_cells.append_array(room)
		if remaining.is_empty():
			break

		var corridor := _nearest_corridor(data.walkable_cells, remaining, bounds)
		# The terminal cell belongs to the next floor component, not the carved corridor.
		entrance = corridor.pop_front()
		data.walkable_cells.append_array(corridor)

	_place_encounters(data, _generating_second_floor)
	return data


## Use the template's marked doorways before carving any additional corridors. Each opened
## door must join two bounded floor regions, so later doors cannot create redundant links.
func _open_connecting_doors(
	floor_cells: Array[Vector2i], floor_lookup: Dictionary[Vector2i, bool],
	door_candidates: Array[Vector2i], dimensions: Vector2i
) -> Dictionary[Vector2i, Vector2i]:
	var doorways: Dictionary[Vector2i, Vector2i] = {}
	if door_candidates.is_empty():
		return doorways
	var regions := DisjointSet.new(dimensions.x * dimensions.y)
	for cell in floor_cells:
		for direction: Vector2i in [Vector2i.LEFT, Vector2i.UP]:
			var neighbor := cell + direction
			if floor_lookup.has(neighbor):
				regions.union(_cell_index(cell, dimensions.x), _cell_index(neighbor, dimensions.x))

	var rng := RandomNumberGenerator.new()
	rng.seed = generation_seed ^ feature_seed
	for i in range(door_candidates.size() - 1, 0, -1):
		var other := rng.randi_range(0, i)
		var candidate := door_candidates[i]
		door_candidates[i] = door_candidates[other]
		door_candidates[other] = candidate

	for door in door_candidates:
		var neighbors: Dictionary[int, bool] = {}
		for direction in PathGrid.DIRECTIONS:
			var neighbor := door + direction
			if floor_lookup.has(neighbor):
				neighbors[regions.find(_cell_index(neighbor, dimensions.x))] = true
		if neighbors.size() < 2:
			continue
		doorways[door] = _door_axis(door, floor_lookup)
		var index := _cell_index(door, dimensions.x)
		for region in neighbors:
			regions.union(index, region)
		floor_cells.append(door)
		floor_lookup[door] = true
	return doorways


static func _door_axis(cell: Vector2i, floor_lookup: Dictionary[Vector2i, bool]) -> Vector2i:
	var horizontal := int(floor_lookup.has(cell + Vector2i.LEFT)) \
		+ int(floor_lookup.has(cell + Vector2i.RIGHT))
	var vertical := int(floor_lookup.has(cell + Vector2i.UP)) \
		+ int(floor_lookup.has(cell + Vector2i.DOWN))
	return Vector2i.RIGHT if horizontal >= vertical else Vector2i.DOWN


static func _cell_index(cell: Vector2i, width: int) -> int:
	return cell.y * width + cell.x


static func _take_component(start: Vector2i, remaining: Dictionary[Vector2i, bool]) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [start]
	remaining.erase(start)
	var next_index := 0
	while next_index < cells.size():
		var cell := cells[next_index]
		next_index += 1
		for direction in PathGrid.DIRECTIONS:
			var neighbor := cell + direction
			if remaining.erase(neighbor):
				cells.append(neighbor)
	return cells


## Breadth-first from all connected floor finds a shortest in-bounds corridor to another room.
## The route runs backwards from the new room and excludes the already connected endpoint.
static func _nearest_corridor(
	connected: Array[Vector2i], remaining: Dictionary[Vector2i, bool], bounds: Rect2i
) -> Array[Vector2i]:
	var frontier := connected.duplicate()
	var parents: Dictionary[Vector2i, Vector2i] = {}
	for cell in connected:
		parents[cell] = cell
	var next_index := 0
	while next_index < frontier.size():
		var cell: Vector2i = frontier[next_index]
		next_index += 1
		for direction in PathGrid.DIRECTIONS:
			var neighbor: Vector2i = cell + direction
			if not bounds.has_point(neighbor) or parents.has(neighbor):
				continue
			parents[neighbor] = cell
			if remaining.has(neighbor):
				var route: Array[Vector2i] = []
				var step := neighbor
				while step != parents[step]:
					route.append(step)
					step = parents[step]
				return route
			frontier.append(neighbor)
	return []


static func _place_encounters(data: DungeonData, final_floor: bool) -> void:
	var grid := PathGrid.new(data.walkable_cells)
	var distances := grid.steps_from([data.player_spawn], {})
	# PathGrid inserts cells in breadth-first order. The last is one of the farthest.
	var cells: Array[Vector2i] = []
	cells.assign(distances.keys())
	var final_cell := cells[-1]
	if final_floor:
		data.boss_cell = final_cell
	else:
		data.exit_cell = final_cell
	var route := grid.path(data.player_spawn, final_cell, {})
	if route.size() >= 4:
		# Divide the route into even legs, including the walks from spawn and to the exit or boss.
		var steps := route.size() - 1
		@warning_ignore("integer_division")
		var count := clampi(steps / TARGET_ENCOUNTER_SPACING - 1,
			MIN_REGULAR_ENCOUNTERS, MAX_REGULAR_ENCOUNTERS)
		for encounter in range(1, count + 1):
			@warning_ignore("integer_division")
			var route_index := encounter * steps / (count + 1)
			data.encounter_cells.append(route[route_index])
	else:
		data.encounter_cells = [cells[-3], cells[-2]]

	var npc_index := 0
	for cell in cells:
		if cell == data.player_spawn or cell == final_cell or data.encounter_cells.has(cell):
			continue
		data.npc_spawns.append({"id": NPC_IDS[npc_index], "cell": cell})
		npc_index += 1
		if npc_index == NPC_IDS.size():
			break
