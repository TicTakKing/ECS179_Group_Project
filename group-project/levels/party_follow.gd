class_name PartyFollow
extends Node
## Followers walk behind the leader in exploration, each stepping into the cell the unit ahead of it just left (#52)
## Steps go through UnitMover, so a follower faces, tweens and keeps the grid's occupancy the same way a walk does
## No regroup after combat, since fights happen off the map and nothing in the world moves during one

const LOCK_REASON := InputController.FOLLOW_LOCK
## Beats a catch-up may run, so followers that can't settle still give input back
const MAX_BEATS := 64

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
## A manually positioned ally stays put until the player sends the leader on a new walk.
var _manual_followers: Dictionary[int, bool] = {}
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
	mover.bind_controllable(_is_party_member, leader)
	mover.move_started.connect(_on_move_started)
	mover.step_taken.connect(_on_step_taken)
	mover.move_finished.connect(_on_move_finished)
	mover.ally_yielded.connect(_on_ally_yielded)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.grid_ready.connect(func(_grid: GridModel) -> void: _restart())
	_restart()


## Called by Main like UnitMover's, so a catch-up can hold input still while followers walk
func bind_input(input: InputController) -> void:
	_input = input


## Puts unit at the back of the line, for an NPC recruited in the world
func _is_party_member(unit: Node) -> bool:
	return unit == leader or followers.has(unit)


func add_follower(unit: Node3D) -> void:
	if unit != leader and not followers.has(unit):
		followers.append(unit)


## Takes unit out of the line. A follower freed without this drops out on its own.
func remove_follower(unit: Node3D) -> void:
	followers.erase(unit)
	_left.erase(unit.get_instance_id())
	_last_step.erase(unit.get_instance_id())
	_manual_followers.erase(unit.get_instance_id())


## True while followers are walking back into line after the leader stopped
func is_settling() -> bool:
	return _settling


func _on_move_started(unit: Node) -> void:
	if unit == leader:
		_manual_followers.clear()
		_cancel_settle()
	elif followers.has(unit):
		var id := unit.get_instance_id()
		_manual_followers[id] = true
		_left.erase(id)


func _on_ally_yielded(unit: Node) -> void:
	var id := unit.get_instance_id()
	_left.erase(id)
	_last_step.erase(id)


func _on_step_taken(unit: Node, cell: Vector2i) -> void:
	_prune()
	if followers.has(unit):
		# Walked by hand, so whoever is behind it waits for its next step rather than chasing an old one
		_left.erase(unit.get_instance_id())
		return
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
	if _manual_followers.has(follower.get_instance_id()) or mover.is_walking(follower) \
			or (not allow_active_step and mover.is_stepping(follower)):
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
		if _last_step.has(id) and not _manual_followers.has(id) and not mover.is_walking(follower):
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
	_manual_followers.clear()
	_walk_context = -1
	if is_instance_valid(leader):
		_leader_at = leader.cell


## A real change of state stops any catch-up and gives input back at once, the same way UnitMover drops a walk
## PAUSE, and coming back from it to the same state, hold everything as it is
func _on_state_changed(new_state: int) -> void:
	if new_state == GameManager.State.PAUSE or new_state == _context_state:
		return
	_context_state = new_state
	_context += 1
	_abandon()
