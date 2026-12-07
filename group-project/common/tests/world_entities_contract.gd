extends Node

const MAIN := preload("res://common/scenes/main.tscn")

var _failures := 0
var _fights: Array[Dictionary] = []


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	get_tree().create_timer(5.0).timeout.connect(func() -> void:
		push_error("World entities contract timed out")
		get_tree().quit(1)
	)
	var main := MAIN.instantiate()
	add_child(main)
	var world := main.get_node("World")
	var input := main.get_node("InputController") as InputController
	var mover := world.get_node("UnitMover") as UnitMover
	var world_entities := world.get_node("WorldEntities")
	# Pin the aggro trigger to adjacency for this suite (#182, #184). Two constraints meet
	# here: the fixtures below are open rooms a few cells wide, so the shipped `aggro_range`
	# of 5 pulls a fight part-way through walks these checks need to finish; and #184 now
	# stands every hostile on its own cell, so the hero can no longer finish a walk *onto* a
	# trigger and the old exact-cell click would wait forever. Range 1 with no chaining lets
	# a check start one fight on purpose by walking beside one hostile. Aggro's real ranges
	# and its chaining are covered by `tests/test_ai_runner.gd` and
	# `common/tests/world_routes_contract.gd`.
	world_entities.aggro_range = 1
	world_entities.join_range = 0
	var tiles := world.get_node("TileController") as TileController
	var hero := world.get_node("Characters/Hero") as ExplorationCharacter
	var party_follow := world.get_node("PartyFollow") as PartyFollow
	var dialogue := main.get_node("DialogueRunner")
	var combat := main.get_node("Combat")
	combat.pace_to_animations = false # This contract forces outcomes independently of animation timing.
	mover.seconds_per_step = 0.01
	EventBus.encounter_started.connect(func(payload: Dictionary) -> void: _fights.append(payload))

	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	await get_tree().process_frame
	var guidance := world_entities.get_node(^"EncounterGuidance")
	var hero_name := PartyManager.HERO.display_name
	var unchecked: Array[bool] = [false, false, false]
	_expect(guidance.visible and guidance._checklist == unchecked
		and guidance._check_labels[0].text.contains("Select %s" % hero_name)
		and guidance.route.is_empty(),
		"the opening objective shows the checklist and hides the route")
	_expect(guidance._check_labels[1].text.contains("Q or E")
		and guidance._check_icons[0].texture.region == TurnOrderBar.WAITING_REGION,
		"the opening checklist teaches rotation and uses the waiting icon from combat art")
	var start_cell := hero.cell
	var destination := start_cell + Vector2i.DOWN
	_expect(tiles.model.is_walkable(destination), "the movement fixture can normally be entered")
	_click(input, destination)
	await get_tree().process_frame
	_expect(hero.cell == start_cell and not mover.is_walking(hero)
		and not mover.walk(hero, destination),
		"the tutorial blocks click movement and direct walks before selection")
	_click(input, hero.cell)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(mover.selected() == hero and not mover.tutorial_movement_locked
		and not guidance.route.is_empty() and PartyManager.members.size() == 1,
		"selecting the solo hero unlocks movement and reveals the trail before any conversations")
	_expect(guidance._checklist[0] and guidance._check_icons[0].texture.region == TurnOrderBar.DONE_REGION,
		"selecting the hero checks off the task with the existing artwork")
	_click(input, destination)
	await get_tree().create_timer(0.1).timeout
	_expect(hero.cell == destination, "the solo hero can walk with both camera steps incomplete")
	_click(input, start_cell)
	await get_tree().create_timer(0.1).timeout
	var rig := world.get_node("CameraRig") as CameraRig
	var original_yaw := rig.yaw_steps
	var original_zoom := rig.zoom
	# Zoom in, not out: #199 locks the zoom-out direction at the default during play, so a
	# zoom-out request at the default zoom is refused and never emits `zoom_changed`. The
	# checklist item this ticks is "scroll to zoom", which either direction satisfies.
	input.camera_zoom_requested.emit(1)
	input.camera_rotate_requested.emit(1)
	await rig.yaw_landed
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(guidance._checklist.is_empty() and not guidance._panel.visible
		and guidance.get_node(^"GroundTrail").visible and not guidance.route.is_empty()
		and not mover.tutorial_movement_locked,
		"finishing the camera steps hides the checklist panel and keeps the ground trail")
	rig.yaw_steps = original_yaw
	rig.zoom = original_zoom
	_check_class_art(hero, "hero")
	_check_class_art(world_entities._npcs[Vector2i(11, 6)], "archer")
	_check_class_art(world_entities._npcs[Vector2i(13, 6)], "healer")
	_check_class_art(world_entities._npcs[Vector2i(14, 8)], "mage")
	await _check_edge_tags(world_entities, hero, world_entities._npcs[Vector2i(11, 6)],
		world_entities._npcs[Vector2i(14, 8)])
	_expect(world_entities._encounters.size() == 2, "the authored floor has two regular encounters")
	for encounter_marker in world_entities._encounters.values():
		_check_class_art(encounter_marker, "m_enemy")
	_check_class_art(world_entities._boss, "m_enemy")
	_expect(world_entities._boss.artwork_scale > 1.0, "the boss has a larger exploration sprite")
	var mixed := EncounterData.spitter_pack()
	var solo_pool := EncounterData.regular_pool().slice(0, 3)
	_expect(mixed.id == &"spitter_pack" and mixed.enemies.size() == 2
		and mixed.enemies.any(func(enemy: Dictionary) -> bool:
			return enemy.get("character") == EncounterData.SPITTER_CHARACTER)
		and solo_pool.any(func(encounter: EncounterData) -> bool: return encounter.id == mixed.id),
		"the named fallback adds a Spitter and is eligible for a solo hero")
	var marker := world_entities._encounters.values()[0] as ExplorationCharacter
	var marker_label := world_entities._labels[marker] as Label
	_expect(marker_label.theme_type_variation == &"WorldLabel"
		and not marker_label.has_theme_font_size_override(&"font_size")
		and marker_label.get_theme_constant(&"outline_size") == 3,
		"world markers inherit their font size and outline from the theme")
	_click(input, Vector2i(11, 6))
	_expect(GameManager.is_state(GameManager.State.DIALOGUE), "preview Rook opens dialogue")
	dialogue.advance()
	dialogue.choose(1)
	dialogue.advance()
	dialogue.choose(1)
	_expect(GameManager.is_state(GameManager.State.COMBAT) and _fights.size() == 1,
		"turning a tutorial recruit down is a real choice, so it starts a fight with them")
	# Leave that fight unresolved, so Rook stays on the map to recruit below
	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(world_entities._npcs.has(Vector2i(11, 6)) and not mover.tutorial_movement_locked,
		"an unfinished fight keeps Rook on the map and movement unlocked")
	# Loading the next floor hides the checklist, which once stopped the update partway with an untyped empty list
	var no_route: Array[Vector2i] = []
	var checked: Array[bool] = [true, false, false]
	var exit := hero.cell + Vector2i.DOWN
	guidance.update_route(no_route, "", exit, true, "", checked, true)
	_expect(guidance._checklist.is_empty() and guidance._panel.visible
		and guidance._instructions.text.contains("Generating Floor 2"),
		"floor loading opens the panel without bringing back the checklist")
	var no_checklist: Array[bool] = []
	guidance.update_route(no_route, "", exit, false, "", no_checklist, true)
	await get_tree().process_frame
	_expect(guidance._panel.visible and guidance._instructions.text.contains("Exit to Floor 2")
		and guidance._exit_label.visible,
		"the exit prompt and marker remain available after the checklist ends")
	# The counts below start from the first fight after the tutorial
	_fights.clear()
	_click(input, Vector2i(11, 6))
	dialogue.choose_recruit()
	_expect(PartyManager.members.size() == 2, "recruitment adds Rook to the party")
	_expect(party_follow.followers.size() == 2, "recruited Rook follows the hero")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(guidance._checklist.is_empty(), "optional recruitment does not reopen the checklist")
	_click(input, Vector2i(11, 6))
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "recruited Rook no longer triggers dialogue")
	_click(input, Vector2i(13, 6))
	dialogue.choose_recruit()
	_expect(party_follow.followers.size() == 3, "recruited Mira follows the hero")
	_check_class_art(party_follow.followers[-1], "healer")
	var partial := DungeonData.new()
	partial.walkable_cells = [Vector2i.ZERO, Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)]
	partial.player_spawn = Vector2i(1, 0)
	partial.encounter_cells = [Vector2i(2, 2)]
	GameManager.load_dungeon(partial)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(world.get_node_or_null("Characters/Boss") == null,
		"partial dungeon data does not add a boss at its default coordinate")
	var parking: Array[Vector2i] = []
	for follower in party_follow.followers:
		parking.append(follower.cell)
	_expect(parking.size() == 2 and parking[0] != parking[1]
		and not parking.has(partial.player_spawn) and not parking.has(partial.encounter_cells[0]),
		"both followers park in distinct reachable cells without using the encounter")
	_expect(world_entities._encounters.size() == 1, "an authored encounter list remains authoritative")
	_expect(mover.selected() == null and guidance.route.is_empty(),
		"the trail stays hidden while the hero is deselected")
	_click(input, hero.cell)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(guidance.visible and guidance.route == [Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)],
		"the trail appears after selection and bends around the wall")
	_expect(not mover.tutorial_movement_locked, "movement unlocks after completing the tutorial")
	var ground := guidance.get_node(^"GroundTrail") as MeshInstance3D
	_expect(ground.visible and ground.mesh != null
		and (ground.material_override as ShaderMaterial).shader == GridOverlay.OVERLAY_SHADER,
		"the route renders with the depth-tested world overlay material")
	var vertices: PackedVector3Array = ground.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = ground.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var cue_cells: Array[Vector2i] = []
	for vertex in vertices:
		var cell := IsoMetrics.world_to_cell(vertex)
		if not cue_cells.has(cell):
			cue_cells.append(cell)
	_expect(cue_cells == [Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)]
		and Array(vertices).all(func(vertex: Vector3) -> bool: return is_equal_approx(vertex.y, GridOverlay.LIFT)),
		"the arrow geometry follows the route on the floor and stays out of wall cells")
	_expect(is_equal_approx(colors[0].a, 1.0) and colors[-1].a < colors[0].a,
		"world-space arrows fade by route distance")
	_expect(not guidance._instructions.text.contains("adventurers"),
		"a floor without available recruits shows only the directions to the fight")
	var blocker := party_follow.followers[0] as ExplorationCharacter
	blocker.cell = Vector2i(1, 2)
	mover.seconds_per_step = 0.15
	mover.step(blocker, Vector2i(1, 1))
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(not guidance.visible, "the trail does not route through a stepping ally in a narrow passage")
	await get_tree().create_timer(0.2).timeout
	_expect(guidance.visible and guidance.route.has(blocker.cell),
		"the trail refreshes when that ally finishes stepping and can yield")
	mover.seconds_per_step = 0.01

	var terrain := DungeonData.new()
	for x in range(7):
		terrain.walkable_cells.append(Vector2i(x, 0))
	GameManager.load_dungeon(terrain)
	await get_tree().process_frame
	_expect(world_entities._encounters.has(Vector2i(4, 0))
		and world_entities._encounters.has(Vector2i(5, 0)) and world_entities._boss.cell == Vector2i(6, 0),
		"terrain-only layouts have two distinct encounters before the boss when space permits")

	var data := DungeonData.new()
	data.seed_value = 1
	for y in range(3):
		for x in range(8):
			data.walkable_cells.append(Vector2i(x, y))
	data.player_spawn = Vector2i(1, 1)
	data.npc_spawns = [{"id": &"mira", "cell": Vector2i(2, 0)}, {"id": &"vella", "cell": Vector2i(5, 0)}]
	# (4, 0) rather than (4, 1): the leader-only walk below crosses row 1, and an encounter
	# there sits one cell off that path, which now pulls a fight mid-walk.
	data.encounter_cells = [Vector2i(4, 0), Vector2i(6, 1)]
	data.boss_cell = Vector2i(7, 1)
	data.exit_cell = Vector2i(7, 0)
	GameManager.load_dungeon(data)
	await get_tree().process_frame

	_expect(tiles.model.occupant_at(data.player_spawn) == hero, "hero registers at the authored spawn")
	_expect(party_follow.followers.size() == 2 and tiles.model.has_occupant(party_follow.followers[0])
		and tiles.model.has_occupant(party_follow.followers[1]),
		"both recruited followers are placed and the placeholder follower is removed")
	_expect(world.get_node_or_null("Characters/Enemy") == null, "the placeholder enemy is removed")
	var fight_label := world_entities._labels[world_entities._encounters[data.encounter_cells[0]]] as Label
	for cell in data.encounter_cells:
		_check_class_art(world_entities._encounters[cell], "m_enemy")
		# #184 puts every hostile on the occupancy model, so the party stops walking through
		# them. The trigger cell is the hostile standing on it, which is the opposite of what
		# this check asked for before the roster existed.
		_expect(tiles.model.is_occupied(cell), "a regular encounter stands on its own trigger cell")
	_check_class_art(world_entities._boss, "m_enemy")
	_expect(tiles.model.is_occupied(data.boss_cell), "the boss stands on its own trigger cell")
	_expect(world_entities._labels[hero].text == "%s (You)" % hero_name and fight_label.text == "Fight",
		"the hero and encounter use distinct world labels")
	await _check_leader_only_input(mover, hero, party_follow.followers)
	GameManager.load_dungeon(data)
	await get_tree().process_frame

	_click(input, Vector2i(5, 0))
	_expect(GameManager.is_state(GameManager.State.DIALOGUE), "generated Vella opens dialogue")
	dialogue.advance()
	dialogue.choose(1)
	_expect(GameManager.is_state(GameManager.State.COMBAT), "choosing to fight Vella starts combat")
	var vella := CharacterDefinition.find(&"vella")
	var hostile_vella: Character = combat._enemies[0] if combat._enemies.size() == 1 else null
	_expect(vella != null and hostile_vella != null and hostile_vella.data.id == vella.id
		and hostile_vella.data.stats == vella.stats and hostile_vella.data.visual == vella.visual
		and is_instance_valid(hostile_vella.visuals), "hostile Vella keeps her stats and mounted visual")
	combat._finish(true)
	await get_tree().process_frame
	_expect(not tiles.model.is_occupied(Vector2i(5, 0)), "a defeated NPC is removed from the grid")
	_click(input, Vector2i(5, 0))
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "defeated Vella can no longer open dialogue")

	_click(input, hero.cell)
	_click(input, Vector2i(4, 1))
	await mover.move_finished
	_expect(GameManager.is_state(GameManager.State.COMBAT) and hero.cell == Vector2i(4, 1),
		"the route stops when the hero steps within sight of an encounter")
	_expect(_fights.size() == 2 and _fights[1]["id"] == EncounterData.slime_default().id
		and _fights[1]["enemies"].size() == 1
		and _fights[1]["enemies"][0]["character"] == EncounterData.SLIME_CHARACTER
		and _fights[1]["enemies"][0].get("cell") == data.encounter_cells[0]
		and not _fights[1].get("party_cells", []).is_empty()
		and _fights[1]["party_cells"][0] == hero.cell
		and _fights[1].get("blocked_cells", []).has(data.boss_cell)
		and main.get_node("World").visible,
		"the first regular fight is the original single Slime even after an NPC fight")
	_expect(not guidance.visible and not ground.visible, "the exploration trail hides during combat")
	var first_hostile: ExplorationCharacter = world_entities._encounters[data.encounter_cells[0]]
	var idle_hostile: ExplorationCharacter = world_entities._encounters[data.encounter_cells[1]]
	var original_hero_cell := hero.cell
	var follower := party_follow.followers[0] as ExplorationCharacter
	var original_follower_cell := follower.cell
	_expect(not hero.visible and not follower.visible and not first_hostile.visible
		and not tiles.model.has_occupant(hero) and not tiles.model.has_occupant(follower)
		and not tiles.model.has_occupant(first_hostile)
		and tiles.model.occupant_at(idle_hostile.cell) == idle_hostile,
		"in-place fighters replace the exploration bodies while the idle hostile stays on the grid")
	combat._finish(false)
	_expect(GameManager.is_state(GameManager.State.GAME_OVER), "defeat enters Game Over")
	_expect(hero.visible and follower.visible and first_hostile.visible
		and tiles.model.occupant_at(original_hero_cell) == hero
		and tiles.model.occupant_at(original_follower_cell) == follower,
		"defeat restores the original exploration bodies and cells")
	main.request_retry()
	_expect(_fights.size() == 3 and _fights[1] == _fights[2], "retry starts the original encounter")
	_expect(EncounterData.payload_in_place(_fights[2]) and not hero.visible
		and not tiles.model.has_occupant(hero) and not tiles.model.has_occupant(first_hostile),
		"retry suspends the same exploration bodies")
	var winning_hero_cell := Vector2i(4, 2)
	combat._party[0].cell = winning_hero_cell
	combat._finish(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(not world_entities._encounters.has(data.encounter_cells[0]), "victory removes the encounter marker")
	_expect(hero.visible and hero.cell == winning_hero_cell and tiles.model.occupant_at(hero.cell) == hero
		and follower.visible and follower.cell != hero.cell and tiles.model.occupant_at(follower.cell) == follower,
		"victory restores the party behind the fighter's final hero cell")
	_expect(not mover.tutorial_movement_locked, "winning with an incomplete party keeps movement unlocked")
	var exit_vertices: PackedVector3Array = ground.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] \
		if ground.mesh != null else PackedVector3Array()
	_expect(guidance.route.is_empty() and ground.visible and not exit_vertices.is_empty()
		and Array(exit_vertices).all(func(vertex: Vector3) -> bool:
			return IsoMetrics.world_to_cell(vertex) == data.exit_cell)
		and guidance._instructions.text.contains("Move %s onto Exit to Floor 2" % hero_name),
		"the first regular victory retires the arrows and keeps the exit tile and prompt")

	_click(input, hero.cell)
	# Beside the hostile, not onto it: #184 stands it on its own cell.
	_click(input, Vector2i(5, 1))
	await mover.move_finished
	_expect(GameManager.is_state(GameManager.State.COMBAT) and hero.cell == Vector2i(5, 1),
		"a second ordinary encounter starts through movement")
	var enemy_types := {}
	if _fights.size() == 4:
		for fight in [_fights[1], _fights[3]]:
			for enemy in fight.get("enemies", []):
				var definition := enemy.get("character") as CharacterDefinition
				if definition != null:
					enemy_types[definition.id] = true
	_expect(enemy_types.size() >= 2, "the ordinary encounters expose multiple enemy types")
	combat._finish(true)
	await get_tree().process_frame

	_click(input, hero.cell)
	_click(input, Vector2i(7, 2))
	await mover.move_finished
	_expect(_fights.size() == 5 and _fights[-1].get("is_boss", false)
		and EncounterData.payload_in_place(_fights[-1])
		and not world_entities._boss.visible
		and not tiles.model.has_occupant(world_entities._boss)
		and not hero.visible and main.get_node("World").visible,
		"walking within sight of the boss starts an in-place boss encounter")
	combat._finish(true, true)
	_expect(GameManager.is_state(GameManager.State.VICTORY), "beating the boss reaches Victory")

	# Mid-fight quit (COMBAT -> PAUSE -> MAIN_MENU) and sequential dialogue arena fight after in-place combat.
	GameManager.change_state(GameManager.State.MAIN_MENU)
	GameManager.change_state(GameManager.State.EXPLORATION)
	var followup := DungeonData.new()
	followup.seed_value = 2
	for y in range(3):
		for x in range(8):
			followup.walkable_cells.append(Vector2i(x, y))
	followup.player_spawn = Vector2i(1, 1)
	followup.npc_spawns = [{"id": &"vella", "cell": Vector2i(5, 0)}]
	followup.encounter_cells = [Vector2i(4, 0)]
	followup.boss_cell = Vector2i(7, 1)
	followup.exit_cell = Vector2i(7, 0)
	GameManager.load_dungeon(followup)
	await get_tree().process_frame
	await get_tree().process_frame

	var day_night := main.get_node("DayNightCycle") as DayNightCycle
	var combat_cursor := combat.get_node("CellCursor") as CellCursor
	var combat_view := combat.get_node("CombatView") as CombatView
	var combat_rig := combat.get_node("CameraRig") as CameraRig
	var world_rig := world.get_node("CameraRig") as CameraRig
	var vella_body := world_entities._npcs[Vector2i(5, 0)] as ExplorationCharacter
	var enc_body := world_entities._encounters[Vector2i(4, 0)] as ExplorationCharacter
	_click(input, hero.cell)
	_click(input, Vector2i(4, 1))
	await mover.move_finished
	_expect(GameManager.is_state(GameManager.State.COMBAT)
		and not hero.visible and not enc_body.visible
		and tiles.model.has_occupant(vella_body)
		and not day_night.combat_light.visible
		and combat_cursor.grid_override == tiles.model,
		"in-place fight suspends actors, marks NPC bystander occupancy, and sets in-place lighting/cursor")
	GameManager.request_pause()
	GameManager.change_state(GameManager.State.MAIN_MENU)
	await get_tree().process_frame
	_expect(hero.visible and tiles.model.occupant_at(hero.cell) == hero
		and follower.visible and tiles.model.occupant_at(follower.cell) == follower
		and enc_body.visible and tiles.model.occupant_at(enc_body.cell) == enc_body
		and not tiles.model.has_occupant(vella_body)
		and day_night.combat_light.visible and day_night.combat_environment.environment != null
		and combat_cursor.grid_override == null
		and combat_view._hit_feedback.camera_rig == combat_rig
		and Pathfinder.get_grid() == tiles.model,
		"COMBAT -> PAUSE -> MAIN_MENU restores bodies, occupancy, lighting, HitFeedback, and grid_override")

	# Complete an in-place fight, then immediately trigger an arena dialogue fight.
	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	if mover.selected() != hero:
		_click(input, hero.cell)
	_click(input, Vector2i(4, 2))
	await mover.move_finished
	_click(input, Vector2i(3, 0))
	await mover.move_finished
	_expect(GameManager.is_state(GameManager.State.COMBAT) and combat.in_place,
		"re-entering exploration starts an in-place fight cleanly")
	combat._finish(true)
	await get_tree().process_frame

	_click(input, Vector2i(5, 0))
	_expect(GameManager.is_state(GameManager.State.DIALOGUE), "Vella opens dialogue after an in-place victory")
	dialogue.advance()
	dialogue.choose(1)
	_expect(GameManager.is_state(GameManager.State.COMBAT)
		and not combat.in_place
		and not main.get_node("World").visible
		and Pathfinder.get_grid() == combat.get_node("Battlefield").model
		and get_viewport().get_camera_3d() == combat_rig.get_node("Camera3D")
		and day_night.combat_light.visible and day_night.combat_environment.environment != null
		and combat_view._hit_feedback.camera_rig == combat_rig,
		"sequential dialogue arena fight after an in-place fight switches to arena board, camera, and lighting")
	combat._finish(true)
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.EXPLORATION)
		and main.get_node("World").visible
		and Pathfinder.get_grid() == tiles.model
		and get_viewport().get_camera_3d() == world_rig.get_node("Camera3D")
		and not tiles.model.is_occupied(Vector2i(5, 0)),
		"arena victory returns to exploration with world grid and camera restored")

	print("World entities contract: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _check_edge_tags(world_entities: Node, hero: ExplorationCharacter,
		rook: ExplorationCharacter, vella: ExplorationCharacter) -> void:
	var viewport := get_viewport()
	var bounds := viewport.get_visible_rect()
	var camera := viewport.get_camera_3d()
	var actors := [hero, rook, vella]
	var original: Array[Vector3] = []
	for i in actors.size():
		var actor: ExplorationCharacter = actors[i]
		original.append(actor.global_position)
		var foot := bounds.position + Vector2(26.0, 19.0 + 22.0 * i)
		actor.global_position = camera.project_position(
			IsoMetrics.screen_to_camera(foot, bounds.size), 32.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var tags: Array[Rect2] = []
	for i in actors.size():
		var actor: ExplorationCharacter = actors[i]
		var tag: Label = world_entities._labels[actor]
		_expect(tag.visible and bounds.encloses(tag.get_rect()),
			"%s tag fits beside the upper-left cluster" % tag.text)
		for other in tags:
			_expect(not tag.get_rect().intersects(other), "%s tag is separate from its neighbor" % tag.text)
		tags.append(tag.get_rect())
		actor.global_position = original[i]
	await get_tree().process_frame


func _check_class_art(body: ExplorationCharacter, sheet_prefix: String) -> void:
	var artwork := body.get_node(^"Artwork") as AnimatedSprite2D
	for state in ["idle", "walk"]:
		for facing in ["down", "left", "right", "up"]:
			var clip := StringName("%s_%s" % [state, facing])
			var frame := artwork.sprite_frames.get_frame_texture(clip, 0) as AtlasTexture
			_expect(frame != null and frame.atlas.resource_path.get_file() == "%s_%s.png" % [sheet_prefix, state],
				"%s uses %s art for %s" % [body.name, sheet_prefix, clip])
	# Ending a walk away from the camera must never play the transparent idle padding.
	var frames := artwork.sprite_frames
	var up_frame_count := frames.get_frame_count(&"idle_up")
	_expect(up_frame_count == 4, "%s has four up-facing idle frames" % body.name)
	var first_frame := frames.get_frame_texture(&"idle_up", 0) as AtlasTexture
	if first_frame != null:
		var sheet := first_frame.atlas.get_image()
		for index in up_frame_count:
			var frame := frames.get_frame_texture(&"idle_up", index) as AtlasTexture
			_expect(not sheet.get_region(Rect2i(frame.region)).is_invisible(),
				"%s up-facing idle frame %d contains artwork" % [body.name, index])


func _check_leader_only_input(mover: UnitMover, hero: ExplorationCharacter, followers: Array[Node3D]) -> void:
	if followers.size() != 2:
		return
	var ally := followers[0] as ExplorationCharacter
	var other := followers[1] as ExplorationCharacter
	ally.cell = Vector2i(5, 2)
	other.cell = Vector2i(4, 2)
	var speed := mover.seconds_per_step
	mover.seconds_per_step = 0.15
	_click_visible_cell(hero.cell)
	_click_visible_cell(Vector2i(3, 2))
	await get_tree().process_frame
	_click_visible_cell(ally.cell)
	await get_tree().process_frame
	_expect(mover.selected() == hero and mover.is_walking(hero) and not mover.is_walking(ally),
		"clicking a recruited ally keeps the hero selected and walking")
	while mover.is_walking(hero):
		await get_tree().process_frame
		if hero.cell == ally.cell or hero.cell == other.cell or ally.cell == other.cell:
			_expect(false, "the party never shares a cell while following the hero")
			break
	await get_tree().create_timer(mover.seconds_per_step * 2).timeout
	_expect(hero.cell == Vector2i(3, 2) and ally.cell != Vector2i(5, 2),
		"the hero reaches the clicked destination and the ally follows automatically")
	mover.seconds_per_step = speed


func _click_visible_cell(cell: Vector2i) -> void:
	var viewport := get_viewport()
	var projected := viewport.get_camera_3d().unproject_position(IsoMetrics.cell_to_world(cell))
	var screen := IsoMetrics.camera_to_screen(projected, viewport.get_visible_rect().size)
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = screen
		Input.parse_input_event(click)


func _click(input: InputController, cell: Vector2i) -> void:
	input.cell_selected.emit(cell)


func _expect(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error(message)
