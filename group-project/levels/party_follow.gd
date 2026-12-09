class_name PartyFollow
extends Node
## Followers walk behind the leader in exploration, filling the cells the leader most recently left (#52)
## Whoever is nearest takes the nearest of those cells, so a leader turning back down a corridor
## reverses the line instead of leaving everyone trying to squeeze past each other
## Steps go through UnitMover, so a follower faces, tweens and keeps the grid's occupancy the same way a walk does
## In-place fights can reposition the marching line before exploration resumes.

const LOCK_REASON := InputController.FOLLOW_LOCK
## Beats a catch-up may run, so followers that can't settle still give input back
const MAX_BEATS := 64
## Extra steps a follower will take to walk round the party rather than wait to get through it
const DETOUR_STEPS := 2
const UNREACHABLE := 1 << 20

signal leader_changed(new_leader: Node3D)

@export var mover: UnitMover
@export var leader: Node3D
## Recruit order, which only breaks ties: places in the line go by who is nearest
@export var followers: Array[Node3D] = []

## The leader's cell, then the cells it was on before, most recent first and each only once
## The followers' places are the entries after the first
var _trail: Array[Vector2i] = []
## Last step each follower took, by instance id, so it idles facing the way it walked
## Keyed by id rather than node, so a follower freed without remove_follower leaves nothing invalid behind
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
	_last_step.erase(unit.get_instance_id())


## True while followers are walking back into line after the leader stopped
func is_settling() -> bool:
	return _settling


func _on_move_started(unit: Node) -> void:
	if unit == leader:
		_cancel_settle()


## A yielding ally was faced by UnitMover, so the older step must not turn it back later
func _on_ally_yielded(unit: Node) -> void:
	_last_step.erase(unit.get_instance_id())


func _on_step_taken(unit: Node, cell: Vector2i) -> void:
	_prune()
	if unit != leader:
		return
	if _walk_context < 0:
		_walk_context = _context
	# The leader setting off again makes anything still pending from its last walk out of date
	_cancel_settle()
	_push_trail(cell)
	_beat()


func _on_move_finished(unit: Node, _cell: Vector2i) -> void:
	if unit != leader:
		return
	# UnitMover reports a walk cut short by a change of state too, and that one must not set followers off
	var whole := _walk_context == _context and GameManager.is_state(GameManager.State.EXPLORATION)
	_walk_context = -1
	if whole:
		_settle()


## Moves each follower one cell toward its place, answering whether anyone moved
func _beat() -> bool:
	_prune()
	var places := _places()
	var moved := false
	# Front of the line first, so each follower can step into a cell the one ahead has just left
	for follower: Node in places:
		var next: Variant = _next_cell(follower, places[follower])
		if next == null:
			continue
		_last_step[follower.get_instance_id()] = next - follower.cell
		# Not awaited, so every follower steps on the same beat
		mover.step(follower, next)
		moved = true
	return moved


## Whether a beat would move anyone, without moving them
func _anyone_out_of_line() -> bool:
	_prune()
	var places := _places()
	for follower: Node in places:
		if _next_cell(follower, places[follower], true) != null:
			return true
	return false


## The cell follower steps to this beat on its way to place, null when it stays put
func _next_cell(follower: Node, place: Vector2i, allow_active_step := false) -> Variant:
	if not allow_active_step and mover.is_stepping(follower):
		return null
	var route := _route(follower, place)
	if route.size() < 2:
		return null
	if follower.grid != null and follower.grid.is_occupied(route[1]):
		return null
	return route[1]


## The place each follower is heading for this beat, front of the line first
func _places() -> Dictionary[Node, Vector2i]:
	var places: Dictionary[Node, Vector2i] = {}
	var waiting: Array[Node3D] = followers.duplicate()
	var distances: Dictionary[Node, int] = {}
	for follower in waiting:
		# On the trail, its position there keeps the line in order round a tight turn
		var index := _trail.find(follower.cell)
		distances[follower] = index if index >= 0 else _steps_to_leader(follower)
	for slot in range(1, _trail.size()):
		if waiting.is_empty():
			break
		var cell := _trail[slot]
		var best: Node3D = waiting[0]
		for follower in waiting:
			# Nearest the leader first, then nearest this cell
			if Vector2i(distances[follower], PathGrid.distance(follower.cell, cell)) \
					< Vector2i(distances[best], PathGrid.distance(best.cell, cell)):
				best = follower
		waiting.erase(best)
		places[best] = cell
	return places


## The way to a cell, round the other followers where that costs little. Otherwise it runs through
## them, since they move up too. The leader is never walked through, as its steps start fights.
func _route(follower: Node, to: Vector2i) -> Array[Vector2i]:
	var through := Pathfinder.find_path(follower.cell, to, {}, _follower_cells())
	var around := Pathfinder.find_path(follower.cell, to)
	if around.is_empty() or around.size() > through.size() + DETOUR_STEPS:
		return through
	return around


func _steps_to_leader(follower: Node) -> int:
	var route := Pathfinder.find_path(follower.cell, leader.cell, {}, _follower_cells())
	return UNREACHABLE if route.is_empty() else route.size() - 1


func _follower_cells() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for follower in followers:
		cells[follower.cell] = true
	return cells


func _push_trail(cell: Vector2i) -> void:
	# A leader that didn't come from the next cell over was moved some other way
	if _trail.is_empty() or PathGrid.distance(_trail[0], cell) != 1:
		_lay_trail()
		return
	_trail.erase(cell)
	_trail.push_front(cell)
	# Longer than the line, so a follower that has dropped a little behind is still on it
	if _trail.size() > followers.size() * 2 + 2:
		_trail.resize(followers.size() * 2 + 2)


## Starts the trail from the party as it stands, so everyone has a place from the first step
func _lay_trail() -> void:
	_trail.clear()
	if not is_instance_valid(leader):
		return
	_prune()
	_trail.append(leader.cell)
	var passable := _follower_cells()
	passable[leader.cell] = true
	var nearest: Array[Node3D] = followers.duplicate()
	nearest.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return _steps_to_leader(a) < _steps_to_leader(b))
	for follower in nearest:
		for cell in Pathfinder.find_path(_trail.back(), follower.cell, {}, passable):
			if not _trail.has(cell):
				_trail.append(cell)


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
			if not _beat():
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
	_walk_context = -1
	_lay_trail()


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


## Like `close_up_cells`, but spread out so nobody is boxed in. Each follower takes the reachable cell, within
## `max_steps` of the hero, that leaves it the most open neighbours, then the widest gap (up to `spacing`)
## from everyone already placed, then the fewest steps. Every candidate comes from the same flood over
## walkable cells as `close_up_cells`, so nobody lands behind a wall. Falls back to the close-up rule
## when nothing is in range. With `threats` (the enemies' cells), a cell ahead of the hero (see `_is_ahead`)
## sorts after every cell that isn't, so followers open the fight beside or behind the hero rather than
## whoever is placed last being pushed out in front.
static func spread_cells(
	hero_cell: Vector2i,
	follower_cells: Array[Vector2i],
	paths: PathGrid,
	blocked: Dictionary[Vector2i, bool],
	spacing: int = 2,
	max_steps: int = 4,
	threats: Array[Vector2i] = [],
) -> Array[Vector2i]:
	var result: Array[Vector2i] = [hero_cell]
	if paths == null:
		result.append_array(follower_cells)
		return result
	var steps := paths.steps_from([hero_cell], blocked)
	steps.erase(hero_cell)
	var placed: Array[Vector2i] = [hero_cell]
	for current_cell in follower_cells:
		var chosen := _pick_spread_cell(
			current_cell, steps, placed, paths, blocked, spacing, max_steps, hero_cell, threats
		)
		placed.append(chosen)
		steps.erase(chosen)
		result.append(chosen)
	return result


static func _pick_spread_cell(
	current_cell: Vector2i,
	steps: Dictionary[Vector2i, int],
	placed: Array[Vector2i],
	paths: PathGrid,
	blocked: Dictionary[Vector2i, bool],
	spacing: int,
	max_steps: int,
	hero_cell: Vector2i = Vector2i.ZERO,
	threats: Array[Vector2i] = [],
) -> Vector2i:
	var best := current_cell
	var best_key: Array = []
	for cell: Vector2i in steps:
		if steps[cell] > max_steps or placed.has(cell):
			continue
		var key := _spread_key(cell, current_cell, steps[cell], placed, paths, blocked, spacing)
		# Second, after boxed-in: a cell ahead of the hero only when nothing beside or behind fits
		key.insert(1, 1 if _is_ahead(cell, hero_cell, threats) else 0)
		if best_key.is_empty() or _key_less(key, best_key):
			best = cell
			best_key = key
	if best_key.is_empty():
		var taken: Dictionary[Vector2i, bool] = {}
		for cell in placed:
			taken[cell] = true
		return _pick_close_up_cell(current_cell, steps, taken)
	return best


## Lower sorts first: boxed-in cells last, then the widest gap, then fewest steps, then the follower's
## own cell, then reading order so the same room always gives the same layout.
static func _spread_key(
	cell: Vector2i,
	current_cell: Vector2i,
	step_count: int,
	placed: Array[Vector2i],
	paths: PathGrid,
	blocked: Dictionary[Vector2i, bool],
	spacing: int,
) -> Array:
	var open := 0
	for direction in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var next: Vector2i = cell + direction
		if paths.is_walkable(next) and not blocked.has(next) and not placed.has(next):
			open += 1
	var gap := spacing
	for other in placed:
		gap = mini(gap, PathGrid.distance(cell, other))
	return [1 if open < 2 else 0, -gap, step_count, PathGrid.distance(cell, current_cell), cell.y, cell.x]


## Whether `cell` stands between `hero_cell` and the enemies: nearer the nearest threat than the hero is,
## or forward of the hero toward it. Never true without threats.
static func _is_ahead(cell: Vector2i, hero_cell: Vector2i, threats: Array[Vector2i]) -> bool:
	var nearest := hero_cell
	var hero_distance := -1
	for threat in threats:
		var d := PathGrid.distance(hero_cell, threat)
		if hero_distance < 0 or d < hero_distance:
			nearest = threat
			hero_distance = d
	if hero_distance < 0:
		return false
	for threat in threats:
		if PathGrid.distance(cell, threat) < hero_distance:
			return true
	var toward := nearest - hero_cell
	var offset := cell - hero_cell
	return offset.x * toward.x + offset.y * toward.y > 0


static func _key_less(a: Array, b: Array) -> bool:
	for i in a.size():
		if a[i] != b[i]:
			return a[i] < b[i]
	return false


## A real change of state stops any catch-up and gives input back at once, the same way UnitMover drops a walk
## PAUSE, and coming back from it to the same state, hold everything as it is
func _on_state_changed(new_state: int) -> void:
	if new_state == GameManager.State.PAUSE or new_state == _context_state:
		return
	_context_state = new_state
	_context += 1
	_abandon()
