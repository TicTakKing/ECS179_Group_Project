extends Node

const MAIN := preload("res://common/scenes/main.tscn")

var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().create_timer(20.0).timeout.connect(func() -> void:
		push_error("Dungeon generation contract timed out")
		get_tree().quit(1)
	)
	_check_disconnected_fixture()
	var default_floor := await _check_shipped_world()
	var other_floor := await _check_shipped_world(11)
	_expect(default_floor != other_floor, "different seeds produce different floors")
	print("Dungeon generation contract: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _check_disconnected_fixture() -> void:
	var image := Image.create_empty(9, 2, false, Image.FORMAT_RGBAF)
	image.fill(Color.BLACK)
	var original: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1),
		Vector2i(7, 0), Vector2i(8, 0), Vector2i(7, 1), Vector2i(8, 1),
	]
	for cell in original:
		image.set_pixelv(cell, Color.WHITE)
	var palette := PackedColorArray([Color.WHITE, Color.BLACK, Color.RED, Color.BLUE])
	var loader := DungeonLoader.new()
	var data := loader._build_layout(image, palette)
	loader.free()
	_expect(data != null, "the two disconnected floor components build a playable layout")
	if data == null:
		return
	_expect(data.rooms.size() == 2 and data.walkable_cells.size() == original.size() + 5,
		"the two original components are joined by a shortest corridor")
	_expect(original.all(func(cell: Vector2i) -> bool: return data.walkable_cells.has(cell)),
		"corridor construction preserves every original floor cell")
	_check_layout(data, image.get_size())


func _check_shipped_world(seed_override := -1) -> Array[Vector2i]:
	GameManager.current_dungeon = null
	var main := MAIN.instantiate()
	var loader := main.get_node("World/DungeonLoader") as DungeonLoader
	if seed_override >= 0:
		loader.generation_seed = seed_override
	var expected_seed := loader.generation_seed
	add_child(main)
	var data: DungeonData = await EventBus.dungeon_loaded
	_expect(data != null and data.seed_value == expected_seed, "shipped loader publishes seed %d" % expected_seed)
	if data == null:
		main.queue_free()
		return []
	_check_layout(data, Vector2i(loader.map_width, loader.map_height))

	var tiles := main.get_node("World/TileController") as TileController
	var hero := main.get_node("World/Characters/Hero") as Billboard
	var world_entities := main.get_node("World/WorldEntities")
	_expect(tiles.model.is_walkable(data.boss_cell) and tiles.model.occupant_at(data.player_spawn) == hero,
		"the live world uses the generated floor and starting position")
	_expect(world_entities._npcs.size() == 3 and world_entities._encounters.size() == 2
		and world_entities._boss != null and world_entities._boss.cell == data.boss_cell,
		"the live world spawns the generated dialogue, regular encounters, and boss")
	print("Seed %d: %d floor cells, %d original components" % [
		data.seed_value, data.walkable_cells.size(), data.rooms.size(),
	])
	if seed_override < 0:
		await _walk_to_boss(main, data, hero)

	main.queue_free()
	await get_tree().process_frame
	return data.walkable_cells


func _walk_to_boss(main: Node, data: DungeonData, hero: Billboard) -> void:
	var input := main.get_node("InputController") as InputController
	var mover := main.get_node("World/UnitMover") as UnitMover
	var combat := main.get_node("Combat")
	var route_targets := data.encounter_cells.duplicate()
	route_targets.append(data.boss_cell)
	mover.seconds_per_step = 0.001
	combat.pace_to_animations = false
	var encounters: Array[Dictionary] = []
	var record := func(payload: Dictionary) -> void: encounters.append(payload)
	EventBus.encounter_started.connect(record)
	GameManager.change_state(GameManager.State.EXPLORATION)
	for target in route_targets:
		input.cell_selected.emit(hero.cell)
		input.cell_selected.emit(target)
		await mover.move_finished
		var in_combat := GameManager.is_state(GameManager.State.COMBAT)
		_expect(in_combat and hero.cell == target, "normal movement reaches encounter %s" % target)
		if not in_combat:
			break
		# Force the outcome so the contract isolates the generated exploration route.
		combat._finish(true, target == data.boss_cell)
		await get_tree().process_frame
	EventBus.encounter_started.disconnect(record)
	_expect(encounters.size() == 3 and encounters[-1].get("is_boss", false)
		and GameManager.is_state(GameManager.State.VICTORY),
		"the generated map supports two regular fights and a boss victory")
	GameManager.change_state(GameManager.State.MAIN_MENU)


func _check_layout(data: DungeonData, dimensions: Vector2i) -> void:
	var bounds := Rect2i(Vector2i.ZERO, dimensions)
	var grid := PathGrid.new(data.walkable_cells)
	var distances := grid.steps_from([data.player_spawn], {})
	_expect(grid.is_walkable(data.player_spawn) and distances.size() == data.walkable_cells.size(),
		"all generated floor is reachable from its spawn with no duplicate cells")
	_expect(data.walkable_cells.all(func(cell: Vector2i) -> bool: return bounds.has_point(cell)),
		"all generated floor stays inside the output dimensions")
	_expect(distances.get(data.boss_cell, -1) == distances.values().max(),
		"the boss is at maximum reachable distance from spawn")
	var markers: Array[Vector2i] = [data.player_spawn, data.boss_cell]
	markers.append_array(data.encounter_cells)
	for npc in data.npc_spawns:
		markers.append(npc["cell"])
	var seen: Dictionary[Vector2i, bool] = {}
	for cell in markers:
		if distances.has(cell):
			seen[cell] = true
	_expect(markers.size() == 7 and seen.size() == markers.size(), "all seven markers are distinct and reachable")


func _expect(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error(message)
