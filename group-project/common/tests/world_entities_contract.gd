extends Node

const MAIN := preload("res://common/scenes/main.tscn")

var _failures := 0
var _fights: Array[Dictionary] = []


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	get_tree().create_timer(15.0).timeout.connect(func() -> void:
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
	world_entities.combat_join_range = 0
	var tiles := world.get_node("TileController") as TileController
	var hero := world.get_node("Characters/Hero") as ExplorationCharacter
	var party_follow := world.get_node("PartyFollow") as PartyFollow
	var dialogue := main.get_node("DialogueRunner")
	var combat := main.get_node("Combat")
	combat.pace_to_animations = false # This contract forces outcomes independently of animation timing.
	# Mid-fight joins stay off until the join checks, since a follower ending a turn beside the next
	# hostile would pull it into the one fight a check starts on purpose
	combat.turn_finished.disconnect(main._on_combat_turn_finished)
	mover.seconds_per_step = 0.01
	EventBus.encounter_started.connect(func(payload: Dictionary) -> void: _fights.append(payload))

	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	await get_tree().process_frame
	var guidance := world_entities.get_node(^"EncounterGuidance")
	var hero_name := PartyManager.HERO.display_name
	var unchecked: Array[bool] = [false, false, false]
	_expect(guidance.visible and guidance._checklist == unchecked
		and guidance._check_labels[0].text.contains("Click a tile")
		and mover.selected() == hero and not guidance.route.is_empty()
		and PartyManager.members.size() == 1,
		"the solo hero starts selected, with the checklist and the trail before any conversations")
	_expect(guidance._check_labels[1].text.contains("Q or E")
		and guidance._check_icons[0].texture.region == TurnOrderBar.WAITING_REGION,
		"the opening checklist teaches rotation and uses the waiting icon from combat art")
	var start_cell := hero.cell
	var destination := start_cell + Vector2i.DOWN
	_expect(tiles.model.is_walkable(destination), "the movement fixture can normally be entered")
	_click(input, destination)
	await mover.move_finished
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(hero.cell == destination, "one click walks the solo hero without selecting them first")
	_expect(guidance._checklist[0] and guidance._check_icons[0].texture.region == TurnOrderBar.DONE_REGION,
		"the first walk checks off the task with the existing artwork")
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
		and guidance.get_node(^"GroundTrail").visible and not guidance.route.is_empty(),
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
	DialogueRoute.drive(dialogue, DialogueRoute.find("res://dialogue/rook.json", "fight"))
	_expect(GameManager.is_state(GameManager.State.COMBAT) and _fights.size() == 1,
		"turning a tutorial recruit down is a real choice, so it starts a fight with them")
	# Leave that fight unresolved, so Rook stays on the map to recruit below
	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(world_entities._npcs.has(Vector2i(11, 6)) and mover.selected() == hero,
		"an unfinished fight keeps Rook on the map and the hero selected")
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
	_expect(mover.selected() == hero, "the hero is selected on a new floor without a click")
	_expect(guidance.visible and guidance.route == [Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 2)],
		"the trail bends around the wall")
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
	await _check_leader_only_input(input, mover, hero, party_follow.followers)
	await _check_ally_takes_the_lead(world, world_entities, input, mover, hero, combat)
	await _check_body_picking(world, world_entities, input, mover, hero)
	GameManager.load_dungeon(data)
	await get_tree().process_frame

	_click(input, Vector2i(5, 0))
	_expect(GameManager.is_state(GameManager.State.DIALOGUE), "generated Vella opens dialogue")
	DialogueRoute.drive(dialogue, DialogueRoute.find("res://dialogue/vella.json", "fight"))
	_expect(GameManager.is_state(GameManager.State.COMBAT), "choosing to fight Vella starts combat")
	var vella := CharacterDefinition.find(&"vella")
	var hostile_vella: Character = combat._enemies[0] if combat._enemies.size() == 1 else null
	_expect(vella != null and hostile_vella != null and hostile_vella.data.id == vella.id
		and hostile_vella.data.stats == vella.stats and hostile_vella.data.visual == vella.visual
		and is_instance_valid(hostile_vella.visuals), "hostile Vella keeps her stats and mounted visual")
	_expect(combat.in_place and hostile_vella != null and hostile_vella.cell == Vector2i(5, 0),
		"a fight chosen in conversation stands on the dungeon, with Vella on her own cell")
	combat._finish(true)
	await get_tree().process_frame
	_expect(not tiles.model.is_occupied(Vector2i(5, 0)), "a defeated NPC is removed from the grid")
	_click(input, Vector2i(5, 0))
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "defeated Vella can no longer open dialogue")

	# This fight closes the party up around (4, 1), which can put a member beside the idle hostile
	# on (6, 1). Since #221 that member pulls it in once the first turn ends, if the enemy goes first.
	# These checks need it left idle for the second fight, so sight is off until then
	var hold_sight := func(_actor: Node) -> void: world_entities.aggro_range = 0
	EventBus.turn_started.connect(hold_sight, CONNECT_ONE_SHOT)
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
	var first_alert := world_entities._labels[first_hostile] as Label
	_expect(first_alert.text == world_entities.ALERT_TEXT and first_alert.visible,
		"aggro shows the ! alert mark over the pulled hostile")
	await get_tree().create_timer(0.1).timeout
	_expect(first_alert.text == world_entities.ALERT_TEXT and first_alert.visible,
		"alert mark stays visible during the alert window")
	combat._finish(false)
	_expect(GameManager.is_state(GameManager.State.GAME_OVER), "defeat enters Game Over")
	_expect(first_alert.text == "Fight" and not first_alert.visible,
		"defeat restores Fight and hides the alert mark")
	_expect(hero.visible and follower.visible and first_hostile.visible
		and tiles.model.occupant_at(original_hero_cell) == hero
		and tiles.model.occupant_at(original_follower_cell) == follower,
		"defeat restores the original exploration bodies and cells")
	main.request_retry()
	_expect(first_alert.text == "Fight" and not first_alert.visible,
		"retry keeps Fight restored and hidden")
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
	_expect(mover.selected() == hero, "the hero is selected again after a win")
	var exit_vertices: PackedVector3Array = ground.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] \
		if ground.mesh != null else PackedVector3Array()
	_expect(guidance.route.is_empty() and ground.visible and not exit_vertices.is_empty()
		and Array(exit_vertices).all(func(vertex: Vector3) -> bool:
			return IsoMetrics.world_to_cell(vertex) == data.exit_cell)
		and guidance._instructions.text.contains("Move onto Exit to Floor 2"),
		"the first regular victory retires the arrows and keeps the exit tile and prompt")

	world_entities.aggro_range = 1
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

	# Mid-fight quit (COMBAT -> PAUSE -> MAIN_MENU) and a sequential arena fight after in-place combat.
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

	# Complete an in-place fight, then a dialogue fight, then an arena fight (the debug path).
	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	_expect(mover.selected() == hero, "the hero is selected again after a menu")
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
	DialogueRoute.drive(dialogue, DialogueRoute.find("res://dialogue/vella.json", "fight"))
	_expect(GameManager.is_state(GameManager.State.COMBAT)
		and combat.in_place
		and main.get_node("World").visible
		and Pathfinder.get_grid() == tiles.model,
		"a dialogue fight after an in-place fight stays on the dungeon")
	combat._finish(true)
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.EXPLORATION)
		and not tiles.model.is_occupied(Vector2i(5, 0)),
		"winning a dialogue fight returns to exploration with the NPC gone")

	# A payload with no cells is the arena, which only the debug keys use now
	EventBus.encounter_started.emit({})
	_expect(GameManager.is_state(GameManager.State.COMBAT)
		and not combat.in_place
		and not main.get_node("World").visible
		and Pathfinder.get_grid() == combat.get_node("Battlefield").model
		and get_viewport().get_camera_3d() == combat_rig.get_node("Camera3D")
		and day_night.combat_light.visible and day_night.combat_environment.environment != null
		and combat_view._hit_feedback.camera_rig == combat_rig,
		"an arena fight after an in-place fight switches to arena board, camera, and lighting")
	combat._finish(true)
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.EXPLORATION)
		and main.get_node("World").visible
		and Pathfinder.get_grid() == tiles.model
		and get_viewport().get_camera_3d() == world_rig.get_node("Camera3D")
		and not tiles.model.is_occupied(Vector2i(5, 0)),
		"arena victory returns to exploration with world grid and camera restored")

	# Corridor encounter spreads the followers out behind the hero, two cells apart, never onto the
	# enemy's cell and never between the hero and the enemy.
	var corridor := DungeonData.new()
	corridor.seed_value = 2
	for x in range(8):
		corridor.walkable_cells.append(Vector2i(x, 0))
	corridor.player_spawn = Vector2i(5, 0)
	corridor.encounter_cells = [Vector2i(7, 0)]
	corridor.boss_cell = Vector2i(0, 0)
	GameManager.load_dungeon(corridor)
	await get_tree().process_frame
	await get_tree().process_frame
	var rook_body := party_follow.followers[0] as ExplorationCharacter
	var mira_body := party_follow.followers[1] as ExplorationCharacter
	rook_body.cell = Vector2i(2, 0)
	mira_body.cell = Vector2i(1, 0)
	party_follow.reset_after_combat()
	_click(input, hero.cell)
	_click(input, Vector2i(6, 0))
	await mover.move_finished
	var expected_corridor_party: Array[Vector2i] = [Vector2i(6, 0), Vector2i(4, 0), Vector2i(2, 0)]
	var corridor_party: Array = _fights[-1].get("party_cells", [])
	_expect(GameManager.is_state(GameManager.State.COMBAT)
		and corridor_party == expected_corridor_party
		and not corridor_party.has(Vector2i(7, 0))
		and corridor_party.all(func(cell: Vector2i) -> bool: return cell.x <= 6),
		"corridor encounter spreads followers out behind the hero without touching the enemy cell, got %s" % [corridor_party])
	combat._finish(true)
	await get_tree().process_frame

	# A two-fighter pack at a dead end keeps the cell beside its marker for its second fighter, rather
	# than an ally spreading onto it and sending the fight to the arena.
	var dead_end := DungeonData.new()
	dead_end.seed_value = 3
	for x in range(4, 10):
		dead_end.walkable_cells.append(Vector2i(x, 0))
	dead_end.player_spawn = Vector2i(6, 0)
	dead_end.encounter_cells = [Vector2i(9, 0)]
	GameManager.load_dungeon(dead_end)
	await get_tree().process_frame
	await get_tree().process_frame
	(party_follow.followers[0] as ExplorationCharacter).cell = Vector2i(5, 0)
	(party_follow.followers[1] as ExplorationCharacter).cell = Vector2i(4, 0)
	party_follow.reset_after_combat()
	var dead_end_body := world_entities._encounters[Vector2i(9, 0)] as ExplorationCharacter
	var dead_end_group: Array = []
	for record in world_entities._hostiles:
		if record.get("body") == dead_end_body:
			record["spec"] = EncounterData.spitter_pack()
			dead_end_group.append(record)
	var dead_end_fight: Dictionary = world_entities._group_payload(dead_end_group)
	var dead_end_party: Array = dead_end_fight.get("party_cells", [])
	var dead_end_enemies: Array[Vector2i] = []
	for spec: Dictionary in dead_end_fight.get("enemies", []):
		dead_end_enemies.append(spec.get("cell", Vector2i(-1, -1)))
	_expect(EncounterData.payload_in_place(dead_end_fight)
		and dead_end_party.size() == PartyManager.members.size()
		and dead_end_party[0] == hero.cell
		and dead_end_enemies == [Vector2i(9, 0), Vector2i(8, 0)]
		and not dead_end_party.has(Vector2i(8, 0)),
		"a dead-end pack keeps its spill cell, so a spread-out party still fights in place")

	# The hero plugs the dead end: the pack's second fighter has nowhere on its own side of the
	# party, so it sits the fight out instead of the fight moving to the arena.
	dead_end.player_spawn = Vector2i(8, 0)
	GameManager.load_dungeon(dead_end)
	await get_tree().process_frame
	await get_tree().process_frame
	(party_follow.followers[0] as ExplorationCharacter).cell = Vector2i(7, 0)
	(party_follow.followers[1] as ExplorationCharacter).cell = Vector2i(6, 0)
	party_follow.reset_after_combat()
	var plugged_body := world_entities._encounters[Vector2i(9, 0)] as ExplorationCharacter
	var plugged_group: Array = []
	for record in world_entities._hostiles:
		if record.get("body") == plugged_body:
			record["spec"] = EncounterData.spitter_pack()
			plugged_group.append(record)
	var plugged_fight: Dictionary = world_entities._group_payload(plugged_group)
	var plugged_enemies: Array = plugged_fight.get("enemies", [])
	var plugged_party: Array = plugged_fight.get("party_cells", [])
	_expect(EncounterData.payload_in_place(plugged_fight)
		and plugged_enemies.size() == 1
		and plugged_enemies[0].get("cell") == Vector2i(9, 0)
		and plugged_party.size() == PartyManager.members.size()
		and plugged_party[0] == hero.cell,
		"a pack with no room for its extra fighter fights in place without it")

	# A pocket too small for the party: the followers are pushed past an idle hostile to the
	# nearest free floor, never through the pack being fought.
	var pocket := DungeonData.new()
	pocket.seed_value = 4
	for x in range(2, 7):
		pocket.walkable_cells.append(Vector2i(x, 0))
	pocket.player_spawn = Vector2i(5, 0)
	pocket.encounter_cells = [Vector2i(4, 0), Vector2i(6, 0)]
	GameManager.load_dungeon(pocket)
	await get_tree().process_frame
	await get_tree().process_frame
	# Standing on the idle hostile and on the hero, the way a trail can leave them
	(party_follow.followers[0] as ExplorationCharacter).cell = Vector2i(4, 0)
	(party_follow.followers[1] as ExplorationCharacter).cell = Vector2i(5, 0)
	party_follow.reset_after_combat()
	var pocket_body := world_entities._encounters[Vector2i(6, 0)] as ExplorationCharacter
	var pocket_group: Array = []
	for record in world_entities._hostiles:
		if record.get("body") == pocket_body:
			record["spec"] = EncounterData.slime_default()
			pocket_group.append(record)
	var pocket_fight: Dictionary = world_entities._group_payload(pocket_group)
	var pocket_party: Array = pocket_fight.get("party_cells", [])
	_expect(EncounterData.payload_in_place(pocket_fight)
		and pocket_party == [Vector2i(5, 0), Vector2i(3, 0), Vector2i(2, 0)]
		and (pocket_fight.get("enemies", []) as Array).size() == 1,
		"a party with no room around the leader is pushed along the floor instead of into the arena")

	combat.turn_finished.connect(main._on_combat_turn_finished)
	await _check_round_join(main, world_entities, tiles, input, mover, hero, combat)
	await _check_round_join_boss(main, world_entities, tiles, input, mover, hero, combat)
	await _check_round_join_multi_pack_and_alerts(world_entities, tiles, input, mover, hero, combat)
	await _check_aggro_overlay(world, world_entities, input, mover, hero, combat)

	print("World entities contract: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _check_round_join(main: Node, world_entities: Node, tiles: TileController,
		input: InputController, mover: UnitMover, hero: ExplorationCharacter,
		combat: Node) -> void:
	world_entities.aggro_range = 1
	world_entities.join_range = 2
	world_entities.combat_join_range = 2
	var join_room := DungeonData.new()
	join_room.seed_value = 3
	for y in range(3):
		for x in range(10):
			join_room.walkable_cells.append(Vector2i(x, y))
	join_room.player_spawn = Vector2i(1, 1)
	join_room.encounter_cells = [Vector2i(3, 1), Vector2i(8, 1)]
	GameManager.load_dungeon(join_room)
	await get_tree().process_frame
	await get_tree().process_frame

	_click(input, hero.cell)
	_click(input, Vector2i(2, 1))
	await mover.move_finished

	var first_enc := world_entities._encounters[Vector2i(3, 1)] as ExplorationCharacter
	var second_enc := world_entities._encounters[Vector2i(8, 1)] as ExplorationCharacter
	var initial_enemy_count: int = combat._enemies.size()
	_expect(GameManager.is_state(GameManager.State.COMBAT) and combat.in_place and combat.round_number == 1,
		"round-join check enters in-place round 1")
	_expect(not first_enc.visible and not tiles.model.has_occupant(first_enc)
		and second_enc.visible and tiles.model.occupant_at(Vector2i(8, 1)) == second_enc
		and combat.blocked_cells.has(Vector2i(8, 1)),
		"round 1 hides only the initial hostile while the idle hostile stays visible, occupied, and blocked")
	var first_enc_label := world_entities._labels[first_enc] as Label
	_expect(first_enc_label.text == world_entities.ALERT_TEXT and first_enc_label.visible,
		"round 1 aggro shows the ! alert mark over the initial hostile")
	GameManager.request_pause()
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.PAUSE)
		and world_entities._alert_timers.has(first_enc)
		and not first_enc_label.visible,
		"pausing during aggro preserves the alert timer while hiding the label")
	GameManager.resume_from_pause()
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.COMBAT)
		and first_enc_label.text == world_entities.ALERT_TEXT and first_enc_label.visible,
		"resuming from pause restores the active ! alert mark")

	# Joins land between turns, so the ! mark is read as the joiner arrives, before later turns outlast it
	var second_enc_label := world_entities._labels[second_enc] as Label
	var joined_batches: Array = []
	var alert_on_join: Array[bool] = []
	var on_joined := func(actors: Array) -> void:
		joined_batches.append(actors)
		alert_on_join.append(second_enc_label.text == world_entities.ALERT_TEXT and second_enc_label.visible)
	EventBus.fighters_joined.connect(on_joined)
	combat.auto_play_party = false
	combat._party[0].cell = Vector2i(6, 1)
	await _advance_to_round(combat, 2)
	EventBus.fighters_joined.disconnect(on_joined)

	_expect(combat.round_number >= 2 and joined_batches.size() == 1
		and combat._enemies.size() == initial_enemy_count + joined_batches[0].size()
		and not combat.blocked_cells.has(Vector2i(8, 1)),
		"a fighter in join range pulls the visible idle hostile into the fight and clears its blocked cell")
	_expect(not second_enc.visible and not tiles.model.has_occupant(second_enc),
		"joining mid-fight hides the joined exploration body and removes its world occupancy")
	_expect(alert_on_join == [true], "the joiner shows the ! alert mark when pulled")
	await get_tree().create_timer(world_entities.ALERT_DURATION_SEC + 0.1).timeout
	await get_tree().process_frame
	_expect(second_enc_label.text == "Fight" and not second_enc_label.visible,
		"alert mark restores Fight and hides after ALERT_DURATION_SEC")

	combat._finish(false)
	_expect(GameManager.is_state(GameManager.State.GAME_OVER), "defeat after a mid-fight join enters Game Over")
	_expect(first_enc.visible and tiles.model.occupant_at(Vector2i(3, 1)) == first_enc
		and second_enc.visible and tiles.model.occupant_at(Vector2i(8, 1)) == second_enc,
		"defeat restores both initial and joined exploration bodies onto the world grid")

	main.request_retry()
	_expect(GameManager.is_state(GameManager.State.COMBAT)
		and combat._enemies.size() == initial_enemy_count
		and not first_enc.visible and not tiles.model.has_occupant(first_enc)
		and second_enc.visible and tiles.model.occupant_at(Vector2i(8, 1)) == second_enc
		and combat.blocked_cells.has(Vector2i(8, 1)),
		"retry re-fights only the initial encounter and leaves the joined hostile idle on the map")

	alert_on_join.clear()
	EventBus.fighters_joined.connect(on_joined)
	combat._party[0].cell = Vector2i(6, 1)
	await _advance_to_round(combat, 2)
	EventBus.fighters_joined.disconnect(on_joined)
	_expect(combat.round_number >= 2 and combat._enemies.size() > initial_enemy_count
		and not second_enc.visible and not tiles.model.has_occupant(second_enc)
		and alert_on_join == [true],
		"the idle hostile can join again after retry and show its ! alert mark")

	combat._finish(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.EXPLORATION)
		and not world_entities._encounters.has(Vector2i(3, 1))
		and not world_entities._encounters.has(Vector2i(8, 1))
		and not tiles.model.is_occupied(Vector2i(3, 1))
		and not tiles.model.is_occupied(Vector2i(8, 1)),
		"victory removes both initial and joined hostiles from _encounters and the world grid")
	world_entities.aggro_range = 1
	world_entities.join_range = 0
	world_entities.combat_join_range = 0


func _check_round_join_boss(main: Node, world_entities: Node, tiles: TileController,
		input: InputController, mover: UnitMover, hero: ExplorationCharacter,
		combat: Node) -> void:
	world_entities.aggro_range = 1
	world_entities.join_range = 2
	world_entities.combat_join_range = 2
	var boss_room := DungeonData.new()
	boss_room.seed_value = 5
	for y in range(3):
		for x in range(10):
			boss_room.walkable_cells.append(Vector2i(x, y))
	boss_room.player_spawn = Vector2i(1, 1)
	boss_room.encounter_cells = [Vector2i(3, 1)]
	boss_room.boss_cell = Vector2i(8, 1)
	GameManager.load_dungeon(boss_room)
	await get_tree().process_frame
	await get_tree().process_frame

	_click(input, hero.cell)
	_click(input, Vector2i(2, 1))
	await mover.move_finished

	var boss_body: ExplorationCharacter = world_entities._boss
	_expect(GameManager.is_state(GameManager.State.COMBAT) and combat.in_place and not combat._is_boss
		and boss_body != null and boss_body.visible
		and tiles.model.occupant_at(Vector2i(8, 1)) == boss_body
		and combat.blocked_cells.has(Vector2i(8, 1)),
		"regular fight starts non-boss with the floor boss idle on the grid")

	combat.auto_play_party = false
	combat._party[0].cell = Vector2i(6, 1)
	await _advance_to_round(combat, 2)
	_expect(combat.round_number >= 2 and combat._is_boss
		and not boss_body.visible and not tiles.model.has_occupant(boss_body)
		and not combat.blocked_cells.has(Vector2i(8, 1)),
		"pulling the boss mid-fight promotes _is_boss and suspends the boss body")

	combat._finish(false)
	_expect(GameManager.is_state(GameManager.State.GAME_OVER)
		and boss_body.visible and tiles.model.occupant_at(Vector2i(8, 1)) == boss_body,
		"defeat after mid-fight boss join restores the boss body to the grid")

	main.request_retry()
	_expect(GameManager.is_state(GameManager.State.COMBAT) and not combat._is_boss
		and boss_body.visible and tiles.model.occupant_at(Vector2i(8, 1)) == boss_body
		and combat.blocked_cells.has(Vector2i(8, 1)),
		"retry restarts the initial non-boss encounter and leaves the boss idle")

	combat._party[0].cell = Vector2i(6, 1)
	await _advance_to_round(combat, 2)
	_expect(combat.round_number >= 2 and combat._is_boss and not boss_body.visible,
		"the boss can rejoin on round 2 after retry and promote _is_boss again")

	combat._finish(true)
	_expect(GameManager.is_state(GameManager.State.VICTORY),
		"winning after a mid-fight boss join transitions to Victory")
	GameManager.change_state(GameManager.State.MAIN_MENU)
	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	world_entities.aggro_range = 1
	world_entities.join_range = 0
	world_entities.combat_join_range = 0


func _check_round_join_multi_pack_and_alerts(world_entities: Node, tiles: TileController,
		input: InputController, mover: UnitMover, hero: ExplorationCharacter,
		combat: Node) -> void:
	world_entities.aggro_range = 1
	world_entities.join_range = 1
	world_entities.combat_join_range = 1
	var adjacent_room := DungeonData.new()
	adjacent_room.seed_value = 6
	for y in range(3):
		for x in range(5):
			adjacent_room.walkable_cells.append(Vector2i(x, y))
	adjacent_room.player_spawn = Vector2i(0, 1)
	adjacent_room.encounter_cells = [Vector2i(2, 1), Vector2i(3, 1)]
	GameManager.load_dungeon(adjacent_room)
	await get_tree().process_frame
	await get_tree().process_frame

	_click(input, hero.cell)
	_click(input, Vector2i(1, 1))
	await mover.move_finished
	await get_tree().process_frame
	var enc_a := world_entities._encounters[Vector2i(2, 1)] as ExplorationCharacter
	var enc_b := world_entities._encounters[Vector2i(3, 1)] as ExplorationCharacter
	var label_a := world_entities._labels[enc_a] as Label
	var label_b := world_entities._labels[enc_b] as Label
	_expect(label_a.visible and label_b.visible
		and label_a.text == world_entities.ALERT_TEXT and label_b.text == world_entities.ALERT_TEXT
		and not label_a.get_rect().intersects(label_b.get_rect()),
		"adjacent pulled hostiles place non-overlapping ! alert marks")
	combat._finish(true)
	await get_tree().process_frame

	world_entities.aggro_range = 1
	world_entities.join_range = 0
	world_entities.combat_join_range = 0
	var spill_corridor := DungeonData.new()
	spill_corridor.seed_value = 7
	for x in range(7):
		spill_corridor.walkable_cells.append(Vector2i(x, 0))
	spill_corridor.player_spawn = Vector2i(2, 0)
	spill_corridor.encounter_cells = [Vector2i(4, 0), Vector2i(6, 0)]
	GameManager.load_dungeon(spill_corridor)
	await get_tree().process_frame
	await get_tree().process_frame

	var follow := world_entities.party_follow as PartyFollow
	if follow.followers.size() >= 2:
		(follow.followers[0] as ExplorationCharacter).cell = Vector2i(1, 0)
		(follow.followers[1] as ExplorationCharacter).cell = Vector2i(0, 0)
		follow.reset_after_combat()

	var lead_body := world_entities._encounters[Vector2i(4, 0)] as ExplorationCharacter
	var pack_body := world_entities._encounters[Vector2i(6, 0)] as ExplorationCharacter
	var multi_pack := EncounterData.spitter_pack()
	for record in world_entities._hostiles:
		if record.get("body") == lead_body:
			record["spec"] = EncounterData.slime_default()
		elif record.get("body") == pack_body:
			record["spec"] = multi_pack

	_click(input, hero.cell)
	_click(input, Vector2i(3, 0))
	await mover.move_finished

	var used_ids_before: Dictionary = world_entities._used_enemy_ids.duplicate()
	world_entities.join_range = 2
	world_entities.combat_join_range = 2
	var living_cells: Array[Vector2i] = [Vector2i(4, 0), Vector2i(3, 0), Vector2i(2, 0)]
	var occupied_cells := living_cells.duplicate()
	occupied_cells.append(Vector2i(5, 0))
	var blocked_pull: Array[Dictionary] = world_entities.pull_joiners(living_cells, occupied_cells)
	_expect(blocked_pull.is_empty()
		and pack_body.visible
		and tiles.model.occupant_at(Vector2i(6, 0)) == pack_body
		and not world_entities._joined_group.has(pack_body)
		and not world_entities._alert_timers.has(pack_body)
		and world_entities._used_enemy_ids == used_ids_before,
		"multi-enemy round joiner leaves the pack idle when a knocked-out fighter blocks the only spill cell")

	var spilled_pull: Array[Dictionary] = world_entities.pull_joiners(living_cells, living_cells)
	var spilled_cells: Array[Vector2i] = []
	for entry in spilled_pull:
		spilled_cells.append(entry["cell"])
	_expect(spilled_pull.size() == multi_pack.enemies.size()
		and spilled_cells == [Vector2i(6, 0), Vector2i(5, 0)]
		and not pack_body.visible
		and not tiles.model.has_occupant(pack_body)
		and world_entities._joined_group.has(pack_body),
		"multi-enemy round joiner spills extra members onto adjacent walkable cells when space fits")

	combat._finish(true)
	await get_tree().process_frame
	world_entities.aggro_range = 1
	world_entities.join_range = 0
	world_entities.combat_join_range = 0


func _advance_to_round(combat: Node, target_round: int) -> void:
	for _tick in 80:
		if combat.round_number >= target_round or not GameManager.is_state(GameManager.State.COMBAT):
			return
		if combat.current_actor != null and combat.current_actor.is_player_side:
			combat.end_turn()
		await get_tree().create_timer(0.05).timeout


func _check_aggro_overlay(world: Node, world_entities: Node,
		input: InputController, mover: UnitMover, hero: ExplorationCharacter,
		combat: Node) -> void:
	var aggro_overlay := world.get_node_or_null("GridOverlay") as GridOverlay
	_expect(aggro_overlay != null and not world_entities.aggro_overlay_enabled and aggro_overlay.mesh == null,
		"aggro overlay is off by default with no mesh")

	var room := DungeonData.new()
	room.seed_value = 4
	for y in range(3):
		for x in range(5):
			if x == 2 and y < 2:
				continue
			room.walkable_cells.append(Vector2i(x, y))
	room.player_spawn = Vector2i(0, 0)
	room.encounter_cells = [Vector2i(4, 1)]
	world_entities.aggro_range = 2
	world_entities.join_range = 1
	world_entities.combat_join_range = 1
	GameManager.load_dungeon(room)
	await get_tree().process_frame
	await get_tree().process_frame

	_press_f9()
	await get_tree().process_frame
	await get_tree().process_frame
	var aggro_cells := aggro_overlay.layer_cells(world_entities.AGGRO_OVERLAY_LAYER)
	var join_cells := aggro_overlay.layer_cells(world_entities.JOIN_OVERLAY_LAYER)
	_expect(world_entities.aggro_overlay_enabled and aggro_overlay.mesh != null,
		"pressing F9 enables the aggro overlay and builds its mesh")
	_expect(aggro_cells.has(Vector2i(0, 0)) and aggro_cells.has(Vector2i(1, 0))
		and aggro_cells.has(Vector2i(0, 1)) and aggro_cells.has(Vector2i(1, 1))
		and aggro_cells.has(Vector2i(0, 2)) and not aggro_cells.has(Vector2i(1, 2)),
		"aggro_range layer covers clear-sight cells within aggro_range")
	_expect(join_cells.has(Vector2i(4, 1)) and join_cells.has(Vector2i(3, 1))
		and join_cells.has(Vector2i(4, 0)) and join_cells.has(Vector2i(4, 2)),
		"join_range layer marks walkable cells within join_range around idle hostiles")

	_click(input, hero.cell)
	_click(input, Vector2i(1, 0))
	await mover.move_finished
	await get_tree().process_frame
	var moved_aggro_cells := aggro_overlay.layer_cells(world_entities.AGGRO_OVERLAY_LAYER)
	_expect(hero.cell == Vector2i(1, 0)
		and moved_aggro_cells.has(Vector2i(1, 2))
		and not moved_aggro_cells.has(Vector2i(2, 0))
		and not moved_aggro_cells.has(Vector2i(3, 0)),
		"aggro_range layer updates on hero steps and respects wall occlusion")

	_click(input, Vector2i(3, 2))
	await mover.move_finished
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.COMBAT)
		and aggro_overlay.mesh == null
		and not aggro_overlay.has_layer(world_entities.AGGRO_OVERLAY_LAYER)
		and not aggro_overlay.has_layer(world_entities.JOIN_OVERLAY_LAYER),
		"leaving EXPLORATION for COMBAT clears the aggro overlay")

	combat._finish(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.EXPLORATION) and aggro_overlay.mesh != null,
		"returning to EXPLORATION restores the enabled aggro overlay")

	_press_f9()
	await get_tree().process_frame
	_expect(not world_entities.aggro_overlay_enabled and aggro_overlay.mesh == null,
		"pressing F9 again disables and clears the aggro overlay")
	world_entities.aggro_range = 1
	world_entities.join_range = 0
	world_entities.combat_join_range = 0


func _press_f9() -> void:
	for pressed: bool in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_F9
		key.pressed = pressed
		Input.parse_input_event(key)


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
	_expect(up_frame_count == 5, "%s has five keyed up-facing idle frames" % body.name)
	var first_frame := frames.get_frame_texture(&"idle_up", 0) as AtlasTexture
	if first_frame != null:
		var sheet := first_frame.atlas.get_image()
		for index in up_frame_count:
			var frame := frames.get_frame_texture(&"idle_up", index) as AtlasTexture
			_expect(not sheet.get_region(Rect2i(frame.region)).is_invisible(),
				"%s up-facing idle frame %d contains artwork" % [body.name, index])


func _check_leader_only_input(
	input: InputController, mover: UnitMover, hero: ExplorationCharacter, followers: Array[Node3D],
) -> void:
	if followers.size() != 2:
		return
	var ally := followers[0] as ExplorationCharacter
	var other := followers[1] as ExplorationCharacter
	ally.cell = Vector2i(5, 2)
	other.cell = Vector2i(4, 2)
	var speed := mover.seconds_per_step
	mover.seconds_per_step = 0.15
	# The leader starts selected, and a click on the selected character goes through to the tile behind
	# it, so the hero isn't clicked first. The destination is picked by cell: (3, 2) sits under the head of
	# whoever stands on (4, 2), and body picking would take that click as one on the follower
	_expect(mover.selected() == hero, "the leader starts selected")
	_click(input, Vector2i(3, 2))
	await get_tree().process_frame
	_click_visible_cell(ally.cell)
	await get_tree().process_frame
	_expect(mover.selected() == hero and mover.is_walking(hero) and not mover.is_walking(ally),
		"clicking a recruited ally mid-walk keeps the hero selected and walking")
	while mover.is_walking(hero):
		await get_tree().process_frame
		if hero.cell == ally.cell or hero.cell == other.cell or ally.cell == other.cell:
			_expect(false, "the party never shares a cell while following the hero")
			break
	await get_tree().create_timer(mover.seconds_per_step * 2).timeout
	_expect(hero.cell == Vector2i(3, 2) and ally.cell != Vector2i(5, 2),
		"the hero reaches the clicked destination and the ally follows automatically")
	mover.seconds_per_step = speed


## An ally given the lead is who walks, who starts fights, and who the camera follows.
## A new floor or a won fight puts the hero back at the head.
func _check_ally_takes_the_lead(world: Node, world_entities: Node, input: InputController,
		mover: UnitMover, hero: ExplorationCharacter, combat: Node) -> void:
	var party_follow := world.get_node("PartyFollow") as PartyFollow
	var rig := world.get_node("CameraRig") as CameraRig
	var fights_before := _fights.size()
	var intro_before: bool = world_entities._intro_fight_started
	var data := DungeonData.new()
	data.seed_value = 1
	for y in range(3):
		for x in range(12):
			data.walkable_cells.append(Vector2i(x, y))
	data.player_spawn = Vector2i(2, 1)
	data.encounter_cells = [Vector2i(11, 1)]
	GameManager.load_dungeon(data)
	await get_tree().process_frame
	var ally := party_follow.followers[0] as ExplorationCharacter
	_click(input, ally.cell)
	_expect(party_follow.leader == ally and mover.selected() == ally and party_follow.followers.has(hero)
		and rig.follow_target() == world.get_node(^"PartyCameraAnchor"),
		"clicking an ally gives them the lead, the selection and the camera")

	GameManager.load_dungeon(data)
	await get_tree().process_frame
	_expect(party_follow.leader == hero and mover.selected() == hero and hero.cell == data.player_spawn,
		"the hero leads onto a new floor")

	ally = party_follow.followers[0] as ExplorationCharacter
	_click(input, ally.cell)
	_click(input, Vector2i(10, 1))
	await mover.move_finished
	var started: bool = GameManager.is_state(GameManager.State.COMBAT) and combat.in_place
	_expect(started, "an ally leading into sight of an enemy starts an in-place fight")
	if started:
		var cells: Dictionary[Vector2i, bool] = {}
		var ally_fighter_cell := Vector2i(-1, -1)
		for fighter in combat._party:
			cells[fighter.cell] = true
			if fighter.data.id == ally.get_meta(&"npc_id"):
				ally_fighter_cell = fighter.cell
		_expect(combat._party.size() == PartyManager.members.size() and cells.size() == combat._party.size()
			and ally_fighter_cell == ally.cell,
			"every member fights from their own cell, the leader from where they stood")
		_expect(world_entities._combat_bodies.count(hero) == 1 and world_entities._combat_bodies.count(ally) == 1
			and not hero.visible and not ally.visible,
			"each exploration body is swapped out exactly once")
		var final_cell: Vector2i = combat._party[0].cell
		combat._finish(true)
		await get_tree().process_frame
		await get_tree().process_frame
		_expect(party_follow.leader == hero and mover.selected() == hero and hero.cell == final_cell
			and hero.visible and ally.visible and ally.cell != hero.cell,
			"a win hands the lead back to the hero, regrouped on their fighter's cell")
	_fights.resize(fights_before)
	world_entities._intro_fight_started = intro_before


## A click on someone's head picks them, except on the selected character, whose head
## is clicked through to the tile behind
func _check_body_picking(world: Node, world_entities: Node, input: InputController,
		mover: UnitMover, hero: ExplorationCharacter) -> void:
	var party_follow := world.get_node("PartyFollow") as PartyFollow
	var data := DungeonData.new()
	data.seed_value = 1
	for y in range(4):
		for x in range(9):
			data.walkable_cells.append(Vector2i(x, y))
	data.player_spawn = Vector2i(2, 2)
	data.npc_spawns = [{"id": &"vella", "cell": Vector2i(6, 2)}]
	GameManager.load_dungeon(data)
	await get_tree().process_frame
	await get_tree().process_frame

	var npc := world_entities._npcs[Vector2i(6, 2)] as ExplorationCharacter
	var npc_head := _head_point(npc)
	_expect(input._cell_at_screen(npc_head) != npc.cell and input._pointer_cell_at_screen(npc_head) == npc.cell,
		"a click on an NPC's head picks their cell, not the floor behind them")

	var ally := party_follow.followers[0] as ExplorationCharacter
	_expect(input._pointer_cell_at_screen(_head_point(ally)) == ally.cell,
		"a click on an ally's head picks the ally")

	var behind := hero.cell + Vector2i.UP
	var hero_head := _head_point(hero)
	_expect(mover.selected() == hero and not world_entities._world_grid.is_occupied(behind)
		and input._pointer_cell_at_screen(hero_head) == behind,
		"the selected character's head is clicked through to the tile behind")
	input._select_pointer_cell(hero_head)
	_expect(mover.is_walking(hero), "and that click starts a walk there")
	if mover.is_walking(hero):
		await mover.move_finished
		await get_tree().process_frame
	_expect(hero.cell == behind, "which ends on the tile behind where their head was")


func _head_point(body: ExplorationCharacter) -> Vector2:
	var rect := body.screen_body_rect()
	return rect.position + rect.size * Vector2(0.5, 0.15)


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
