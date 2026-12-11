## Holds the rules `PartyFollow` is built on (#52)
##  - followers step one cell at a time, filling the cells the leader most recently left
##  - a follower out of line walks back into place once the leader stops
##  - in a 1-wide corridor the line reverses with the leader instead of jamming
##  - no two units ever stand on one cell
##  - catching up holds input still and gives it back, including when cut short or stuck
##  - a walk cut short by a change of state sets nobody off, then or afterwards, and a walk in line holds no input
##  - followers stand idle once stopped, and one freed without remove_follower drops out of the line
##  - spreading out for a fight keeps followers beside or behind the leader, never between them and the enemy
##
##     godot --headless --path . common/tests/party_follow_contract.tscn
##
## Exits non-zero on failure. Runs on a `GridModel` built here like unit_mover_contract, since nothing needs a camera.
extends Node

const MoverScript := preload("res://levels/unit_mover.gd")
const FollowScript := preload("res://levels/party_follow.gd")
const BillboardScript := preload("res://entities/billboard.gd")
## Real sheets, so the walk and idle animations a follower is left on can be checked
const ARCHER_FRAMES := preload("res://common/assets/characters/archer/sprite_sheets/archer_frames.tres")

## Frames to wait for followers to settle before calling it a hang, about ten seconds at 60 fps
const MAX_FRAMES := 600

var _failures: PackedStringArray = []
var _grid: GridModel = null
var _mover: UnitMover = null
var _follow: PartyFollow = null
var _input: InputController = null
var _leader: Node3D = null
var _first: Node3D = null
var _second: Node3D = null
## Off while a check teleports units into place, which may pass through each other's cells
var _watching := false
## Every cell each tracked unit stood on, in order, while _watching
var _visited: Dictionary[Node, Array] = {}


func _ready() -> void:
	await _build()
	if _mover == null or _follow == null or _input == null:
		printerr("party follow contract: setup failed")
		get_tree().quit(1)
		return
	await _check_line_follows_the_trail()
	await _check_new_leader_takes_the_line()
	await _check_corridor()
	await _check_far_follower_catches_up()
	await _check_leaving_exploration_lets_go()
	await _check_cut_short_walk_sets_nobody_off()
	await _check_grid_swap_does_not_start_catch_up()
	await _check_cut_short_catch_up_stands_idle()
	await _check_walk_in_line_holds_no_input()
	await _check_boxed_in_follower_gives_input_back()
	await _check_recruit_joins_the_back()
	await _check_freed_follower_drops_out()
	_check_close_up_cells()
	_check_spread_keeps_followers_behind()
	if _failures.is_empty():
		print("party follow contract: OK")
		get_tree().quit(0)
		return
	for failure in _failures:
		printerr("party follow contract: %s" % failure)
	get_tree().quit(1)


func _fail(message: String) -> void:
	_failures.append(message)


func _build() -> void:
	_grid = GridModel.new(Rect2i(0, 0, 14, 10), TileType.Id.FLOOR)
	Pathfinder.set_grid(_grid)
	_grid.occupancy_changed.connect(_on_occupancy_changed)

	_input = InputController.new()
	add_child(_input)
	_mover = MoverScript.new()
	_mover.seconds_per_step = 0.01
	add_child(_mover)
	_mover.bind_input(_input)

	_leader = _unit("leader", Vector2i(2, 2))
	_first = _unit("first", Vector2i(1, 2))
	_second = _unit("second", Vector2i(0, 2))

	_follow = FollowScript.new()
	_follow.mover = _mover
	_follow.leader = _leader
	_follow.followers.assign([_first, _second])
	add_child(_follow)
	_follow.bind_input(_input)
	await get_tree().process_frame
	_enter(GameManager.State.EXPLORATION)


func _unit(unit_name: String, cell: Vector2i) -> Node3D:
	var unit := BillboardScript.new()
	unit.name = unit_name
	unit.frames = ARCHER_FRAMES
	unit.animation = &"idle_down"
	add_child(unit)
	unit.grid = _grid
	unit.cell = cell
	return unit


## Records every cell change as the grid reports it, rather than once a frame, so no step can fall between samples
func _on_occupancy_changed(cell: Vector2i) -> void:
	if not _watching:
		return
	if _grid.occupants_at(cell).size() > 1:
		_fail("two units stood on %s at once" % cell)
	for unit: Node in _visited:
		var cells: Array = _visited[unit]
		if cells.is_empty() or cells[-1] != unit.cell:
			cells.append(unit.cell)


## Teleports the party into place and starts a fresh trail, the way a new map does
func _place(leader_cell: Vector2i, first_cell: Vector2i, second_cell: Vector2i) -> void:
	_watching = false
	_leader.cell = leader_cell
	_first.cell = first_cell
	_second.cell = second_cell
	EventBus.grid_ready.emit(_grid)
	_visited.clear()
	for unit: Node in [_leader, _first, _second]:
		_visited[unit] = [unit.cell]
	_watching = true


## Walks the leader to `cell` and waits for followers to settle, false if the walk was refused or never settled
func _walk_and_settle(cell: Vector2i) -> bool:
	if not _mover.walk(_leader, cell):
		_fail("refused a walk to %s" % cell)
		return false
	await _mover.move_finished
	return await _settled()


func _settled() -> bool:
	for _frame in MAX_FRAMES:
		if not _follow.is_settling() and not _input.is_locked():
			return true
		await get_tree().process_frame
	_fail("followers never settled")
	return false


## Every follower step is to a neighbouring cell. A follower that jumped would pass every "where did it end up" check
func _check_steps_are_single_cells(unit: Node) -> void:
	var cells: Array = _visited[unit]
	for i in range(1, cells.size()):
		if PathGrid.distance(cells[i - 1], cells[i]) != 1:
			_fail("%s jumped from %s to %s" % [unit.name, cells[i - 1], cells[i]])


func _check_line_follows_the_trail() -> void:
	_place(Vector2i(2, 2), Vector2i(1, 2), Vector2i(0, 2))
	if not await _walk_and_settle(Vector2i(9, 2)):
		return
	if _first.cell != Vector2i(8, 2) or _second.cell != Vector2i(7, 2):
		_fail("line ended at %s and %s, not (8, 2) and (7, 2)" % [_first.cell, _second.cell])
	if _visited[_first].size() != 8:
		_fail("the first follower took %d steps for the leader's 7" % (_visited[_first].size() - 1))
	_check_steps_are_single_cells(_first)
	_check_steps_are_single_cells(_second)


func _check_far_follower_catches_up() -> void:
	_place(Vector2i(2, 5), Vector2i(2, 9), Vector2i(0, 0))
	if not _mover.walk(_leader, Vector2i(6, 5)):
		_fail("refused a walk to (6, 5)")
		return
	await _mover.move_finished
	if not _follow.is_settling() or not _input.is_locked():
		_fail("followers out of line did not hold input while catching up")
	if not await _settled():
		return
	# The first follower's route back is the pathfinder's pick, so the second's exact cell isn't fixed
	if _first.cell != Vector2i(5, 5):
		_fail("the first follower caught up to %s, not (5, 5) behind the leader" % _first.cell)
	if PathGrid.distance(_second.cell, _first.cell) != 1 or _second.cell == _leader.cell:
		_fail("the second follower ended on %s, not next to the first on %s" % [_second.cell, _first.cell])
	_check_steps_are_single_cells(_first)
	_check_steps_are_single_cells(_second)


func _check_leaving_exploration_lets_go() -> void:
	_place(Vector2i(2, 5), Vector2i(2, 9), Vector2i(0, 0))
	_mover.walk(_leader, Vector2i(6, 5))
	await _mover.move_finished
	_enter(GameManager.State.DIALOGUE)
	await get_tree().process_frame
	if _follow.is_settling() or _input.is_locked():
		_fail("leaving exploration mid catch-up still held input")
	var stopped_at: Vector2i = _first.cell
	for _frame in 10:
		await get_tree().process_frame
	if _first.cell != stopped_at:
		_fail("a follower kept walking after exploration ended")
	_enter(GameManager.State.EXPLORATION)


## The reported case: leaving exploration partway through the leader's walk, not after it
func _check_cut_short_walk_sets_nobody_off() -> void:
	_place(Vector2i(2, 5), Vector2i(2, 9), Vector2i(0, 0))
	_mover.walk(_leader, Vector2i(10, 5))
	await _mover.step_taken
	await _mover.step_taken
	# Out of the step's own signal first, so the change of state lands between steps the way a key press would
	await get_tree().process_frame
	_enter(GameManager.State.DIALOGUE)
	for _frame in 10:
		await get_tree().process_frame
	if _follow.is_settling() or _input.is_locked():
		_fail("a walk cut short by a change of state still started a catch-up, locks %s" % [_input.active_locks()])
	var first_at: Vector2i = _first.cell
	var second_at: Vector2i = _second.cell
	_enter(GameManager.State.EXPLORATION)
	for _frame in 20:
		await get_tree().process_frame
	if _first.cell != first_at or _second.cell != second_at:
		_fail("followers walked back into line after a walk cut short, to %s and %s" % [_first.cell, _second.cell])


func _check_grid_swap_does_not_start_catch_up() -> void:
	_place(Vector2i(2, 5), Vector2i(2, 9), Vector2i(0, 0))
	_mover.walk(_leader, Vector2i(10, 5))
	await _mover.step_taken
	await get_tree().process_frame
	var completions: Array[bool] = []
	var record := func(unit: Node, _cell: Vector2i) -> void:
		if unit == _leader:
			completions.append(_follow.is_settling())
	_mover.move_finished.connect(record)
	var first_at: Vector2i = _first.cell
	var second_at: Vector2i = _second.cell
	EventBus.grid_ready.emit(_grid)
	if not completions.is_empty():
		_fail("grid swap finished a walk before follower listeners reset their state")
	await get_tree().process_frame
	await get_tree().process_frame
	_mover.move_finished.disconnect(record)
	if completions != [false] or _first.cell != first_at or _second.cell != second_at or _input.is_locked():
		_fail("a grid swap did not finish the walk cleanly without starting catch-up")


func _check_cut_short_catch_up_stands_idle() -> void:
	_place(Vector2i(2, 5), Vector2i(2, 9), Vector2i(0, 0))
	if not _mover.walk(_leader, Vector2i(6, 5)):
		_fail("refused a walk to (6, 5)")
		return
	await _mover.move_finished
	for _frame in 3:
		await get_tree().process_frame
	var was_walking := String(_first.animation).begins_with("walk")
	_enter(GameManager.State.DIALOGUE)
	if not was_walking:
		_fail("the follower wasn't walking back yet, so the idle check below proves nothing")
	if not String(_first.animation).begins_with("idle"):
		_fail("a catch-up cut short left the follower on %s" % _first.animation)
	_enter(GameManager.State.EXPLORATION)


func _check_walk_in_line_holds_no_input() -> void:
	_place(Vector2i(2, 2), Vector2i(1, 2), Vector2i(0, 2))
	if not _mover.walk(_leader, Vector2i(5, 2)):
		_fail("refused a walk to (5, 2)")
		return
	await _mover.move_finished
	if _follow.is_settling() or _input.is_locked():
		_fail("a walk with the line intact held input after it, locks %s" % [_input.active_locks()])
	if not await _settled():
		return
	for _frame in 5:
		await get_tree().process_frame
	if not String(_first.animation).begins_with("idle") or not String(_second.animation).begins_with("idle"):
		_fail("followers in line ended on %s and %s, not idle" % [_first.animation, _second.animation])


## Handing the lead to the back of the line: they are selected, and the others walk in behind
func _check_new_leader_takes_the_line() -> void:
	_place(Vector2i(4, 4), Vector2i(3, 4), Vector2i(2, 4))
	_follow.set_leader(_second)
	if _follow.leader != _second or _follow.followers != [_leader, _first] or _mover.selected() != _second:
		_fail("set_leader left %s leading %s" % [_follow.leader.name, _follow.followers])
	if not _mover.walk(_second, Vector2i(2, 8)):
		_fail("refused the new leader a walk to (2, 8)")
		return
	await _mover.move_finished
	if not await _settled():
		return
	if _second.cell != Vector2i(2, 8) or not _is_line(_second, [_leader, _first]):
		_fail("behind the new leader the line ended at %s, %s, %s" % [_second.cell, _leader.cell, _first.cell])
	_follow.set_leader(_leader)
	_follow.followers.assign([_first, _second])


## A 1-wide hall with a dead end, where nobody can get past anybody
func _check_corridor() -> void:
	var walls: Array[Vector2i] = []
	for x in 14:
		walls.append_array([Vector2i(x, 4), Vector2i(x, 6)])
	walls.append(Vector2i(11, 5))
	for wall in walls:
		_grid.set_terrain(wall, TileType.Id.WALL)
	var third := _unit("third", Vector2i(0, 0))
	_follow.add_follower(third)
	third.cell = Vector2i(2, 5)
	_place(Vector2i(5, 5), Vector2i(4, 5), Vector2i(3, 5))
	_visited[third] = [third.cell]
	var rest: Array = [_first, _second, third]
	# Back through the line, forward into the dead end, out again, one more cell, then back through
	for cell: Vector2i in [Vector2i(1, 5), Vector2i(10, 5), Vector2i(2, 5),
			Vector2i(1, 5), Vector2i(7, 5)]:
		if not await _walk_and_settle(cell):
			break
		if _leader.cell != cell or not _is_line(_leader, rest):
			_fail("in the corridor, a walk to %s left the party at %s, %s, %s, %s"
					% [cell, _leader.cell, _first.cell, _second.cell, third.cell])
			break
	# The same with the lead handed to whoever is in the middle of the line, once their last step lands
	await get_tree().create_timer(_mover.seconds_per_step * 5).timeout
	var middle: Node3D = _follow.followers.filter(func(unit: Node) -> bool:
		return PathGrid.distance(unit.cell, _leader.cell) == 2)[0]
	_follow.set_leader(middle)
	for cell: Vector2i in [Vector2i(1, 5), Vector2i(9, 5)]:
		var others: Array = [_leader, _first, _second, third].filter(func(unit: Node) -> bool: return unit != middle)
		if not _mover.walk(middle, cell):
			_fail("refused the new leader a walk along the corridor to %s" % cell)
			break
		await _mover.move_finished
		if not await _settled():
			break
		if middle.cell != cell or not _is_line(middle, others):
			_fail("behind a leader from mid-line, a walk to %s did not end in a line" % cell)
			break
	for unit: Node in [_first, _second, third]:
		_check_steps_are_single_cells(unit)
	_follow.set_leader(_leader)
	_follow.remove_follower(third)
	_follow.followers.assign([_first, _second])
	_visited.erase(third)
	third.free()
	for wall in walls:
		_grid.set_terrain(wall, TileType.Id.FLOOR)


## Whether the others trail off head one neighbouring cell at a time, in whatever order
func _is_line(head: Node, rest: Array) -> bool:
	var at: Vector2i = head.cell
	var waiting := rest.duplicate()
	while not waiting.is_empty():
		var next := waiting.filter(func(unit: Node) -> bool: return PathGrid.distance(unit.cell, at) == 1)
		if next.is_empty():
			return false
		at = next[0].cell
		waiting.erase(next[0])
	return true


func _check_boxed_in_follower_gives_input_back() -> void:
	var walls: Array[Vector2i] = [Vector2i(11, 8), Vector2i(13, 8), Vector2i(12, 7), Vector2i(12, 9)]
	for wall in walls:
		_grid.set_terrain(wall, TileType.Id.WALL)
	_place(Vector2i(2, 2), Vector2i(12, 8), Vector2i(1, 2))
	if await _walk_and_settle(Vector2i(5, 2)) and _first.cell != Vector2i(12, 8):
		_fail("a walled-in follower moved to %s" % _first.cell)
	for wall in walls:
		_grid.set_terrain(wall, TileType.Id.FLOOR)


func _check_recruit_joins_the_back() -> void:
	var third := _unit("third", Vector2i(5, 7))
	_follow.add_follower(third)
	_place(Vector2i(2, 3), Vector2i(1, 3), Vector2i(0, 3))
	_visited[third] = [third.cell]
	if await _walk_and_settle(Vector2i(6, 3)) and third.cell != Vector2i(3, 3):
		_fail("a recruit ended at %s, not at the back of the line on (3, 3)" % third.cell)
	_follow.remove_follower(third)
	_visited.erase(third)
	third.queue_free()


## Freed with no remove_follower, as a scene change or a careless caller would
func _check_freed_follower_drops_out() -> void:
	var extra := _unit("extra", Vector2i(9, 9))
	_follow.add_follower(extra)
	_place(Vector2i(4, 7), Vector2i(3, 7), Vector2i(2, 7))
	extra.free()
	if not await _walk_and_settle(Vector2i(8, 7)):
		return
	if _follow.followers.size() != 2:
		_fail("a freed follower is still in the line of %d" % _follow.followers.size())
	if _first.cell != Vector2i(7, 7) or _second.cell != Vector2i(6, 7):
		_fail("the line after a freed follower ended at %s and %s" % [_first.cell, _second.cell])


func _check_close_up_cells() -> void:
	# 1-wide corridor with an antechamber, an enemy ahead, and an NPC in the upper alcove.
	var corridor_cells: Array[Vector2i] = [
		Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2), Vector2i(5, 2), Vector2i(6, 2),
		Vector2i(3, 1), Vector2i(3, 3), Vector2i(4, 1),
	]
	var corridor := PathGrid.new(corridor_cells)
	var blocked: Dictionary[Vector2i, bool] = {
		Vector2i(6, 2): true, # enemy ahead
		Vector2i(4, 1): true, # bystander NPC beside corridor
		Vector2i(3, 1): true, # NPC in upper alcove
	}
	var strung_out: Array[Vector2i] = [Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2)]
	var closed := FollowScript.close_up_cells(Vector2i(5, 2), strung_out, corridor, blocked)
	var expected_corridor: Array[Vector2i] = [
		Vector2i(5, 2), Vector2i(4, 2), Vector2i(3, 2), Vector2i(2, 2), Vector2i(3, 3),
	]
	if closed != expected_corridor:
		_fail("corridor close-up returned %s, expected %s" % [closed, expected_corridor])

	# With the upper alcove unblocked, equidistant antechamber cells tie-break by (y, x).
	var alcove_closed := FollowScript.close_up_cells(
		Vector2i(5, 2),
		strung_out,
		corridor,
		{Vector2i(6, 2): true, Vector2i(4, 1): true}
	)
	var expected_alcove: Array[Vector2i] = [
		Vector2i(5, 2), Vector2i(4, 2), Vector2i(3, 2), Vector2i(2, 2), Vector2i(3, 1),
	]
	if alcove_closed != expected_alcove:
		_fail("alcove close-up returned %s, expected %s" % [alcove_closed, expected_alcove])

	# Open room: followers already adjacent to the hero keep their real cells.
	var room := PathGrid.from_size(7, 7)
	var beside: Array[Vector2i] = [Vector2i(3, 4), Vector2i(2, 3)]
	var room_closed := FollowScript.close_up_cells(Vector2i(3, 3), beside, room, {Vector2i(4, 3): true})
	var expected_room: Array[Vector2i] = [Vector2i(3, 3), Vector2i(3, 4), Vector2i(2, 3)]
	if room_closed != expected_room:
		_fail("open room close-up moved adjacent followers to %s" % [room_closed])

	# Null PathGrid fallback preserves [hero_cell] + follower_cells.
	var fallback := FollowScript.close_up_cells(Vector2i(3, 3), beside, null, {})
	if fallback != expected_room:
		_fail("null PathGrid fallback returned %s" % [fallback])


## The mage, recruited last, used to open corridor fights next to the enemy: whoever spreads out last
## takes what the others left, and the nearest such cells were the ones in front of the leader.
func _check_spread_keeps_followers_behind() -> void:
	# 2-wide corridor, the line walking +x behind the leader, an enemy three cells ahead
	var corridor := PathGrid.from_size(12, 2)
	var hero := Vector2i(5, 0)
	var enemy := Vector2i(8, 0)
	var blocked: Dictionary[Vector2i, bool] = {enemy: true}
	var line: Array[Vector2i] = [Vector2i(4, 0), Vector2i(3, 0), Vector2i(2, 0)]

	var blind := FollowScript.spread_cells(hero, line, corridor, blocked)
	var expected_blind: Array[Vector2i] = [hero, Vector2i(3, 0), Vector2i(4, 1), Vector2i(7, 0)]
	if blind != expected_blind:
		_fail("spread without threats returned %s, expected the old layout %s" % [blind, expected_blind])

	var threats: Array[Vector2i] = [enemy]
	var aware := FollowScript.spread_cells(hero, line, corridor, blocked, 2, 4, threats)
	var expected_aware: Array[Vector2i] = [hero, Vector2i(3, 0), Vector2i(4, 1), Vector2i(1, 0)]
	if aware != expected_aware:
		_fail("spread with the enemy at %s returned %s, expected %s" % [enemy, aware, expected_aware])
	for index in range(1, aware.size()):
		var cell := aware[index]
		if cell.x > hero.x or PathGrid.distance(cell, enemy) < PathGrid.distance(hero, enemy):
			_fail("follower %d opened the fight on %s, ahead of the leader on %s" % [index, cell, hero])

	# Nowhere beside or behind in reach: a follower still gets a cell rather than none
	var stub := PathGrid.from_size(7, 1)
	var cramped := FollowScript.spread_cells(
		Vector2i(1, 0), [Vector2i(0, 0)] as Array[Vector2i], stub, {Vector2i(6, 0): true}, 2, 4, [Vector2i(6, 0)] as Array[Vector2i]
	)
	if cramped.size() != 2 or cramped[1] == Vector2i(1, 0) or cramped[1] == Vector2i(6, 0):
		_fail("a cramped spread with only cells ahead returned %s" % [cramped])


## Puts the state machine in `state` by the legal route, as unit_mover_contract does
func _enter(state: int) -> void:
	while GameManager.current_state != state:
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
