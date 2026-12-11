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
	_check_boundary_shift()
	var default_floor := await _check_shipped_world(11)
	var other_floor := await _check_shipped_world(1)
	_expect(default_floor != other_floor, "different seeds produce different floors")
	var first_launch := await _check_random_launch()
	var second_launch := await _check_random_launch()
	_expect(first_launch > 0 and second_launch > 0 and first_launch != second_launch,
		"fresh launches choose distinct nonzero seeds")
	await _check_fallback()
	print("Dungeon generation contract: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _check_disconnected_fixture() -> void:
	var image := Image.create_empty(11, 4, false, Image.FORMAT_RGBAF)
	image.fill(Color.BLACK)
	var original: Array[Vector2i] = [
		Vector2i(1, 1), Vector2i(2, 1), Vector2i(2, 2),
		Vector2i(8, 1), Vector2i(9, 1), Vector2i(8, 2), Vector2i(9, 2),
	]
	for cell in original:
		image.set_pixelv(cell, Color.BLUE)
	var palette := PackedColorArray([Color.WHITE, Color.BLACK, Color.RED, Color.BLUE])
	var loader := DungeonLoader.new()
	var data := loader._build_layout(image, palette)
	loader.free()
	_expect(data != null, "the two disconnected floor components build a playable layout")
	if data == null:
		return
	var shift := image.get_size()
	_expect(data.rooms.size() == 2 and data.walkable_cells.size() == original.size() + 5,
		"the two original components are joined by a shortest corridor")
	_expect(original.all(func(cell: Vector2i) -> bool: return data.walkable_cells.has(cell + shift)),
		"corridor construction preserves every original floor cell")
	_check_layout(data, image.get_size())


func _check_marked_doorways() -> void:
	var image := Image.create_empty(7, 4, false, Image.FORMAT_RGBAF)
	image.fill(Color.BLACK)
	for y in range(1, 3):
		for x in [1, 2, 4, 5]:
			image.set_pixel(x, y, Color.BLUE)
	var shift := image.get_size()
	var upper_door := Vector2i(3, 1)
	var lower_door := Vector2i(3, 2)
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
	var shifted_upper := upper_door + shift
	var shifted_lower := lower_door + shift
	_expect(data.walkable_cells.has(shifted_upper) != data.walkable_cells.has(shifted_lower),
		"one marked edge doorway connects the regions without opening a redundant door")
	_expect(data.walkable_cells.size() == 9 and data.rooms.size() == 1,
		"the doorway joins both regions before corridor repair")
	_expect(data.walkable_cells == repeat.walkable_cells, "the same seeds choose the same doorway")
	_expect(data.npc_spawns == repeat.npc_spawns, "the same layout chooses the same recruit cells")
	_expect(data.doorways == repeat.doorways and data.doorways.size() == 1,
		"the opened doorway is recorded consistently")
	for cell in data.doorways:
		_expect(data.doorways[cell] == Vector2i.RIGHT and data.walkable_cells.has(cell),
			"the doorway records its east/west passage axis and stays walkable")
	_check_layout(data, image.get_size())


func _check_boundary_shift() -> void:
	var palette := PackedColorArray([Color.WHITE, Color.BLACK, Color.RED, Color.BLUE])
	var loader := DungeonLoader.new()

	# Horizontal seam wrap on a rectangular (width > height) output.
	var wide := Image.create_empty(7, 3, false, Image.FORMAT_RGBAF)
	wide.fill(Color.BLACK)
	var wide_cells: Array[Vector2i] = [
		Vector2i(0, 1), Vector2i(0, 2),
		Vector2i(5, 1), Vector2i(6, 1), Vector2i(6, 2),
		Vector2i(2, 0), Vector2i(2, 1), Vector2i(3, 0),
	]
	for cell in wide_cells:
		wide.set_pixelv(cell, Color.BLUE)
	var wide_data := loader._build_layout(wide, palette)
	_expect(wide_data != null and wide_data.rooms.size() == 2
		and wide_data.walkable_cells.has(Vector2i(7, 1))
		and wide_data.walkable_cells.has(Vector2i(6, 1)),
		"rectangular wide output shifts left-edge cells to rejoin right-edge room")
	if wide_data != null:
		_check_layout(wide_data, wide.get_size())

	# Vertical seam wrap on a rectangular (height > width) output.
	var tall := Image.create_empty(3, 7, false, Image.FORMAT_RGBAF)
	tall.fill(Color.BLACK)
	var tall_cells: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(2, 0),
		Vector2i(1, 5), Vector2i(1, 6), Vector2i(2, 6),
		Vector2i(0, 2), Vector2i(1, 2), Vector2i(0, 3),
	]
	for cell in tall_cells:
		tall.set_pixelv(cell, Color.BLUE)
	var tall_data := loader._build_layout(tall, palette)
	_expect(tall_data != null and tall_data.rooms.size() == 2
		and tall_data.walkable_cells.has(Vector2i(1, 7))
		and tall_data.walkable_cells.has(Vector2i(1, 6)),
		"rectangular tall output shifts top-edge cells to rejoin bottom-edge room")
	if tall_data != null:
		_check_layout(tall_data, tall.get_size())
	loader.free()


func _check_random_launch() -> int:
	GameManager.current_dungeon = null
	PartyManager.reset()
	var main := MAIN.instantiate()
	var loader := main.get_node("World/DungeonLoader") as DungeonLoader
	_expect(loader.generation_seed == 0, "the shipped scene opts into a random seed")
	add_child(main)
	if loader.is_generating:
		await loader.generation_finished
	var data := GameManager.current_dungeon as DungeonData
	var world := main.get_node("World") as Node3D
	_expect(data != null and GameManager.is_state(GameManager.State.MAIN_MENU) and not world.visible,
		"the random dungeon is installed on the title screen before Start")
	var start := main.get_node("UI/Menus/MainMenu/Box/VBox/Start") as Button
	start.pressed.emit()
	_expect(GameManager.is_state(GameManager.State.EXPLORATION) and world.visible
		and GameManager.current_dungeon == data, "Start opens the prepared dungeon")
	if data != null:
		await _recruit_starting_party(main, data)
	main.queue_free()
	await get_tree().process_frame
	GameManager.change_state(GameManager.State.MAIN_MENU)
	return data.seed_value if data != null else 0


func _check_shipped_world(seed_override: int) -> Array[Vector2i]:
	GameManager.current_dungeon = null
	PartyManager.reset()
	var main := MAIN.instantiate()
	var loader := main.get_node("World/DungeonLoader") as DungeonLoader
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
	var template_size := Vector2i(loader.map_width, loader.map_height)
	_check_layout(data, template_size)
	_check_shifted_footprint(data, template_size)
	var palette := loader.color_palette.duplicate() as Image
	palette.convert(Image.FORMAT_RGBAF)
	var marked_door_color := palette.get_data().to_color_array()[2]
	var output_size := outputs[0].get_size() if not outputs.is_empty() and outputs[0] != null else Vector2i.ZERO
	_expect(output_size == template_size and not data.doorways.is_empty() and data.doorways.keys().all(
		func(cell: Vector2i) -> bool:
			var wrapped := Vector2i(cell.x % output_size.x, cell.y % output_size.y)
			return data.walkable_cells.has(cell) and outputs[0].get_pixelv(wrapped).is_equal_approx(marked_door_color)
	), "the shipped template opens marked doorways aligned with the shifted layout")

	var tiles := main.get_node("World/TileController") as TileController
	_check_doorway_art(tiles, data)
	var hero := main.get_node("World/Characters/Hero") as ExplorationCharacter
	var world_entities := main.get_node("World/WorldEntities")
	_expect(tiles.model.is_walkable(data.exit_cell) and tiles.model.occupant_at(data.player_spawn) == hero,
		"the live world uses the generated floor and starting position")
	_expect(world_entities._npcs.size() == 3
		and world_entities._encounters.size() == data.encounter_cells.size()
		and world_entities._boss == null and world_entities._exit_cell == data.exit_cell,
		"the first floor spawns dialogue, regular encounters, and a marked exit")
	_check_solo_opening_route(main, "seed %d" % seed_override)
	_check_encounter_spacing(data)
	for cell in data.encounter_cells:
		_expect(_uses_hostile_art(world_entities._encounters.get(cell))
			and tiles.model.occupant_at(cell) == world_entities._encounters.get(cell),
			"generated encounter %s shows hostile art and occupies its cell" % cell)
	print("Seed %d: %d floor cells, %d original components" % [
		data.seed_value, data.walkable_cells.size(), data.rooms.size(),
	])
	if seed_override == 11:
		await _walk_through_floors(main, data, hero)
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
	PartyManager.reset()
	var main := MAIN.instantiate()
	var loader := main.get_node("World/DungeonLoader") as DungeonLoader
	loader.template = null
	add_child(main)
	if loader.is_generating:
		await loader.generation_finished
	var start := main.get_node("UI/Menus/MainMenu/Box/VBox/Start") as Button
	_expect(not loader.is_generating and not main.get_node("World").visible,
		"failed generation settles at a hidden world")
	start.pressed.emit()
	_expect(GameManager.is_state(GameManager.State.EXPLORATION)
		and main.get_node("World").visible and GameManager.current_dungeon == null,
		"Start reveals the authored fallback when generation has failed")
	var world_entities := main.get_node("World/WorldEntities")
	var fallback := DungeonData.new()
	for cell: Vector2i in world_entities._npcs:
		var body: ExplorationCharacter = world_entities._npcs[cell]
		fallback.npc_spawns.append({"id": body.get_meta(&"npc_id"), "cell": cell})
	_check_solo_opening_route(main, "authored fallback")
	await _recruit_starting_party(main, fallback)
	main.queue_free()


func _check_solo_opening_route(main: Node, layout: String) -> void:
	var world_entities := main.get_node("World/WorldEntities")
	var hero := main.get_node("World/Characters/Hero") as ExplorationCharacter
	var mover := main.get_node("World/UnitMover") as UnitMover
	var grid := Pathfinder.get_grid()
	var can_reach_encounter := false
	for encounter_cell: Vector2i in world_entities._encounters:
		for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var trigger := encounter_cell + direction
			if trigger == hero.cell or world_entities._npcs.has(trigger):
				continue
			var route := mover._find_route(hero.cell, trigger, grid)
			if route.size() < 2:
				continue
			var group := AggroQuery.find_group(trigger, world_entities._hostiles,
				world_entities._sight_grid(), world_entities.aggro_range, world_entities.join_range)
			if not group.is_empty():
				can_reach_encounter = true
				break
		if can_reach_encounter:
			break
	_expect(world_entities._npcs.size() == 3 and PartyManager.members.size() == 1 and can_reach_encounter,
		"%s has a walking route to an encounter with every recruit still on the map" % layout)


func _walk_through_floors(main: Node, data: DungeonData, hero: ExplorationCharacter) -> void:
	var world_entities := main.get_node("World/WorldEntities")
	var mover := main.get_node("World/UnitMover") as UnitMover
	var rig := main.get_node("World/CameraRig") as CameraRig
	var camera := rig.get_node("Camera3D") as Camera3D
	var tiles := main.get_node("World/TileController") as TileController
	var combat := main.get_node("Combat")
	mover.seconds_per_step = 0.001
	rig.follow_damping = 0.0
	combat.pace_to_animations = false
	var encounters: Array[Dictionary] = []
	var record := func(payload: Dictionary) -> void: encounters.append(payload)
	EventBus.encounter_started.connect(record)
	var initial_view := get_viewport().get_visible_rect()
	var exit_pointer := _screen_position(camera, data.exit_cell)
	_expect(not initial_view.has_point(exit_pointer), "the exit starts beyond the initial viewport")
	var party_follow := main.get_node("World/PartyFollow") as PartyFollow
	# Give the traversal fixture a full party that starts within marching distance.
	# The shipped spawn placements are checked separately.
	var generated_spawns := data.npc_spawns
	var starting_spawns: Array[Dictionary] = []
	var steps := PathGrid.new(data.walkable_cells).steps_from([data.player_spawn], {})
	for cell: Vector2i in steps:
		if cell == data.player_spawn or cell == data.exit_cell or data.encounter_cells.has(cell):
			continue
		starting_spawns.append({"id": generated_spawns[starting_spawns.size()]["id"], "cell": cell})
		if starting_spawns.size() == generated_spawns.size():
			break
	data.npc_spawns = starting_spawns
	GameManager.load_dungeon(data)
	await _recruit_starting_party(main, data)
	data.npc_spawns = generated_spawns
	_expect(party_follow.followers.size() == 3, "all three recruits follow before traversal")
	var roster := PartyManager.members.duplicate()
	var recruit := party_follow.followers[0] if not party_follow.followers.is_empty() else null
	# Where the line stood before anyone walked. A follower that never moves still sits on a
	# distinct cell and still belongs to the roster, so the later checks cannot tell it apart
	# from one that trailed the hero across the floor.
	var start_cells: Array[Vector2i] = []
	for follower: Node in party_follow.followers:
		start_cells.append(follower.cell)
	var checked_trail := false
	for target in data.encounter_cells:
		# A pull can take this marker along with an earlier group
		if not world_entities._encounters.has(target):
			continue
		await _walk_until_pulled(main, data, target, hero)
		_expect(GameManager.is_state(GameManager.State.COMBAT) and hero.cell != target
			and world_entities._pending_group.has(world_entities._encounters.get(target)),
			"normal movement pulls encounter %s from another cell (state %s, hero on %s)"
			% [target, GameManager.State.keys()[GameManager.current_state], hero.cell])
		if not GameManager.is_state(GameManager.State.COMBAT):
			return
		if target == data.encounter_cells[0]:
			var opening: Dictionary = encounters[0] if encounters.size() == 1 else {}
			var opening_enemies: Array = opening.get("enemies", [])
			_expect(encounters.size() == 1 and EncounterData.payload_in_place(opening)
				and opening_enemies.size() == 1
				and opening_enemies[0].get("character") == EncounterData.SLIME_CHARACTER
				and opening_enemies[0].get("cell") == target,
				"the first fight places the original single Slime on its dungeon marker")
			var battlefield := combat.get_node(^"Battlefield") as Battlefield
			var combat_view := combat.get_node(^"CombatView") as CombatView
			_expect(Pathfinder.get_grid() == tiles.model and battlefield.model == null
				and combat_view.overlay.model == tiles.model and combat_view.cursor.grid_override == tiles.model,
				"the in-place fight picks cells and draws highlights on the dungeon grid")
			_expect(camera.is_current() and combat_view.camera() == camera
				and rig.bounds == tiles.model.rect and rig.follow_target() == combat.get_node(^"CombatCameraAnchor"),
				"in-place combat keeps the world camera and dungeon bounds, following the fight")
			GameManager.request_pause()
			GameManager.resume_from_pause()
			_expect(camera.is_current() and rig.follow_target() == combat.get_node(^"CombatCameraAnchor"),
				"pausing and resuming keeps the same in-place fight camera")
			checked_trail = true
			var moved := 0
			var trailing := 0
			# Followers walk a cell apart in marching order, so the last one is at most
			# followers.size() cells back, plus a cell of slack for a walk cut short by combat.
			var reach := party_follow.followers.size() + 1
			for i in party_follow.followers.size():
				var follower: Node = party_follow.followers[i]
				if follower.cell != start_cells[i]:
					moved += 1
				if PathGrid.distance(follower.cell, hero.cell) <= reach:
					trailing += 1
			_expect(moved == party_follow.followers.size(),
				"every recruit left its pickup cell while the hero crossed the floor (%d of %d)"
				% [moved, party_follow.followers.size()])
			_expect(trailing == party_follow.followers.size(),
				"and is still within %d cells of the hero at the fight (%d of %d)"
				% [reach, trailing, party_follow.followers.size()])
		combat._finish(true, false)
		await get_tree().process_frame
		_expect(camera.is_current() and rig.follow_target() == main.get_node(^"World/PartyCameraAnchor") and rig.bounds == tiles.model.rect,
			"returning from combat restores the world camera, hero tracking, and dungeon bounds")

	_expect(checked_trail, "the traversal reached the first encounter, so the trail was checked")

	var loader := main.get_node("World/DungeonLoader") as DungeonLoader
	var exit_focus := rig.focus
	await _walk_to(main, data, data.exit_cell, hero)
	if loader.is_generating:
		await loader.generation_finished
	var final_floor := GameManager.current_dungeon as DungeonData
	_expect(final_floor != data and final_floor.seed_value != data.seed_value
		and final_floor.walkable_cells != data.walkable_cells,
		"walking onto the marked exit replaces the layout during exploration")
	if final_floor == data:
		return
	_expect(PartyManager.members == roster and party_follow.followers.has(recruit)
		and recruit.cell != hero.cell and tiles.model.occupant_at(recruit.cell) == recruit,
		"the recruit and party roster carry over on distinct cells")
	_expect(final_floor.exit_cell.x < 0 and tiles.model.is_walkable(final_floor.boss_cell)
		and hero.cell == final_floor.player_spawn and camera.is_current()
		and rig.bounds == tiles.model.rect and rig.follow_target() == main.get_node(^"World/PartyCameraAnchor")
		and not rig.focus.is_equal_approx(exit_focus),
		"the camera follows Hero into the distinct final floor")
	var template_size := Vector2i(loader.map_width, loader.map_height)
	_check_layout(final_floor, template_size)
	_check_shifted_footprint(final_floor, template_size)
	_check_encounter_spacing(final_floor)
	# Carrying over onto the new floor is not the same as still following on it: PartyFollow
	# restarts on grid_ready, so a line that never picks the leader back up stands where the
	# floor change left it while the hero walks away.
	var landed_cells: Array[Vector2i] = []
	for follower: Node in party_follow.followers:
		landed_cells.append(follower.cell)
	var checked_second_floor := false
	for target in final_floor.encounter_cells:
		if not world_entities._encounters.has(target):
			continue
		await _walk_until_pulled(main, final_floor, target, hero)
		if not checked_second_floor:
			checked_second_floor = true
			var moved := 0
			var trailing := 0
			var reach := party_follow.followers.size() + 1
			for i in party_follow.followers.size():
				var follower: Node = party_follow.followers[i]
				if follower.cell != landed_cells[i]:
					moved += 1
				if PathGrid.distance(follower.cell, hero.cell) <= reach:
					trailing += 1
			var placed := ""
			for i in party_follow.followers.size():
				var f: Node = party_follow.followers[i]
				placed += " [%s landed %s now %s d=%d]" % [
					f.name, landed_cells[i], f.cell, PathGrid.distance(f.cell, hero.cell)
				]
			_expect(moved == party_follow.followers.size(),
				"every recruit follows the hero on the second floor too (%d of %d moved), hero %s:%s"
				% [moved, party_follow.followers.size(), hero.cell, placed])
			_expect(trailing == party_follow.followers.size(),
				"and stays within %d cells of them there (%d of %d)"
				% [reach, trailing, party_follow.followers.size()])
		if not GameManager.is_state(GameManager.State.COMBAT):
			_expect(false, "normal movement reaches the final floor encounters")
			return
		combat._finish(true, false)
		await get_tree().process_frame
	var cleared_regulars: bool = world_entities._encounters.is_empty()
	await _walk_to(main, final_floor, final_floor.boss_cell, hero)
	var pulled_boss: bool = GameManager.is_state(GameManager.State.COMBAT) and hero.cell != final_floor.boss_cell \
		and world_entities._pending_group.has(world_entities._boss)
	if pulled_boss:
		combat._finish(true, true)
	EventBus.encounter_started.disconnect(record)
	_expect(cleared_regulars and pulled_boss and encounters[-1].get("is_boss", false)
		and GameManager.is_state(GameManager.State.VICTORY),
		"normal movement clears every regular encounter, then reaches the final boss and winning declares victory")
	GameManager.change_state(GameManager.State.MAIN_MENU)


func _recruit_starting_party(main: Node, data: DungeonData) -> void:
	await get_tree().process_frame
	var rig := main.get_node("World/CameraRig") as CameraRig
	var camera := rig.get_node("Camera3D") as Camera3D
	var hero := main.get_node("World/Characters/Hero") as ExplorationCharacter
	var mover := main.get_node("World/UnitMover") as UnitMover
	var dialogue := main.get_node("DialogueRunner")
	# Put each recruit in view without affecting the follower traversal that uses this fixture.
	rig.follow(null)
	for npc in data.npc_spawns:
		rig.focus = IsoMetrics.cell_to_world(npc["cell"])
		await get_tree().process_frame
		_click_world(camera, npc["cell"])
		_expect(GameManager.is_state(GameManager.State.DIALOGUE),
			"%s can be recruited by clicking when in view" % npc["id"])
		dialogue.choose_recruit()
	_expect(PartyManager.members.size() == 4 and mover.selected() == hero,
		"the hero stays selected while the optional recruits join")
	rig.follow(hero, true)
	await get_tree().process_frame


func _walk_to(main: Node, data: DungeonData, target: Vector2i, hero: ExplorationCharacter) -> void:
	var mover := main.get_node("World/UnitMover") as UnitMover
	var camera := main.get_node("World/CameraRig/Camera3D") as Camera3D
	var input := main.get_node("InputController") as InputController
	while hero.cell != target and GameManager.current_dungeon == data \
			and GameManager.is_state(GameManager.State.EXPLORATION):
		var grid := Pathfinder.get_grid()
		var path := mover._find_route(hero.cell, target, grid)
		var next: Variant = _visible_waypoint(camera, grid, path, mover.max_walk_steps)
		if next == null:
			_expect(false, "there is visible floor to click on the route to %s" % target)
			break
		_click_world(camera, next)
		await mover.move_finished
		await get_tree().process_frame


## Walks at an encounter, winning any other group's fight on the way, until one pulls it or the walk ends
func _walk_until_pulled(main: Node, data: DungeonData, target: Vector2i, hero: ExplorationCharacter) -> void:
	var world_entities := main.get_node("World/WorldEntities")
	var combat := main.get_node("Combat")
	var body: ExplorationCharacter = world_entities._encounters.get(target)
	while true:
		await _walk_to(main, data, target, hero)
		if not GameManager.is_state(GameManager.State.COMBAT) or world_entities._pending_group.has(body):
			return
		combat._finish(true, false)
		await get_tree().process_frame


func _click_world(camera: Camera3D, cell: Vector2i) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = _screen_position(camera, cell)
	click.pressed = true
	get_viewport().push_input(click, true)


func _screen_position(camera: Camera3D, cell: Vector2i) -> Vector2:
	var viewport_size := get_viewport().get_visible_rect().size
	return IsoMetrics.camera_to_screen(camera.unproject_position(IsoMetrics.cell_to_world(cell)), viewport_size)


func _visible_waypoint(camera: Camera3D, grid: GridModel, path: Array[Vector2i], max_steps: int) -> Variant:
	var viewport := get_viewport().get_visible_rect().grow(-16.0)
	for i in range(mini(path.size() - 1, max_steps), 0, -1):
		var cell := path[i]
		if not viewport.has_point(_screen_position(camera, cell)):
			continue
		if not grid.is_occupied(cell):
			return cell
	return null


func _check_layout(data: DungeonData, dimensions: Vector2i) -> void:
	var bounds := Rect2i(Vector2i.ZERO, dimensions * 2)
	var grid := PathGrid.new(data.walkable_cells)
	var distances := grid.steps_from([data.player_spawn], {})
	_expect(grid.is_walkable(data.player_spawn) and distances.size() == data.walkable_cells.size(),
		"all generated floor is reachable from its spawn with no duplicate cells")
	_expect(data.walkable_cells.all(func(cell: Vector2i) -> bool: return bounds.has_point(cell)),
		"all generated floor stays inside the shifted bounds")
	var final_cell := data.exit_cell if data.exit_cell.x >= 0 else data.boss_cell
	_expect(distances.get(final_cell, -1) == distances.values().max(),
		"the exit or boss is at maximum reachable distance from spawn")
	var markers: Array[Vector2i] = [data.player_spawn, final_cell]
	markers.append_array(data.encounter_cells)
	for npc in data.npc_spawns:
		markers.append(npc["cell"])
	var seen: Dictionary[Vector2i, bool] = {}
	for cell in markers:
		if distances.has(cell):
			seen[cell] = true
	_expect(data.npc_spawns.size() == 3 and data.encounter_cells.size() >= 2
		and seen.size() == markers.size(), "all generated markers are distinct and reachable")
	var floor_depth: int = distances[final_cell]
	if floor_depth >= 24 and data.npc_spawns.size() == 3:
		var rook_depth: int = distances[data.npc_spawns[0]["cell"]]
		var mira_depth: int = distances[data.npc_spawns[1]["cell"]]
		var vella_depth: int = distances[data.npc_spawns[2]["cell"]]
		var minimum_spacing := floori(floor_depth * 0.25)
		_expect(rook_depth <= 3 and mira_depth - rook_depth >= minimum_spacing
			and vella_depth - mira_depth >= minimum_spacing,
			"recruits are spread across the floor, with Rook near the start")


func _check_shifted_footprint(data: DungeonData, dimensions: Vector2i) -> void:
	var low := data.walkable_cells[0]
	var high := low
	for cell in data.walkable_cells:
		low = low.min(cell)
		high = high.max(cell)
	var span := high - low + Vector2i.ONE
	var unshifted := Rect2i(Vector2i.ZERO, dimensions)
	var has_shifted := data.walkable_cells.any(func(cell: Vector2i) -> bool:
		return not unshifted.has_point(cell)
	)
	print("Seed %d footprint: origin=%s span=%s walkable=%d" % [
		data.seed_value, low, span, data.walkable_cells.size(),
	])
	_expect(has_shifted, "shifted rooms extend outside the unshifted %s square" % dimensions)
	_expect(span != dimensions and (span.x != span.y or data.walkable_cells.size() < span.x * span.y),
		"shifted layout forms an irregular non-square footprint")


## Fights spread evenly over the whole floor in walking order from spawn, past the cells nearest it
func _check_encounter_spacing(data: DungeonData) -> void:
	var count := data.encounter_cells.size()
	_expect(count > DungeonLoader.MIN_REGULAR_ENCOUNTERS and count <= DungeonLoader.MAX_REGULAR_ENCOUNTERS,
		"the full-size dungeon floor has more regular encounters than the minimum, up to the cap (%d)" % count)
	var order := PathGrid.new(data.walkable_cells).steps_from([data.player_spawn], {}).keys()
	# Clearance edge and floor end as bookends, so the first and last fights get the same spacing
	var positions: Array[int] = [DungeonLoader.SPAWN_CLEAR_CELLS]
	for cell in data.encounter_cells:
		positions.append(order.find(cell))
	positions.append(order.size())
	for i in range(1, positions.size()):
		_expect(positions[i] - positions[i - 1] >= DungeonLoader.TARGET_ENCOUNTER_SPACING,
			"regular encounters sit at least %d floor cells apart in walking order, past the spawn clearance"
			% DungeonLoader.TARGET_ENCOUNTER_SPACING)


func _expect(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error(message)
