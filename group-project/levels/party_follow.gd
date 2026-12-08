class_name PartyFollow
extends Node
## Followers walk behind the leader in exploration, each stepping into the cell the unit ahead of it just left (#52)
## Steps go through UnitMover, so a follower faces, tweens and keeps the grid's occupancy the same way a walk does
## In-place fights can reposition the marching line before exploration resumes.

const LOCK_REASON := InputController.FOLLOW_LOCK
## Beats a catch-up may run, so followers that can't settle still give input back
const MAX_BEATS := 64

signal leader_changed(new_leader: Node3D)

@export var mover: UnitMover
@export var leader: Node3D
## In marching order: the first walks behind the leader, each next one behind the one before
@export var followers: Array[Node3D] = []

## The cell each unit last stepped off, by instance id, which the unit behind it heads for
## Keyed by id rather than node, so a follower freed without remove_follower leaves nothing invalid behind
var _left: Dictionary[int, Vector2i] = {}
var _leader_at := Vector2i.ZERO
## Last step each follower took, by instance id, so it idles facing the way it walked
var _last_step: Dictionary[int, Vector2i] = {}
var _input: InputController = null
var _settling := false
## Bumped when a catch-up is dropped or replaced, so a pending one stops at its next beat
var _settle_id := 0
## The last state other than PAUSE, so a pause round trip isn't mistaken for leaving exploration
var _context_state := -1
## Bumped on every real change of state, so a walk cut short by one is told apart from a whole one
var _context := 0
## The context the leader's current walk took its first step in, -1 between walks
var _walk_context := -1


func _ready() -> void:
	_context_state = GameManager.current_state
	mover.bind_exploration_party(_is_party_member, leader)
	mover.move_started.connect(_on_move_started)
	mover.step_taken.connect(_on_step_taken)
	mover.move_finished.connect(_on_move_finished)
	mover.ally_yielded.connect(_on_ally_yielded)
	mover.request_lead = set_leader
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.grid_ready.connect(func(_grid: GridModel) -> void: _restart())
	_restart()


## Called by Main like UnitMover's, so a catch-up can hold input still while followers walk
func bind_input(input: InputController) -> void:
	_input = input


## Puts unit at the head of the line, and the old leader first behind it
func set_leader(unit: Node3D) -> void:
	if unit == leader or not followers.has(unit):
		return
	_cancel_settle()
	followers.erase(unit)
	followers.push_front(leader)
	leader = unit
	mover.bind_exploration_party(_is_party_member, leader)
	_restart()
	leader_changed.emit(leader)


func _is_party_member(unit: Node) -> bool:
	return unit == leader or followers.has(unit)


## Puts unit at the back of the line, for an NPC recruited in the world
func add_follower(unit: Node3D) -> void:
	if unit != leader and not followers.has(unit):
		followers.append(unit)


## Takes unit out of the line. A follower freed without this drops out on its own.
func remove_follower(unit: Node3D) -> void:
	followers.erase(unit)
	_left.erase(unit.get_instance_id())
	_last_step.erase(unit.get_instance_id())


## True while followers are walking back into line after the leader stopped
func is_settling() -> bool:
	return _settling


func _on_move_started(unit: Node) -> void:
	if unit == leader:
		_cancel_settle()


func _on_ally_yielded(unit: Node) -> void:
	var id := unit.get_instance_id()
	_left.erase(id)
	_last_step.erase(id)


func _on_step_taken(unit: Node, cell: Vector2i) -> void:
	_prune()
	if unit != leader:
		return
	if _walk_context < 0:
		_walk_context = _context
	# The leader setting off again makes anything still pending from its last walk out of date
	_cancel_settle()
	# A leader that didn't come from the next cell over was moved some other way, with no footstep to follow
	if PathGrid.distance(_leader_at, cell) == 1:
		_left[leader.get_instance_id()] = _leader_at
	else:
		_left.erase(leader.get_instance_id())
	_leader_at = cell
	_beat(false)


func _on_move_finished(unit: Node, _cell: Vector2i) -> void:
	if unit != leader:
		return
	# UnitMover reports a walk cut short by a change of state too, and that one must not set followers off
	var whole := _walk_context == _context and GameManager.is_state(GameManager.State.EXPLORATION)
	_walk_context = -1
	if whole:
		_settle()


## Moves each follower one cell toward the cell the unit ahead of it left, answering whether anyone moved
## catch_up lets a follower that isn't next to that cell take a longer route there
func _beat(catch_up: bool) -> bool:
	_prune()
	var moved := false
	var ahead: Node = leader
	# Front to back, so each follower steps into a cell the one ahead has already left this beat
	for follower in followers:
		var next: Variant = _next_cell(follower, ahead, catch_up)
		ahead = follower
		if next == null:
			continue
		_left[follower.get_instance_id()] = follower.cell
		_last_step[follower.get_instance_id()] = next - follower.cell
		# Not awaited, so every follower steps on the same beat
		mover.step(follower, next)
		moved = true
	return moved


## Whether a catch-up beat would move anyone, without moving them
func _anyone_out_of_line() -> bool:
	_prune()
	var ahead: Node = leader
	for follower in followers:
		if _next_cell(follower, ahead, true, true) != null:
			return true
		ahead = follower
	return false


## The cell follower steps to this beat behind ahead, null when it stays put
func _next_cell(follower: Node, ahead: Node, catch_up: bool, allow_active_step := false) -> Variant:
	if not allow_active_step and mover.is_stepping(follower):
		return null
	var ahead_id := ahead.get_instance_id()
	if not _left.has(ahead_id) or follower.cell == _left[ahead_id]:
		return null
	var next: Vector2i = _left[ahead_id]
	if PathGrid.distance(follower.cell, next) != 1:
		# Take longer routes only once the leader has stopped.
		if not catch_up:
			return null
		var route: Array[Vector2i] = Pathfinder.find_path(follower.cell, next)
		if route.size() < 2:
			return null
		next = route[1]
	if follower.grid != null and follower.grid.is_occupied(next):
		return null
	return next


## After the leader stops, walks out-of-line followers back into place, holding input only while one is on its way
func _settle() -> void:
	_cancel_settle()
	var settle := _settle_id
	# Decided now rather than after the wait, so input is held from the moment the walk ends
	var catching_up := _anyone_out_of_line()
	if catching_up:
		_settling = true
		if _input != null:
			_input.lock(LOCK_REASON)
	# The step each follower took alongside the leader's last one is still tweening, so it lands first
	await create_tween().tween_interval(mover.seconds_per_step).finished
	if settle != _settle_id:
		return
	if catching_up:
		for _beat_index in MAX_BEATS:
			if not _beat(true):
				break
			await create_tween().tween_interval(mover.seconds_per_step).finished
			if settle != _settle_id:
				return
	_idle()
	_finish_settling()


## Stands every follower that has walked at idle, facing the way it last stepped
func _idle() -> void:
	_prune()
	for follower in followers:
		var id := follower.get_instance_id()
		if _last_step.has(id):
			mover.face(follower, &"idle", _last_step[id])


## Drops followers freed without remove_follower, so the line closes up behind them
func _prune() -> void:
	for i in range(followers.size() - 1, -1, -1):
		if not is_instance_valid(followers[i]):
			followers.remove_at(i)


func _cancel_settle() -> void:
	_settle_id += 1
	_finish_settling()


func _finish_settling() -> void:
	if not _settling:
		return
	_settling = false
	if _input != null:
		_input.release(LOCK_REASON)


## Stops any catch-up and stands followers still, so one cut off mid-step doesn't walk in place
func _abandon() -> void:
	_cancel_settle()
	_idle()


func _restart() -> void:
	_abandon()
	_left.clear()
	_walk_context = -1
	if is_instance_valid(leader):
		_leader_at = leader.cell


## Drop old footsteps after the exploration bodies return to the grid.
func reset_after_combat() -> void:
	_restart()


## Places the party in marching order starting at `hero_cell` and closing followers up into the
## nearest reachable cells so corridor fights do not strand trailing allies outside sight or range (#192).
static func close_up_cells(
	hero_cell: Vector2i,
	follower_cells: Array[Vector2i],
	paths: PathGrid,
	blocked: Dictionary[Vector2i, bool],
) -> Array[Vector2i]:
	var result: Array[Vector2i] = [hero_cell]
	if paths == null:
		result.append_array(follower_cells)
		return result
	var steps := paths.steps_from([hero_cell], blocked)
	steps.erase(hero_cell)
	var taken: Dictionary[Vector2i, bool] = {hero_cell: true}
	for current_cell in follower_cells:
		var chosen := _pick_close_up_cell(current_cell, steps, taken)
		taken[chosen] = true
		steps.erase(chosen)
		result.append(chosen)
	return result


static func _pick_close_up_cell(
	current_cell: Vector2i,
	steps: Dictionary[Vector2i, int],
	taken: Dictionary[Vector2i, bool],
) -> Vector2i:
	var min_steps := -1
	for cell: Vector2i in steps:
		if taken.has(cell):
			continue
		var step_dist: int = steps[cell]
		if min_steps < 0 or step_dist < min_steps:
			min_steps = step_dist
	if min_steps < 0:
		return current_cell
	if steps.has(current_cell) and not taken.has(current_cell) and steps[current_cell] == min_steps:
		return current_cell
	var best := current_cell
	var best_dist := -1
	for cell: Vector2i in steps:
		if taken.has(cell) or steps[cell] != min_steps:
			continue
		var dist := PathGrid.distance(cell, current_cell)
		if best_dist < 0 or dist < best_dist \
				or (dist == best_dist and (cell.y < best.y or (cell.y == best.y and cell.x < best.x))):
			best = cell
			best_dist = dist
	return best


## A real change of state stops any catch-up and gives input back at once, the same way UnitMover drops a walk
## PAUSE, and coming back from it to the same state, hold everything as it is
func _on_state_changed(new_state: int) -> void:
	if new_state == GameManager.State.PAUSE or new_state == _context_state:
		return
	_context_state = new_state
	_context += 1
	_abandon()
