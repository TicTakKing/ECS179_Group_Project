class_name PartyFollow
extends Node
## Followers walk behind the leader in exploration, each stepping into the cell the unit ahead of it just left (#52)
## Steps go through UnitMover, so a follower faces, tweens and keeps the grid's occupancy the same way a walk does
## No regroup after combat, since fights happen off the map and nothing in the world moves during one

const LOCK_REASON := &"party_follow"
## Beats a catch-up may run, so followers that can't settle still give input back
const MAX_BEATS := 64

@export var mover: UnitMover
@export var leader: Node3D
## In marching order: the first walks behind the leader, each next one behind the one before
@export var followers: Array[Node3D] = []

## The cell each unit last stepped off, which the unit behind it heads for
var _left: Dictionary[Node, Vector2i] = {}
var _leader_at := Vector2i.ZERO
## Last step each follower took, so it idles facing the way it walked
var _last_step: Dictionary[Node, Vector2i] = {}
var _input: InputController = null
var _settling := false
## Bumped when a catch-up is abandoned, so its loop stops at the next beat
var _settle_id := 0


func _ready() -> void:
	mover.step_taken.connect(_on_step_taken)
	mover.move_finished.connect(_on_move_finished)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.grid_ready.connect(func(_grid: GridModel) -> void: _restart())
	_restart()


## Called by Main like UnitMover's, so a catch-up can hold input still while followers walk
func bind_input(input: InputController) -> void:
	_input = input


## Puts unit at the back of the line, for an NPC recruited in the world
func add_follower(unit: Node3D) -> void:
	if unit != leader and not followers.has(unit):
		followers.append(unit)


func remove_follower(unit: Node3D) -> void:
	followers.erase(unit)
	_left.erase(unit)
	_last_step.erase(unit)


## True while followers are walking back into line after the leader stopped
func is_settling() -> bool:
	return _settling


func _on_step_taken(unit: Node, cell: Vector2i) -> void:
	if followers.has(unit):
		# Walked by hand, so whoever is behind it waits for its next step rather than chasing an old one
		_left.erase(unit)
		return
	if unit != leader:
		return
	# A leader that didn't come from the next cell over was moved some other way, with no footstep to follow
	if PathGrid.distance(_leader_at, cell) == 1:
		_left[leader] = _leader_at
	else:
		_left.erase(leader)
	_leader_at = cell
	_beat(false)


func _on_move_finished(unit: Node, _cell: Vector2i) -> void:
	if unit == leader:
		_settle()


## Moves each follower one cell toward the cell the unit ahead of it left, answering whether anyone moved
## catch_up lets a follower that isn't next to that cell take a longer route there
func _beat(catch_up: bool) -> bool:
	var moved := false
	var ahead: Node = leader
	# Front to back, so each follower steps into a cell the one ahead has already left this beat
	for follower in followers:
		if not is_instance_valid(follower):
			continue
		var next: Variant = _next_cell(follower, ahead, catch_up)
		ahead = follower
		if next == null:
			continue
		_left[follower] = follower.cell
		_last_step[follower] = next - follower.cell
		# Not awaited, so every follower steps on the same beat
		mover.step(follower, next)
		moved = true
	return moved


## The cell follower steps to this beat behind ahead, null when it stays put
func _next_cell(follower: Node, ahead: Node, catch_up: bool) -> Variant:
	if not _left.has(ahead) or follower.cell == _left[ahead]:
		return null
	var next: Vector2i = _left[ahead]
	if PathGrid.distance(follower.cell, next) != 1:
		# Mid-walk a longer route could cross the leader's, which UnitMover took once at the start and won't recheck
		if not catch_up:
			return null
		var route: Array[Vector2i] = Pathfinder.find_path(follower.cell, next)
		if route.size() < 2:
			return null
		next = route[1]
	if follower.grid != null and follower.grid.is_occupied(next):
		return null
	return next


## After the leader stops, walks out-of-line followers back into place, holding input until they're there
func _settle() -> void:
	_settle_id += 1
	var settle := _settle_id
	_settling = true
	if _input != null:
		_input.lock(LOCK_REASON)
	for _beat_index in MAX_BEATS:
		# Each beat waits out a step first, which also lets the last step taken alongside the leader finish its tween
		await create_tween().tween_interval(mover.seconds_per_step).finished
		if settle != _settle_id or not _beat(true):
			break
	if settle != _settle_id:
		return
	await create_tween().tween_interval(mover.seconds_per_step).finished
	if settle != _settle_id:
		return
	for follower: Node in _last_step:
		if is_instance_valid(follower):
			mover.face(follower, &"idle", _last_step[follower])
	_finish_settling()


func _finish_settling() -> void:
	if not _settling:
		return
	_settling = false
	if _input != null:
		_input.release(LOCK_REASON)


func _restart() -> void:
	_abandon()
	_left.clear()
	if is_instance_valid(leader):
		_leader_at = leader.cell


func _abandon() -> void:
	_settle_id += 1
	_finish_settling()


## Leaving exploration gives input back at once, the same way UnitMover drops a walk. PAUSE holds everything as is.
func _on_state_changed(new_state: int) -> void:
	if new_state != GameManager.State.PAUSE and new_state != GameManager.State.EXPLORATION:
		_abandon()
