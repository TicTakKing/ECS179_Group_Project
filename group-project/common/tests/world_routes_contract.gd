extends Node

const MAIN := preload("res://common/scenes/main.tscn")
const NPC_CELL := Vector2i(2, 0)
## Far enough down the corridor that the hero can cross Mira before the boss notices them:
## aggro is line of sight at `WorldEntities.aggro_range` now, not the boss's own cell (#182).
const BOSS_CELL := Vector2i(12, 0)
const WALK_TO := Vector2i(11, 0)

var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().create_timer(5.0).timeout.connect(func() -> void:
		push_error("World routes contract timed out")
		get_tree().quit(1)
	)
	var main := MAIN.instantiate()
	var world := main.get_node("World")
	world.get_node("DungeonLoader").free()
	add_child(main)
	var input := main.get_node("InputController") as InputController
	var mover := world.get_node("UnitMover") as UnitMover
	var tiles := world.get_node("TileController") as TileController
	var hero := world.get_node("Characters/Hero") as ExplorationCharacter
	var dialogue := main.get_node("DialogueRunner")
	mover.seconds_per_step = 0.01

	var data := DungeonData.new()
	for x in range(BOSS_CELL.x + 1):
		data.walkable_cells.append(Vector2i(x, 0))
	data.npc_spawns = [{"id": &"mira", "cell": NPC_CELL}]
	data.boss_cell = BOSS_CELL
	GameManager.load_dungeon(data)
	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame

	input.cell_selected.emit(NPC_CELL)
	_expect(GameManager.is_state(GameManager.State.DIALOGUE), "Mira's cell opens dialogue")
	DialogueRoute.drive(dialogue, DialogueRoute.find("res://dialogue/mira.json", "leave"))
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "leaving returns to exploration")
	var mira_stayed := world.get_node("Characters").get_children().any(
		func(body: Node) -> bool: return body.get_meta(&"npc_id", &"") == &"mira")
	_expect(mira_stayed and not tiles.model.is_occupied(NPC_CELL),
		"Mira stays in the corridor without blocking it")

	var steps: Array[Vector2i] = []
	mover.step_taken.connect(func(unit: Node, cell: Vector2i) -> void:
		if unit == hero:
			steps.append(cell)
	)
	var encounters: Array[Dictionary] = []
	EventBus.encounter_started.connect(func(payload: Dictionary) -> void: encounters.append(payload))
	var world_entities := world.get_node("WorldEntities")
	var aggro: int = world_entities.aggro_range
	# Once the boss spots the hero, the walk goes on for the grace steps before the fight starts
	var grace: int = world_entities.aggro_grace_steps
	_expect(tiles.model.occupant_at(BOSS_CELL) == world_entities._boss,
		"the boss stands on the occupancy model instead of being walked through")
	input.cell_selected.emit(WALK_TO)
	await mover.move_finished
	_expect(steps.has(NPC_CELL), "the hero crosses Mira's cell through the one-cell corridor")
	_expect(hero.cell == BOSS_CELL - Vector2i(aggro - grace, 0),
		"the walk stops %d steps after the boss has line of sight on the hero, on %s" % [grace, hero.cell])
	_expect(encounters.size() == 1 and encounters[0].get("is_boss", false)
		and GameManager.is_state(GameManager.State.COMBAT), "the boss seeing the hero starts combat")
	print("World routes contract: %d failures" % _failures)
	get_tree().quit(1 if _failures else 0)


func _expect(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error(message)
