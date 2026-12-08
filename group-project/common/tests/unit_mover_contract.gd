## Holds the rules `UnitMover` is built on (#36):
##
##  - the gesture is exploration's, and goes dead in every other context;
##  - a walk is a `Pathfinder` route taken one cell at a time, never a jump;
##  - the cell leads and the transform follows, so the grid's occupancy registry is right
##    at every step rather than only at the end;
##  - a walk holds input still and gives it back, including when it is cut short.
##
##     godot --headless --path . common/tests/unit_mover_contract.tscn
##
## Exits non-zero on failure. Runs headless on a `GridModel` built here rather than on
## `world.tscn`, because none of the above needs a camera and the camera is what needs a
## window.
extends Node

const MoverScript := preload("res://levels/unit_mover.gd")
const BillboardScript := preload("res://entities/billboard.gd")
const CharacterScript := preload("res://entities/character.gd")

var _failures: PackedStringArray = []
var _grid: GridModel = null
var _mover: UnitMover = null
var _input: InputController = null
var _units: Dictionary = {}


func _ready() -> void:
	await _build()
	# Everything below asserts against these. Without the guard a build that failed
	# silently reports OK, because every check then compares one null to another --
	# which is exactly what the first run of this file did.
	if _mover == null or _input == null or _units.size() != 2:
		printerr("unit mover contract: setup failed -- mover/input/units did not build")
		get_tree().quit(1)
		return
	await _check_walks_the_route()
	await _check_walk_distance()
	await _check_cell_leads_transform()
	await _check_steps_are_reported()
	await _check_unreachable_is_refused()
	await _check_selection_gesture()
	await _check_long_route_says_too_far()
	await _check_click_mid_walk_redirects()
	await _check_manual_control_is_leader_only()
	await _check_occupied_passage()
	await _check_waits_for_an_arriving_ally()
	await _check_ally_moving_onto_the_destination()
	await _check_context_gating()
	await _check_pause_round_trip()
	await _check_combat_turns_do_not_reach_the_world()
	_check_the_step_speed_is_shared()
	await _check_a_step_is_one_cell_at_a_time()
	await _check_input_is_released()
	await _check_finish_step_resumes_cleanly()
	if _failures.is_empty():
		print("unit mover contract: OK")
		get_tree().quit(0)
		return
	for failure in _failures:
		printerr("unit mover contract: %s" % failure)
	get_tree().quit(1)


func _fail(message: String) -> void:
	_failures.append(message)


func _build() -> void:
	# An open floor with a wall down the middle, so a route has to go round something.
	_grid = GridModel.new(Rect2i(0, 0, 10, 10), TileType.Id.FLOOR)
	_grid.fill_rect(Rect2i(4, 0, 1, 8), TileType.Id.WALL)
	Pathfinder.set_grid(_grid)

	_input = InputController.new()
	add_child(_input)

	_mover = MoverScript.new()
	_mover.seconds_per_step = 0.01
	add_child(_mover)
	_mover.bind_input(_input)

	for entry in [["hero", Vector2i(1, 1)], ["other", Vector2i(8, 8)]]:
		var unit := BillboardScript.new()
		unit.name = entry[0]
		add_child(unit)
		unit.grid = _grid
		unit.cell = entry[1]
		_units[entry[0]] = unit
	_mover.bind_exploration_party(func(unit: Node) -> bool: return _units.values().has(unit), _hero())
	await get_tree().process_frame
	_enter(GameManager.State.EXPLORATION)


## Puts the state machine in `state` by the legal route, so the test never asserts against
## a state the game could not actually be in.
func _enter(state: int) -> void:
	while GameManager.current_state != state:
		var hops: Array = []
		var came_from := {GameManager.current_state: GameManager.current_state}
		var frontier: Array = [GameManager.current_state]
		while not frontier.is_empty():
			var at: int = frontier.pop_front()
			for next in GameManager.TRANSITIONS.get(at, []):
				if came_from.has(next):
					continue
				came_from[next] = at
				frontier.append(next)
		if not came_from.has(state):
			_fail("cannot reach %s" % state)
			return
		var step: int = state
		while came_from[step] != GameManager.current_state:
			step = came_from[step]
		GameManager.change_state(step)


func _hero() -> Node:
	return _units["hero"]


func _reset_hero(cell: Vector2i) -> void:
	_hero().cell = cell
	_mover.select(_hero())


func _check_walk_distance() -> void:
	_reset_hero(Vector2i(3, 1))
	var across_wall := Vector2i(5, 1)
	var previous_limit := _mover.max_walk_steps
	_mover.max_walk_steps = 8
	if _mover.walk(_hero(), across_wall):
		_fail("the walk limit did not count the detour around the wall")
		await _mover.move_finished
		_reset_hero(Vector2i(3, 1))
	_mover.max_walk_steps = Pathfinder.find_path(_hero().cell, across_wall).size() - 1
	if _mover.walk(_hero(), across_wall):
		await _mover.move_finished
		if _hero().cell != across_wall:
			_fail("a walk of exactly the allowed length did not finish")
	else:
		_fail("a walk of exactly the allowed length was refused")
	_mover.max_walk_steps = previous_limit


## The whole route, one cell per step. A mover that set the destination cell once would
## pass "it arrived" and fail this.
func _check_walks_the_route() -> void:
	_reset_hero(Vector2i(1, 1))
	var seen: Array[Vector2i] = []
	var tap := func(_unit, cell): seen.append(cell)
	_mover.step_taken.connect(tap)
	if not await _walked(Vector2i(7, 1)):
		_mover.step_taken.disconnect(tap)
		_fail("refused a walk to a reachable cell")
		return
	_mover.step_taken.disconnect(tap)
	if _hero().cell != Vector2i(7, 1):
		_fail("walked to %s, not (7, 1)" % _hero().cell)
	var expected := Pathfinder.find_path(Vector2i(1, 1), Vector2i(7, 1)).size() - 1
	if seen.size() != expected:
		_fail("took %d steps for a %d-step route" % [seen.size(), expected])
	for i in seen.size():
		if i > 0 and PathGrid.distance(seen[i - 1], seen[i]) != 1:
			_fail("jumped from %s to %s" % [seen[i - 1], seen[i]])
	# The wall is at x=4; a straight line would have walked through it.
	for cell in seen:
		if not _grid.is_walkable(cell):
			_fail("stepped onto %s, which is not walkable" % cell)


## Per step, the cell is set before the tween, so a walk interrupted at any point leaves
## the grid's registry agreeing with where the unit is -- the ordering `MoveCommand` and
## `PathGrid` already assume.
func _check_cell_leads_transform() -> void:
	_reset_hero(Vector2i(1, 1))
	var mismatches := 0
	var tap := func(unit, cell):
		if _grid.occupant_at(cell) != unit or unit.cell != cell:
			mismatches += 1
	_mover.step_taken.connect(tap)
	var ran: bool = await _walked(Vector2i(1, 5))
	_mover.step_taken.disconnect(tap)
	if not ran:
		_fail("refused a walk straight after the previous one finished")
		return
	if mismatches > 0:
		_fail("%d step(s) landed with the grid not knowing where the unit was" % mismatches)
	# And the transform has caught up by the time the walk is done.
	var want := IsoMetrics.cell_to_world(_hero().cell)
	if _hero().position.distance_to(want) > 0.001:
		_fail("ended at %s, which is not cell %s" % [_hero().position, _hero().cell])


func _check_steps_are_reported() -> void:
	_reset_hero(Vector2i(1, 1))
	var finished: Array = []
	var tap := func(unit, cell): finished.append([unit, cell])
	_mover.move_finished.connect(tap)
	var ran: bool = await _walked(Vector2i(3, 1))
	_mover.move_finished.disconnect(tap)
	if not ran:
		_fail("refused a walk to (3, 1)")
		return
	if finished.size() != 1:
		_fail("move_finished fired %d times for one walk" % finished.size())
	elif finished[0][1] != _hero().cell:
		_fail("move_finished reported %s, not %s" % [finished[0][1], _hero().cell])


func _check_unreachable_is_refused() -> void:
	_reset_hero(Vector2i(1, 1))
	if _mover.walk(_hero(), Vector2i(4, 1)):
		_fail("walked into a wall")
	if _mover.walk(_hero(), Vector2i(1, 1)):
		_fail("walked to the cell it was already on")
	if _mover.walk(_hero(), Vector2i(99, 99)):
		_fail("walked off the grid")
	if _hero().cell != Vector2i(1, 1):
		_fail("a refused walk moved the unit to %s" % _hero().cell)


## The leader starts selected, so a floor click walks at once and a click on them changes nothing.
func _check_selection_gesture() -> void:
	_reset_hero(Vector2i(1, 1))
	_click(Vector2i(1, 1))
	if _mover.selected() != _hero():
		_fail("clicking the selected unit cleared it")
	_click(Vector2i(4, 1))
	await get_tree().process_frame
	if _hero().cell != Vector2i(1, 1):
		_fail("clicking a wall moved the unit")
	_click(Vector2i(2, 1))
	await _mover.move_finished
	await get_tree().process_frame
	if _hero().cell != Vector2i(2, 1):
		_fail("clicking a floor cell did not walk the selection there")


## Two cells away as the crow flies, but a long way round the wall
func _check_long_route_says_too_far() -> void:
	_reset_hero(Vector2i(3, 1))
	var previous_limit := _mover.max_walk_steps
	_mover.max_walk_steps = 8
	_click(Vector2i(5, 1))
	var notice: Label = _mover.get_node(^"RouteNotice")
	if _mover.is_walking(_hero()) or not notice.visible or notice.text != "Too far":
		_fail("a route over the limit showed \"%s\", not \"Too far\"" % notice.text)
	_mover.max_walk_steps = previous_limit


func _check_click_mid_walk_redirects() -> void:
	_reset_hero(Vector2i(1, 1))
	_mover.seconds_per_step = 0.05
	_click(Vector2i(1, 7))
	_click(Vector2i(3, 1))
	await _mover.move_finished
	await get_tree().process_frame
	if _hero().cell != Vector2i(3, 1):
		_fail("a click mid-walk left the unit at %s, not the new destination" % _hero().cell)
	if _mover.is_walking(_hero()) or _input.is_locked():
		_fail("a redirected walk did not finish cleanly")
	_mover.seconds_per_step = 0.01


func _check_manual_control_is_leader_only() -> void:
	_reset_hero(Vector2i(1, 1))
	var ally: Node = _units["other"]
	ally.cell = Vector2i(3, 3)
	_click(_hero().cell)
	var asked: Array[Node] = []
	_mover.request_lead = func(unit: Node) -> void: asked.append(unit)
	_click(Vector2i(3, 1))
	_click(ally.cell)
	if _mover.selected() != _hero() or not _mover.is_walking(_hero()) or not asked.is_empty():
		_fail("clicking an ally mid-walk changed the selection or interrupted the walk")
	if _mover.walk(ally, Vector2i(3, 0)):
		_fail("manually directed a follower during exploration")
	while _mover.is_walking(_hero()):
		await get_tree().process_frame
	if _hero().cell != Vector2i(3, 1) or ally.cell != Vector2i(3, 3):
		_fail("manual movement should only change the hero's cell")
	_click(ally.cell)
	if asked != [ally]:
		_fail("clicking an ally at rest did not ask for them to lead, asked %s" % [asked])
	_mover.request_lead = Callable()


func _check_occupied_passage() -> void:
	var ally: Node = _units["other"]
	var origin := Vector2i(3, 8)
	var doorway := Vector2i(4, 8)
	var destination := Vector2i(5, 8)
	_grid.set_terrain(Vector2i(4, 9), TileType.Id.WALL)
	_reset_hero(origin)
	ally.cell = doorway
	if _mover.walk(_hero(), doorway):
		_fail("accepted an occupied destination")
	var yielded: Array[Node] = []
	var tap := func(unit: Node): yielded.append(unit)
	_mover.ally_yielded.connect(tap)
	if _mover.walk(_hero(), destination):
		if _grid.occupants_at(doorway) != [_hero()] or _grid.occupants_at(origin) != [ally]:
			_fail("yield step did not reserve two separate cells immediately")
		var side_cell := origin + Vector2i.UP
		if _mover.walk(ally, side_cell):
			_fail("a direct walk interrupted a yield step")
		_mover.select(ally)
		_click(side_cell)
		if _mover.is_walking(ally):
			_fail("a click interrupted a yield step")
		await _mover.move_finished
		if _hero().cell != destination or ally.cell != origin or yielded != [ally]:
			_fail("the ally did not make room while the mover crossed the only passage")
	else:
		_fail("refused to cross the passage blocked only by an idle ally")
	_mover.ally_yielded.disconnect(tap)
	_reset_hero(origin)
	ally.cell = doorway
	if _mover.walk(_hero(), destination):
		_enter(GameManager.State.DIALOGUE)
		await _mover.move_finished
		if _grid.occupants_at(doorway) != [_hero()] or _grid.occupants_at(origin) != [ally] \
				or _input.is_locked():
			_fail("interrupting a yield step lost occupancy or left input locked")
		_enter(GameManager.State.EXPLORATION)
	_reset_hero(doorway)
	ally.cell = origin
	if _mover.walk(ally, destination) or _hero().cell != doorway:
		_fail("a follower displaced the hero at the doorway")
	_reset_hero(origin)
	ally.cell = Vector2i(8, 8)
	var stranger := BillboardScript.new()
	add_child(stranger)
	stranger.grid = _grid
	stranger.cell = doorway
	_mover.select(_hero())
	_click(destination)
	var notice: Label = _mover.get_node(^"RouteNotice")
	if _mover.is_walking(_hero()) or not notice.visible or notice.text != "No clear route":
		_fail("the non-party blocker did not cause a visible routing refusal")
	stranger.free()
	_grid.set_terrain(Vector2i(4, 9), TileType.Id.FLOOR)


## A follower still stepping onto the way ahead is waited for rather than treated as a wall
func _check_waits_for_an_arriving_ally() -> void:
	var ally: Node = _units["other"]
	_grid.set_terrain(Vector2i(4, 9), TileType.Id.WALL)
	_reset_hero(Vector2i(2, 8))
	ally.cell = Vector2i(5, 8)
	_mover.seconds_per_step = 0.1
	# Into the 1-wide gap, still mid-step when the hero sets off
	_mover.step(ally, Vector2i(4, 8))
	if _mover.walk(_hero(), Vector2i(6, 8)):
		await _mover.move_finished
		if _hero().cell != Vector2i(6, 8):
			_fail("a walk stopped at %s behind an ally that was still arriving" % _hero().cell)
	else:
		_fail("refused a walk past an ally that was still arriving")
	_mover.seconds_per_step = 0.01
	_grid.set_terrain(Vector2i(4, 9), TileType.Id.FLOOR)


## Followers move while the leader walks, so one can be standing on the destination by the time it gets there
func _check_ally_moving_onto_the_destination() -> void:
	var ally: Node = _units["other"]
	_reset_hero(Vector2i(1, 8))
	ally.cell = Vector2i(5, 7)
	if not _mover.walk(_hero(), Vector2i(5, 8)):
		_fail("refused a walk to an empty cell")
		return
	ally.cell = Vector2i(5, 8)
	await _mover.move_finished
	if _hero().cell != Vector2i(5, 8) or ally.cell == Vector2i(5, 8):
		_fail("an ally on the destination stopped the walk at %s" % _hero().cell)


## The gesture is exploration's. In combat the same two clicks are `CombatHud`'s, spent
## through `CombatManager`, so this one has to be silent or a unit gets moved twice.
func _check_context_gating() -> void:
	_reset_hero(Vector2i(1, 1))
	_click(Vector2i(1, 1))
	if _mover.selected() != _hero():
		_fail("could not select in exploration")
	for state in [GameManager.State.DIALOGUE, GameManager.State.COMBAT, GameManager.State.MAIN_MENU]:
		_enter(state)
		await get_tree().process_frame
		if _mover.selected() != null:
			_fail("the selection survived into %s" % state)
		_mover.select(null)
		_click(Vector2i(8, 8))
		if _mover.selected() != null:
			_fail("a click selected a unit in state %s" % state)
		_click(Vector2i(1, 1))
		_click(Vector2i(3, 3))
		await get_tree().process_frame
		if _hero().cell != Vector2i(1, 1):
			_fail("a click moved a unit in state %s" % state)
		_enter(GameManager.State.EXPLORATION)
		if _mover.selected() != _hero():
			_fail("the leader was not selected again after state %s" % state)


## A fight's turns are not this node's business (#68). This marker is under `World`, which
## `Main` hides and process-disables for the length of a fight, so marking the combat actor
## here marked it where nobody could see it -- and the mark then rode back out into the
## world on the cell the fight left the actor standing on, a unit nobody had picked, marked
## on the hub. `CombatView` lights the acting fighter's cell on the battlefield overlay
## instead, which `combat_view_contract.gd` checks.
func _check_combat_turns_do_not_reach_the_world() -> void:
	_enter(GameManager.State.COMBAT)
	EventBus.turn_started.emit(_units["other"])
	await get_tree().process_frame
	if _mover.selected() != null:
		_fail("a combat turn marked %s in the world" % _mover.selected())
	_enter(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	if _mover.selected() != _hero():
		_fail("a combat turn moved the exploration mark to %s" % _mover.selected())


## The step speed is agreed in one place, so the hub and a fight walk at the same pace
## (#68). A second default that drifted is what this is here to catch.
func _check_the_step_speed_is_shared() -> void:
	var fresh: UnitMover = MoverScript.new()
	if not is_equal_approx(fresh.seconds_per_step, CellStep.SECONDS_PER_STEP):
		_fail("a new mover steps at %.3fs, not CellStep's %.3fs"
				% [fresh.seconds_per_step, CellStep.SECONDS_PER_STEP])
	fresh.free()
	var fighter: Character = CharacterScript.new()
	if not is_equal_approx(fighter.seconds_per_step, CellStep.SECONDS_PER_STEP):
		_fail("a new character steps at %.3fs, not CellStep's %.3fs"
				% [fighter.seconds_per_step, CellStep.SECONDS_PER_STEP])
	fighter.free()


## A pause is two state changes, not one. The selection is meant to outlive it, and
## guarding only the way in cleared it on the way back out. A move from PAUSE to somewhere
## that is not where it paused from is a real move and still clears.
func _check_pause_round_trip() -> void:
	_reset_hero(Vector2i(1, 1))
	_click(Vector2i(1, 1))
	if _mover.selected() != _hero():
		_fail("could not select before pausing")
	GameManager.request_pause()
	await get_tree().process_frame
	if _mover.selected() != _hero():
		_fail("the selection was cleared on the way into PAUSE")
	GameManager.resume_from_pause()
	await get_tree().process_frame
	if _mover.selected() != _hero():
		_fail("the selection was cleared on the way out of PAUSE")

	# Out of pause to somewhere else is a real move.
	GameManager.request_pause()
	await get_tree().process_frame
	GameManager.change_state(GameManager.State.MAIN_MENU)
	await get_tree().process_frame
	if _mover.selected() != null:
		_fail("the selection survived PAUSE -> MAIN_MENU")
	_enter(GameManager.State.EXPLORATION)
	await get_tree().process_frame


## A walk locks input and gives it back -- including a walk abandoned by leaving the
## context part way, which is the case that leaks a lock and freezes the game.
func _check_input_is_released() -> void:
	_reset_hero(Vector2i(1, 1))
	_mover.walk(_hero(), Vector2i(1, 7))
	await get_tree().process_frame
	if not _input.is_locked():
		_fail("a walk in flight did not hold input")
	await _mover.move_finished
	await get_tree().process_frame
	if _input.is_locked():
		_fail("input was still held after the walk finished")

	_reset_hero(Vector2i(1, 1))
	_mover.walk(_hero(), Vector2i(1, 7))
	await get_tree().process_frame
	_enter(GameManager.State.DIALOGUE)
	await get_tree().process_frame
	if _input.is_locked():
		_fail("input was still held after a walk was abandoned by a context change")
	_enter(GameManager.State.EXPLORATION)


func _check_finish_step_resumes_cleanly() -> void:
	var ally: Node3D = _units["other"]
	_grid.remove_occupant(ally)
	ally.cell = Vector2i(8, 8)
	_mover.seconds_per_step = 0.5
	var step_state := {"resumed": false}
	_run_step_and_flag(ally, Vector2i(8, 7), step_state)
	if not _mover.is_stepping(ally) or ally.cell != Vector2i(8, 7):
		_fail("step() did not start tween before finish_step()")
		_mover.seconds_per_step = 0.01
		return
	_mover.finish_step(ally)
	if _mover.is_stepping(ally):
		_fail("finish_step() did not clear active step entry")
	if ally.position.distance_to(IsoMetrics.cell_to_world(Vector2i(8, 7))) > 0.001:
		_fail("finish_step() did not snap sprite to its registered cell")
	await get_tree().process_frame
	if not step_state["resumed"]:
		_fail("finish_step() left awaited _step() coroutine suspended")

	# Active hero walk interrupted by finish_step() + COMBAT transition must snap and release input.
	_reset_hero(Vector2i(1, 1))
	_mover.walk(_hero(), Vector2i(1, 4))
	if not _mover.is_stepping(_hero()) or not _input.is_locked():
		_fail("walk() did not enter step and lock input before finish_step()")
		_mover.seconds_per_step = 0.01
		return
	_mover.finish_step(_hero())
	if _hero().position.distance_to(IsoMetrics.cell_to_world(_hero().cell)) > 0.001:
		_fail("finish_step() did not snap hero sprite to its registered cell")
	_enter(GameManager.State.COMBAT)
	await get_tree().process_frame
	await get_tree().process_frame
	if _mover.is_stepping(_hero()) or _mover.is_walking(_hero()) or _input.is_locked():
		_fail("finish_step() + COMBAT leaked step, walk, or input lock")
	_enter(GameManager.State.EXPLORATION)
	_mover.seconds_per_step = 0.01


func _run_step_and_flag(unit: Node3D, to: Vector2i, state: Dictionary) -> void:
	await _mover.step(unit, to)
	state["resumed"] = true


## `CellStep` is the one copy of the per-cell step both movers go through (#68), so what
## the mover's steps are built on is worth asserting on its own: the cell is written at
## once, the artwork is rewound to where it was, and the tween is what carries it across.
##
## Paired with the mutations that would break it: a helper that skipped the rewind would
## leave the unit placed on arrival and fail the third check, and one that tweened a step
## that does not move would hand back a tween for a facing change and fail the last.
func _check_a_step_is_one_cell_at_a_time() -> void:
	var unit: Node = _units["other"]
	_grid.remove_occupant(unit)
	unit.cell = Vector2i(8, 8)
	var start: Vector3 = unit.position
	var tween := CellStep.start(unit as Node3D, Vector2i(8, 7), 0.2)
	if tween == null:
		_fail("a step onto a neighbouring cell handed back no tween to await")
		return
	if unit.cell != Vector2i(8, 7):
		_fail("the cell was not written before the tween: %s" % unit.cell)
	if not unit.position.is_equal_approx(start):
		_fail("the artwork was not rewound to %s, so the step is a teleport" % start)
	await tween.finished
	var want := IsoMetrics.cell_to_world(Vector2i(8, 7))
	if unit.position.distance_to(want) > 0.001:
		_fail("the step ended at %s, not on cell (8, 7)" % unit.position)
	# A step that does not move is a facing change and has nothing to wait on.
	if CellStep.start(unit as Node3D, Vector2i(8, 7), 0.2) != null:
		_fail("a step onto the cell the unit is already on handed back a tween")


## Walks the hero to `cell` and waits for it to land, answering false if the walk was
## refused -- awaiting a walk that never started is a hang, and a hang reads as a crash
## rather than as the failure it is.
func _walked(cell: Vector2i) -> bool:
	if not _mover.walk(_hero(), cell):
		return false
	await _mover.move_finished
	await get_tree().process_frame
	return true


func _click(cell: Vector2i) -> void:
	EventBus.cell_clicked.emit(cell, _grid.describe(cell))
