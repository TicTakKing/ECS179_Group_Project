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
	var tiles := world.get_node("TileController") as TileController
	var hero := world.get_node("Characters/Hero") as Billboard
	var party_follow := world.get_node("PartyFollow") as PartyFollow
	var dialogue := main.get_node("DialogueRunner")
	var combat := main.get_node("Combat")
	combat.pace_to_animations = false # This contract forces outcomes independently of animation timing.
	mover.seconds_per_step = 0.01
	EventBus.encounter_started.connect(func(payload: Dictionary) -> void: _fights.append(payload))

	GameManager.change_state(GameManager.State.EXPLORATION)
	_click(input, Vector2i(11, 6))
	_expect(GameManager.is_state(GameManager.State.DIALOGUE), "preview Rook opens dialogue")
	dialogue.choose_recruit()
	_expect(PartyManager.members.size() == 2, "recruitment adds Rook to the party")
	_expect(party_follow.followers.size() == 2, "recruited Rook follows the hero")
	_click(input, Vector2i(11, 6))
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "recruited Rook no longer triggers dialogue")
	_click(input, Vector2i(13, 6))
	dialogue.choose_recruit()
	_expect(party_follow.followers.size() == 3, "recruited Mira follows the hero")

	var partial := DungeonData.new()
	partial.walkable_cells = [Vector2i.ZERO, Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1), Vector2i(1, 2)]
	partial.player_spawn = Vector2i(1, 0)
	partial.encounter_cells = [Vector2i(1, 2)]
	GameManager.load_dungeon(partial)
	await get_tree().process_frame
	_expect(world.get_node_or_null("Characters/Boss") == null,
		"partial dungeon data does not add a boss at its default coordinate")
	var parking: Array[Vector2i] = []
	for follower in party_follow.followers:
		parking.append(follower.cell)
	_expect(parking.size() == 2 and parking[0] != parking[1]
		and not parking.has(partial.player_spawn) and not parking.has(partial.encounter_cells[0]),
		"both followers park in distinct reachable cells without using the encounter")

	var data := DungeonData.new()
	for y in range(3):
		for x in range(8):
			data.walkable_cells.append(Vector2i(x, y))
	data.player_spawn = Vector2i(1, 1)
	data.npc_spawns = [{"id": &"mira", "cell": Vector2i(2, 0)}, {"id": &"vella", "cell": Vector2i(5, 0)}]
	data.encounter_cells = [Vector2i(4, 1)]
	data.boss_cell = Vector2i(7, 1)
	GameManager.load_dungeon(data)
	await get_tree().process_frame

	_expect(tiles.model.occupant_at(data.player_spawn) == hero, "hero registers at the authored spawn")
	_expect(party_follow.followers.size() == 2 and tiles.model.has_occupant(party_follow.followers[0])
		and tiles.model.has_occupant(party_follow.followers[1]),
		"both recruited followers are placed and the placeholder follower is removed")
	_expect(world.get_node_or_null("Characters/Enemy") == null, "the placeholder enemy is removed")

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
		"the route stops when the hero steps on an encounter")
	combat._finish(false)
	_expect(GameManager.is_state(GameManager.State.GAME_OVER), "defeat enters Game Over")
	main.request_retry()
	_expect(_fights.size() == 3 and _fights[1] == _fights[2], "retry starts the original encounter")
	combat._finish(true)
	await get_tree().process_frame
	_expect(world.get_node_or_null("Characters/Encounter") == null, "victory removes the encounter marker")

	_click(input, hero.cell)
	_click(input, data.boss_cell)
	await mover.move_finished
	_expect(_fights.size() == 4 and _fights[-1].get("is_boss", false),
		"stepping onto the boss cell starts a boss encounter")
	combat._finish(true, true)
	_expect(GameManager.is_state(GameManager.State.VICTORY), "beating the boss reaches Victory")
	print("World entities contract: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _click(input: InputController, cell: Vector2i) -> void:
	input.cell_selected.emit(cell)


func _expect(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error(message)
