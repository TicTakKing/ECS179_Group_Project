class_name DungeonLoader extends Node

signal generation_finished

const MIN_PLAYABLE_CELLS := 7
const MAX_LAYOUT_ATTEMPTS := 3
const MAX_SEED := 2147483647
const MIN_REGULAR_ENCOUNTERS := 2
const MAX_REGULAR_ENCOUNTERS := 16
const TARGET_ENCOUNTER_SPACING := 10
## Floor cells nearest spawn, in walking order, that never hold a fight
const SPAWN_CLEAR_CELLS := 80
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
## The floor number while an endless floor is generating, 0 otherwise
var _endless_depth := 0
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
	if GameManager.is_endless():
		return generate_endless_floor(maxi(current.depth, 1) + 1)
	_initial_dungeon = current
	_attempts_remaining = MAX_LAYOUT_ATTEMPTS
	_generating_second_floor = true
	is_generating = true
	_generate_next_seed.call_deferred()
	return true


## Builds floor `depth` of the endless run: a map the size the config gives that depth, an exit and no final
## boss. The title's Endless button asks for floor 1, and every exit after that asks for the next. Like
## generate_next_floor, it hands the layout over once the game is on the title or exploring
func generate_endless_floor(depth: int) -> bool:
	if is_generating or not GameManager.is_endless():
		return false
	var config: EndlessConfig = GameManager.endless.config
	map_width = config.map_size(depth)
	map_height = map_width
	_initial_dungeon = GameManager.current_dungeon as DungeonData
	_endless_depth = depth
	_generating_second_floor = false
	_attempts_remaining = MAX_LAYOUT_ATTEMPTS
	# From the run's own seed, so a run's floors differ from every other run's, and a retried floor is the same one
	generation_seed = absi(hash([PartyManager.run_seed, depth])) % MAX_SEED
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
	if (_generating_second_floor or _endless_depth > 0) and _matches_current_floor(data):
		_retry_or_finish("The next floor matched the current layout. Keeping the existing map.")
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
	_endless_depth = 0
	generation_finished.emit()


func _build_layout(output: Image, palette: PackedColorArray) -> DungeonData:
	var size := output.get_size()
	if size.x <= 0 or size.y <= 0:
		return null
	var image := output
	if image.get_format() != Image.FORMAT_RGBAF:
		image = output.duplicate() as Image
		image.convert(Image.FORMAT_RGBAF)
	var pixels := image.get_data().to_color_array()
	var regions := _unify_regions(pixels, size, palette[0])
	var shifts := _mark_shifts(regions, size)

	var bounds := Rect2i(Vector2i.ZERO, size * 2)
	var floor_cells: Array[Vector2i] = []
	var door_candidates: Array[Vector2i] = []
	var remaining: Dictionary[Vector2i, bool] = {}
	# WFC wraps when matching patterns; shift boundary-touching regions before building a bounded grid.
	for i in pixels.size():
		var color := pixels[i]
		var is_floor := color.is_equal_approx(palette[0]) or color.is_equal_approx(palette[3])
		var is_door := not is_floor and color.is_equal_approx(palette[2])
		if not is_floor and not is_door:
			continue
		var head := regions.find(i)
		var x_offset := size.x if (shifts[head] & 1) == 1 else 0
		var y_offset := size.y if (shifts[head] & 2) == 2 else 0
		@warning_ignore("integer_division")
		var cell := Vector2i((i % size.x) + x_offset, (i / size.x) + y_offset)
		if is_floor:
			floor_cells.append(cell)
			remaining[cell] = true
		else:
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

	if _endless_depth > 0:
		var config: EndlessConfig = GameManager.endless.config
		# Bosses come on top of the floor's ordinary fights, so ask for room for both
		var bosses := config.boss_count(_endless_depth, data.seed_value)
		_place_encounters(data, false, config.fight_spacing, config.fight_count(_endless_depth) + bosses)
		_shape_endless_floor(data, bosses)
	else:
		_place_encounters(data, _generating_second_floor)
	return data



## What sets an endless floor apart: which recruits are on it, and `bosses` boss markers taken from its fight
## cells, spread out from the far end. The exit stays, so a boss is something to beat or avoid, never the end
func _shape_endless_floor(data: DungeonData, bosses: int) -> void:
	var run := GameManager.endless
	var depth := _endless_depth
	data.depth = depth
	var present := run.recruitable_at(depth)
	var kept: Array[Dictionary] = []
	for spawn in data.npc_spawns:
		if present.has(spawn.get("id")):
			kept.append(spawn)
	data.npc_spawns = kept
	var count := data.encounter_cells.size()
	bosses = mini(bosses, count)
	if bosses <= 0:
		return
	# Evenly spaced indices from the farthest cell down. One boss takes the farthest, as before.
	# They come out descending, so removing them in this order leaves the earlier indices in place
	var picked: Array[int] = []
	for i in bosses:
		@warning_ignore("integer_division")
		picked.append(count - 1 - i * count / bosses)
	var boss_cells: Array[Vector2i] = []
	for index in picked:
		boss_cells.append(data.encounter_cells[index])
	for index in picked:
		data.encounter_cells.remove_at(index)
	data.boss_cell = boss_cells[0]
	data.extra_boss_cells.assign(boss_cells.slice(1))
	data.boss_encounter = EncounterData.endless_boss(1, run.config.boss_xp)



static func _unify_regions(pixels: PackedColorArray, size: Vector2i, ext_path_color: Color) -> DisjointSet:
	var width := size.x
	var area := width * size.y
	var regions := DisjointSet.new(area)
	for i in area:
		var left_edge := (i % width == 0)
		var right_edge := (i % width == width - 1)
		var lower_edge := (i + width >= area)
		if not right_edge:
			_merge_on_matching_pair(regions, i, i + 1, ext_path_color, pixels[i], pixels[i + 1])
		elif not lower_edge:
			_merge_along_edge(regions, pixels, i, i + width, i + 1 - width, i + 1, ext_path_color)

		if not lower_edge:
			_merge_on_matching_pair(regions, i, i + width, ext_path_color, pixels[i], pixels[i + width])
		elif not right_edge:
			_merge_along_edge(regions, pixels, i, i + 1, i + width - area, i + width + 1 - area, ext_path_color)

		if not lower_edge and not right_edge:
			_merge_on_matching_pair(regions, i, i + width + 1, ext_path_color, pixels[i], pixels[i + width + 1])

		if not lower_edge and not left_edge:
			_merge_on_matching_pair(regions, i, i + width - 1, ext_path_color, pixels[i], pixels[i + width - 1])
	return regions


static func _merge_on_matching_pair(
	regions: DisjointSet, u: int, v: int, c1: Color, c2: Color, c3: Color
) -> void:
	var p := c1.is_equal_approx(c2)
	var q := c2.is_equal_approx(c3)
	var r := c3.is_equal_approx(c1)
	if (p or q or r) and not (p and q):
		regions.union(u, v)


static func _merge_along_edge(
	regions: DisjointSet, pixels: PackedColorArray,
	u1: int, v1: int, u2: int, v2: int, c: Color
) -> void:
	var p := pixels[u1].is_equal_approx(c)
	var q := pixels[v1].is_equal_approx(c)
	var r := pixels[u2].is_equal_approx(c)
	var s := pixels[v2].is_equal_approx(c)
	if (p and q) and not (r and s):
		regions.union(u1, v1)
	elif (r and s) and not (p and q):
		regions.union(u2, v2)


static func _mark_shifts(regions: DisjointSet, size: Vector2i) -> PackedByteArray:
	var width := size.x
	var height := size.y
	var area := width * height
	var shifts := PackedByteArray()
	shifts.resize(area)
	shifts.fill(0)

	for y in height:
		shifts[regions.find(width * y)] |= 1
		shifts[regions.find(width - 1 + width * y)] |= 4
	for x in width:
		shifts[regions.find(x)] |= 2
		shifts[regions.find(x + area - width)] |= 8

	for i in range(area - 2, -1, -1):
		var head := regions.find(i)
		if i + width < area:
			var below := shifts[regions.find(i + width)]
			if (shifts[head] & 10) == 0:
				shifts[head] |= below & 10
			if (shifts[head] & 5) == 0:
				shifts[head] |= below & 5
		if i % width < width - 1:
			var right := shifts[regions.find(i + 1)]
			if (shifts[head] & 10) == 0:
				shifts[head] |= right & 10
			if (shifts[head] & 5) == 0:
				shifts[head] |= right & 5
	return shifts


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


## spacing is the walkable cells per fight at the most, and max_count how many fights the floor can hold
static func _place_encounters(data: DungeonData, final_floor: bool, spacing := TARGET_ENCOUNTER_SPACING,
		max_count := MAX_REGULAR_ENCOUNTERS) -> void:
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
	#var route := grid.path(data.player_spawn, final_cell, {})
	if cells.size() >= 4:
		# Distribute the encounters evenly among the walkable cells.
		# Does not take shortest path, since it never touches non-boss rooms.
		# Small floors shrink the clearance so the minimum fights still land on distinct cells short of the end
		var clearance := clampi(cells.size() - MIN_REGULAR_ENCOUNTERS - 2, 0, SPAWN_CLEAR_CELLS)
		var steps := cells.size() - clearance
		@warning_ignore("integer_division")
		var count := clampi(steps / spacing - 1,
			MIN_REGULAR_ENCOUNTERS, max_count)
		for encounter in range(1, count + 1):
			@warning_ignore("integer_division")
			var cell_index := encounter * steps / (count + 1)
			data.encounter_cells.append(cells[clearance + cell_index])
	else:
		data.encounter_cells = [cells[-3], cells[-2]]

	var candidates: Array[Vector2i] = []
	for cell in cells:
		if cell == data.player_spawn or cell == final_cell or data.encounter_cells.has(cell):
			continue
		candidates.append(cell)
	# Keep Rook near the start and space the other recruits by walking distance.
	var floor_depth: int = distances[final_cell]
	for npc_index in NPC_IDS.size():
		if candidates.is_empty():
			break
		var target_depth := maxi(2, roundi(float(floor_depth * npc_index) / NPC_IDS.size()))
		var best := candidates[0]
		for cell in candidates:
			if absi(int(distances[cell]) - target_depth) < absi(int(distances[best]) - target_depth):
				best = cell
		data.npc_spawns.append({"id": NPC_IDS[npc_index], "cell": best})
		candidates.erase(best)
