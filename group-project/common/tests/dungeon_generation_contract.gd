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
	_check_marked_doorways()
	var default_floor := await _check_shipped_world()
	var other_floor := await _check_shipped_world(1)
	_expect(default_floor != other_floor, "different seeds produce different floors")
	_check_fallback()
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


func _check_marked_doorways() -> void:
	var image := Image.create_empty(5, 2, false, Image.FORMAT_RGBAF)
	image.fill(Color.WHITE)
	var upper_door := Vector2i(2, 0)
	var lower_door := Vector2i(2, 1)
	image.set_pixelv(upper_door, Color.RED)
	image.set_pixelv(lower_door, Color.RED)
	var palette := PackedColorArray([Color.WHITE, Color.BLACK, Color.RED, Color.BLUE])
	var loader := DungeonLoader.new()
	var data := loader._build_layout(image, palette)
	var repeat := loader._build_layout(image, palette)
	loader.free()
	_expect(data != null and repeat != null, "marked doorways create a playable layout")
	if data == null or repeat == null:
		return
	_expect(data.walkable_cells.has(upper_door) != data.walkable_cells.has(lower_door),
		"one marked edge doorway connects the regions without opening a redundant door")
	_expect(data.walkable_cells.size() == 9 and data.rooms.size() == 1,
		"the doorway joins both regions before corridor repair")
	_expect(data.walkable_cells == repeat.walkable_cells, "the same seeds choose the same doorway")
	_expect(data.doorways == repeat.doorways and data.doorways.size() == 1,
		"the opened doorway is recorded consistently")
	for cell in data.doorways:
		_expect(data.doorways[cell] == Vector2i.RIGHT and data.walkable_cells.has(cell),
			"the doorway records its east/west passage axis and stays walkable")
	_check_layout(data, image.get_size())


func _check_shipped_world(seed_override := -1) -> Array[Vector2i]:
	GameManager.current_dungeon = null
	var main := MAIN.instantiate()
	var loader := main.get_node("World/DungeonLoader") as DungeonLoader
	if seed_override >= 0:
		loader.generation_seed = seed_override
	var expected_seed := loader.generation_seed
	var outputs: Array[Image] = []
	var processor := loader.get_node("WFCProcessor") as WFCProcessor
	processor.wfc_finished.connect(func(output: Image) -> void: outputs.append(output))
	add_child(main)
	var start := main.get_node("UI/Menus/MainMenu/Box/VBox/Start") as Button
	var world := main.get_node("World") as Node3D
	start.pressed.emit()
	start.pressed.emit()
	_expect(start.disabled and GameManager.is_state(GameManager.State.MAIN_MENU)
		and not world.visible, "early Start keeps the world hidden while loading")
	var data: DungeonData = await EventBus.dungeon_loaded
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.EXPLORATION)
		and world.visible and GameManager.current_dungeon == data,
		"early Start only reveals exploration after the generated dungeon is installed")
	_expect(data != null and data.seed_value == expected_seed, "shipped loader publishes seed %d" % expected_seed)
	if data == null:
		main.queue_free()
		return []
	_check_layout(data, Vector2i(loader.map_width, loader.map_height))
	var palette := loader.color_palette.duplicate() as Image
	palette.convert(Image.FORMAT_RGBAF)
	var marked_door_color := palette.get_data().to_color_array()[2]
	_expect(not outputs.is_empty() and outputs[0] != null and data.walkable_cells.any(
		func(cell: Vector2i) -> bool: return outputs[0].get_pixelv(cell).is_equal_approx(marked_door_color)
	), "the shipped template opens a marked doorway")

	var tiles := main.get_node("World/TileController") as TileController
	_check_doorway_art(tiles, data)
	var hero := main.get_node("World/Characters/Hero") as ExplorationCharacter
	var world_entities := main.get_node("World/WorldEntities")
	_expect(tiles.model.is_walkable(data.boss_cell) and tiles.model.occupant_at(data.player_spawn) == hero,
		"the live world uses the generated floor and starting position")
	_expect(world_entities._npcs.size() == 3 and world_entities._encounters.size() == 2
		and world_entities._boss != null and world_entities._boss.cell == data.boss_cell,
		"the live world spawns the generated dialogue, regular encounters, and boss")
	for cell in data.encounter_cells:
		_expect(_uses_hostile_art(world_entities._encounters.get(cell))
			and not tiles.model.is_occupied(cell),
			"generated encounter %s shows hostile art without blocking its cell" % cell)
	_expect(_uses_hostile_art(world_entities._boss) and not tiles.model.is_occupied(data.boss_cell),
		"the generated boss shows hostile art without blocking its cell")
	print("Seed %d: %d floor cells, %d original components" % [
		data.seed_value, data.walkable_cells.size(), data.rooms.size(),
	])
	if seed_override < 0:
		await _walk_to_boss(main, data, hero)
	tiles.set_model(TileController.placeholder_layout())
	_expect(tiles.renderer.get_node_or_null("Doorways") == null,
		"replacing the generated layout removes its doorway art")

	main.queue_free()
	await get_tree().process_frame
	GameManager.change_state(GameManager.State.MAIN_MENU)
	return data.walkable_cells


func _check_doorway_art(tiles: TileController, data: DungeonData) -> void:
	var markers := tiles.renderer.get_node_or_null("Doorways") as Node3D
	_expect(markers != null and markers.get_child_count() == data.doorways.size()
		and not data.doorways.is_empty(), "the visible grid has one marker per opened doorway")
	if markers == null:
		return
	for cell in data.doorways:
		var frame := markers.get_node_or_null("Door_%d_%d" % [cell.x, cell.y]) as Node3D
		_expect(frame != null and frame.position == IsoMetrics.cell_to_world(cell)
			and tiles.model.is_walkable(cell), "doorway art occupies the intended walkable cell")
		if frame == null:
			continue
		var expected_yaw := PI / 2.0 if data.doorways[cell] == Vector2i.RIGHT else 0.0
		_expect(is_equal_approx(frame.rotation.y, expected_yaw), "the hinge lines up with the passage")
		var leaf := frame.get_node_or_null("Leaf") as MeshInstance3D
		_expect(leaf != null and frame.get_child_count() == 1, "the opening contains only the door leaf")
		if leaf == null:
			continue
		var material := leaf.material_override as ShaderMaterial
		var texture := material.get_shader_parameter("albedo") as Texture2D
		_expect(frame.is_visible_in_tree() and leaf.mesh is ArrayMesh
			and material.shader.resource_path.ends_with("/iso_mesh.gdshader")
			and texture != null and texture.get_size() == Vector2(64, 81),
			"the visible door leaf uses the existing artwork on a fixed world mesh")
		var leaf_bounds := leaf.get_aabb()
		var opening_bounds := leaf.transform * leaf_bounds
		_expect(leaf_bounds.size.z > 0.05 and opening_bounds.end.x < 0.0,
			"the leaf has depth and occupies only one side of the passage")


func _uses_hostile_art(body: ExplorationCharacter) -> bool:
	if body == null:
		return false
	var artwork := body.get_node(^"Artwork") as AnimatedSprite2D
	var frame := artwork.sprite_frames.get_frame_texture(artwork.animation, 0) as AtlasTexture
	return frame != null and frame.atlas.resource_path.get_file() == "m_enemy_idle.png"


func _check_fallback() -> void:
	GameManager.current_dungeon = null
	var main := MAIN.instantiate()
	var loader := main.get_node("World/DungeonLoader") as DungeonLoader
	loader.template = null
	add_child(main)
	var start := main.get_node("UI/Menus/MainMenu/Box/VBox/Start") as Button
	_expect(not loader.is_generating and not main.get_node("World").visible,
		"failed generation settles at a hidden world")
	start.pressed.emit()
	_expect(GameManager.is_state(GameManager.State.EXPLORATION)
		and main.get_node("World").visible and GameManager.current_dungeon == null,
		"Start reveals the authored fallback when generation has failed")
	main.queue_free()


func _walk_to_boss(main: Node, data: DungeonData, hero: ExplorationCharacter) -> void:
	var input := main.get_node("InputController") as InputController
	var mover := main.get_node("World/UnitMover") as UnitMover
	var rig := main.get_node("World/CameraRig") as CameraRig
	var camera := rig.get_node("Camera3D") as Camera3D
	var tiles := main.get_node("World/TileController") as TileController
	var combat := main.get_node("Combat")
	var route_targets := data.encounter_cells.duplicate()
	route_targets.append(data.boss_cell)
	mover.seconds_per_step = 0.001
	rig.follow_damping = 0.0
	combat.pace_to_animations = false
	var encounters: Array[Dictionary] = []
	var record := func(payload: Dictionary) -> void: encounters.append(payload)
	EventBus.encounter_started.connect(record)
	var initial_view := get_viewport().get_visible_rect()
	var initial_focus := rig.focus
	var reached_new_floor := false
	var boss_initial_pointer := _screen_position(camera, data.boss_cell)
	_expect(not initial_view.has_point(boss_initial_pointer), "the boss starts beyond the initial viewport")
	for target in route_targets:
		while hero.cell != target and GameManager.is_state(GameManager.State.EXPLORATION):
			var next: Variant = _visible_waypoint(camera, data, Pathfinder.find_path(hero.cell, target))
			if next == null:
				_expect(false, "there is visible floor to click on the route to %s" % target)
				break
			if mover.selected() != hero:
				input.cell_selected.emit(hero.cell)
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = _screen_position(camera, next)
			click.pressed = true
			get_viewport().push_input(click, true)
			await mover.move_finished
			await get_tree().process_frame
			if hero.cell == next and not rig.focus.is_equal_approx(initial_focus):
				reached_new_floor = true
		var in_combat := GameManager.is_state(GameManager.State.COMBAT)
		_expect(in_combat and hero.cell == target, "normal movement reaches encounter %s" % target)
		if not in_combat:
			break
		# Force the outcome so the contract isolates the generated exploration route.
		combat._finish(true, target == data.boss_cell)
		await get_tree().process_frame
		if target != data.boss_cell:
			_expect(camera.is_current() and rig.follow_target() == hero and rig.bounds == tiles.model.rect,
				"returning from combat restores the world camera, hero tracking, and dungeon bounds")
	EventBus.encounter_started.disconnect(record)
	_expect(reached_new_floor and hero.cell == data.boss_cell,
		"camera tracking exposes clickable floor and reaches the initially offscreen boss")
	_expect(encounters.size() == 3 and encounters[-1].get("is_boss", false)
		and GameManager.is_state(GameManager.State.VICTORY),
		"the generated map supports two regular fights and a boss victory")
	GameManager.change_state(GameManager.State.MAIN_MENU)


func _screen_position(camera: Camera3D, cell: Vector2i) -> Vector2:
	var viewport_size := get_viewport().get_visible_rect().size
	return IsoMetrics.camera_to_screen(camera.unproject_position(IsoMetrics.cell_to_world(cell)), viewport_size)


func _visible_waypoint(camera: Camera3D, data: DungeonData, path: Array[Vector2i]) -> Variant:
	var viewport := get_viewport().get_visible_rect().grow(-16.0)
	for i in range(path.size() - 1, 0, -1):
		var cell := path[i]
		if not viewport.has_point(_screen_position(camera, cell)):
			continue
		if not data.npc_spawns.any(func(npc: Dictionary) -> bool: return npc["cell"] == cell):
			return cell
	return null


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
