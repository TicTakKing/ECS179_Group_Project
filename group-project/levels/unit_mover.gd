## Click a unit to select it, click a cell to walk it there (#36).
##
## Only in the contexts where that gesture means something. Exploration is this node's:
## it owns the selection and issues the walk itself, with no turn economy. In combat the
## same two clicks belong to `CombatHud`, which spends them through `CombatManager`, so
## this stands down entirely -- two owners of one gesture is how a unit gets moved twice.
## The mark on whoever is acting in a fight is `CombatView`'s, drawn on the battlefield
## overlay: this node and its marker live under `World`, which `Main` hides for the length
## of a fight, so a mark put here was a mark nobody saw (#68).
##
## Cells are authoritative and transforms are presentation. A unit's `cell` is set for
## every step as it is taken, which keeps `GridModel`'s occupancy registry honest at all
## times; the tween is what catches the artwork up to a move that has already happened.
## That ordering is not an accident -- it is the contract `PathGrid` and `MoveCommand`
## already assume, and the one that makes an interrupted walk leave the grid correct
## rather than mid-step.
class_name UnitMover
extends Node3D

## Emitted when the selection changes, `unit` null when it is cleared.
signal selection_changed(unit: Node)
signal move_started(unit: Node)
## One step of a walk has landed, with the cell just arrived on. Animation and VFX hang
## off this rather than off the walk as a whole.
signal step_taken(unit: Node, cell: Vector2i)
## A walk ran out of path, either by arriving or by being cut short.
signal move_finished(unit: Node, cell: Vector2i)
## A walk was refused, such as "No clear route", with the message shown over the cell
signal notice_shown(cell: Vector2i, message: String)
## An idle ally made room by stepping into the mover's previous cell.
signal ally_yielded(unit: Node)

const MARKER_SHADER := preload("res://common/shaders/selection_marker.gdshader")
const LOCK_REASON := InputController.WALK_LOCK

## Seconds a unit takes to cross one cell, defaulted to the figure `Character` steps a
## combat move with, so one speed is agreed in one place (`CellStep.SECONDS_PER_STEP`).
@export var seconds_per_step: float = CellStep.SECONDS_PER_STEP

## Maximum number of cells a single exploration walk can take.
@export_range(1, 64) var max_walk_steps: int = 20

## Hovering the marker a hair off the floor. The grid's top face is at y=0 and so is the
## marker, so without this the two z-fight.
@export var marker_lift: float = 0.01

@export var tile_controller: TileController

## Facing by step direction, in grid space, named as the step reads with the camera
## unturned (+y is toward the viewer at yaw 0). These are grid facings, not sheet rows:
## `ExplorationCharacter` turns the name through the camera to pick the row it plays, so a
## walk keeps reading the right way after Q/E (#203). Mirrors `IsoMetrics.FACING_BY_DIRECTION`.
const FACING := {
	Vector2i(0, 1): &"down",
	Vector2i(-1, 0): &"left",
	Vector2i(1, 0): &"right",
	Vector2i(0, -1): &"up",
}

var _selected: Node = null
var _marker: MeshInstance3D = null
var _route_notice: Label
var _notice_timer: Tween
var _notice_cell: Vector2i
var _input: InputController = null
## The last non-PAUSE state seen, so a pause round trip can be told from a real move to
## somewhere else. `PAUSE -> MAIN_MENU` is a real move and still clears.
var _context_state: int = -1
var _is_party_member: Callable
var _party_leader: Node
var _walks: Dictionary[int, int] = {}
var _steps: Dictionary[int, Tween] = {}
var _walk_id: int = 0
## Where a click made mid-walk wants the walk to go instead, null for nowhere new
var _redirect: Variant = null

## Set by whoever owns the party line, so a click on an ally can hand it the lead
var request_lead: Callable


func _ready() -> void:
	_context_state = GameManager.current_state
	_marker = _build_marker()
	add_child(_marker)
	_route_notice = Label.new()
	_route_notice.name = &"RouteNotice"
	_route_notice.theme_type_variation = &"WorldLabel"
	_route_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_route_notice.hide()
	add_child(_route_notice)
	EventBus.cell_clicked.connect(_on_cell_clicked)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.grid_ready.connect(_on_grid_ready)


## Called by whoever owns both this world and the `InputController`, the same way
## `CellCursor` is bound. Movement locks keep other inputs gated while clicks can
## still select or clear the explorer.
func bind_input(input: InputController) -> void:
	_input = input


func bind_exploration_party(check: Callable, leader: Node) -> void:
	_is_party_member = check
	_party_leader = leader
	_select_default()


func is_controllable(unit: Node) -> bool:
	return is_instance_valid(unit) and unit == _party_leader


func is_walking(unit: Node) -> bool:
	return is_instance_valid(unit) and _walks.has(unit.get_instance_id())


func is_stepping(unit: Node) -> bool:
	return is_instance_valid(unit) and _steps.has(unit.get_instance_id())


func _process(_delta: float) -> void:
	if _marker.visible:
		_update_marker()
	if _route_notice.visible:
		_position_notice()


# -- Selection -----------------------------------------------------------------

func selected() -> Node:
	return _selected


## Selects `unit`, or clears the selection when given null. A unit that has left the tree
## clears instead, so a freed character cannot stay selected.
func select(unit: Node) -> void:
	if unit != null and not is_controllable(unit):
		unit = null
	if unit == _selected:
		return
	_selected = unit
	_update_marker()
	selection_changed.emit(_selected)


## The leader while exploring, nobody anywhere else
func _select_default() -> void:
	select(_party_leader if GameManager.is_state(GameManager.State.EXPLORATION) else null)


func _take_lead(unit: Node) -> void:
	if is_walking(_party_leader) or is_stepping(_party_leader):
		return
	if request_lead.is_valid():
		request_lead.call(unit)  # Ends in bind_exploration_party, which selects the new leader


func _update_marker() -> void:
	var show := _selected != null and is_instance_valid(_selected)
	_marker.visible = show
	if show:
		_marker.global_position = (_selected as Node3D).global_position + Vector3.UP * marker_lift


func _build_marker() -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(IsoMetrics.CELL, IsoMetrics.CELL)
	# A QuadMesh faces +Z; lie it down on the floor.
	mesh.orientation = PlaneMesh.FACE_Y
	var material := ShaderMaterial.new()
	material.shader = MARKER_SHADER
	material.set_shader_parameter(&"color", UiDesign.ACCENT)
	var node := MeshInstance3D.new()
	node.name = "SelectionMarker"
	node.mesh = mesh
	node.material_override = material
	node.visible = false
	# Nothing casts or receives from a selection mark.
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


# -- The gesture ---------------------------------------------------------------

## Exploration only. `info` is `GridModel.describe(cell)`, so the terrain and the occupants
## are already resolved and this does not query the grid a second time.
func _on_cell_clicked(cell: Vector2i, info: Dictionary) -> void:
	if not GameManager.is_state(GameManager.State.EXPLORATION):
		return
	var occupants: Array = info.get("occupants", [])
	for unit in occupants:
		if _is_party_member.is_valid() and _is_party_member.call(unit):
			if unit != _selected:
				_take_lead(unit)
			return
	# A step with no walk behind it belongs to whoever else is moving the unit, so leave it be
	if not occupants.is_empty() or _selected == null \
			or (is_stepping(_selected) and not is_walking(_selected)):
		return
	if not info.get("walkable", false):
		_show_notice(cell, "Blocked")
		return
	var grid := Pathfinder.get_grid()
	if _find_route(_selected.cell, cell, grid, max_walk_steps).size() < 2:
		# Searched again without the cap, so a route that is only too long isn't reported as missing
		var missing := _find_route(_selected.cell, cell, grid).size() < 2
		_show_notice(cell, "No clear route" if missing else "Too far")
	elif is_walking(_selected):
		_route_notice.hide()
		_redirect = cell
	elif not walk(_selected, cell):
		_show_notice(cell, "No clear route")


## Prefer an empty route. If an idle ally blocks the only route, they can make room
## for an intermediate step. An occupied destination still cannot be entered.
func walk(unit: Node, to: Vector2i) -> bool:
	if not GameManager.is_state(GameManager.State.EXPLORATION) \
			or not is_controllable(unit) \
			or is_walking(unit) or is_stepping(unit):
		return false
	var grid := Pathfinder.get_grid()
	if grid != null and grid.is_occupied(to):
		return false
	var path := _find_route(unit.cell, to, grid, max_walk_steps)
	if path.size() < 2:
		return false
	_route_notice.hide()
	_walk(unit, to, path)
	return true


func _find_route(from: Vector2i, to: Vector2i, grid: GridModel,
		max_steps: int = -1) -> Array[Vector2i]:
	var path := Pathfinder.find_path(from, to, {}, {}, max_steps)
	if not path.is_empty() or grid == null:
		return path
	var passable: Dictionary[Vector2i, bool] = {}
	for cell in grid.occupied_cells():
		if cell != to and _yielding_ally(grid, cell) != null:
			passable[cell] = true
	return path if passable.is_empty() else Pathfinder.find_path(from, to, {}, passable, max_steps)


func _yielding_ally(grid: GridModel, cell: Vector2i) -> Node:
	var occupants := grid.occupants_at(cell)
	if occupants.size() != 1:
		return null
	var ally := occupants[0]
	# The leader's steps can trigger encounters. Never move that unit as a side effect.
	if ally == _party_leader:
		return null
	return ally if _is_party_member.is_valid() and _is_party_member.call(ally) else null


func _walk(unit: Node, destination: Vector2i, path: Array[Vector2i]) -> void:
	var id := unit.get_instance_id()
	_walk_id += 1
	var walk_id := _walk_id
	_walks[id] = walk_id
	_redirect = null
	if _input != null:
		_input.lock(LOCK_REASON)
	move_started.emit(unit)
	var direction := Vector2i.DOWN
	var index := 1
	var steps_left := max_walk_steps
	while _walks.get(id) == walk_id and is_instance_valid(unit) and index < path.size():
		var grid := Pathfinder.get_grid()
		var next := path[index]
		if grid != null and grid.is_occupied(next):
			# A follower on the destination makes room like one anywhere else, so only others end the walk
			if grid.is_occupied(destination) and _yielding_ally(grid, destination) == null:
				_show_notice(destination, "Occupied")
				break
			path = _find_route(unit.cell, destination, grid, steps_left)
			if path.size() < 2:
				_show_notice(destination, "No clear route")
				break
			index = 1
			next = path[index]
		direction = next - unit.cell
		if grid != null and grid.is_occupied(next):
			var ally := _yielding_ally(grid, next)
			if ally == null:
				_show_notice(destination, "No clear route")
				break
			# A follower still arriving is waited for, then the cell is looked at again
			if is_stepping(ally):
				await get_tree().process_frame
				continue
			# Both steps register their own destinations before their tweens start.
			# Free the old cell first so the grid never reports stacked party members.
			grid.remove_occupant(unit)
			_yield_step(ally, unit.cell)
			ally_yielded.emit(ally)
		await _step(unit, next)
		if _walks.get(id) != walk_id or not is_instance_valid(unit):
			break
		steps_left -= 1
		step_taken.emit(unit, next)
		index += 1
		# Taken between steps, so the unit is always on a whole cell when it changes course.
		# The walk can have been cancelled by a step_taken listener, such as an encounter.
		if _redirect != null and _walks.get(id) == walk_id:
			destination = _redirect
			_redirect = null
			path = _find_route(unit.cell, destination, Pathfinder.get_grid(), max_walk_steps)
			if path.size() < 2:
				_show_notice(destination, "No clear route")
				break
			index = 1
			steps_left = max_walk_steps
	if _walks.get(id) == walk_id:
		_walks.erase(id)
		if _input != null:
			_input.release(LOCK_REASON)
	if is_instance_valid(unit) and not is_walking(unit):
		_face(unit, &"idle", direction)
		move_finished.emit(unit, unit.cell)


func _yield_step(ally: Node, to: Vector2i) -> void:
	var direction: Vector2i = to - ally.cell
	await _step(ally, to)
	if is_instance_valid(ally) and not is_walking(ally):
		_face(ally, &"idle", direction)


func _show_notice(cell: Vector2i, message: String) -> void:
	if _notice_timer != null:
		_notice_timer.kill()
	_notice_cell = cell
	_route_notice.text = message
	_route_notice.reset_size()
	_route_notice.show()
	_position_notice()
	_notice_timer = create_tween()
	_notice_timer.tween_interval(1.2)
	_notice_timer.tween_callback(_route_notice.hide)
	notice_shown.emit(cell, message)


func _position_notice() -> void:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d()
	if camera == null:
		return
	var size := viewport.get_visible_rect().size
	var point := camera.unproject_position(IsoMetrics.cell_to_world(_notice_cell))
	point = IsoMetrics.camera_to_screen(point, size) - Vector2(_route_notice.size.x * 0.5, 25.0)
	_route_notice.position = point.clamp(Vector2.ZERO, (size - _route_notice.size).max(Vector2.ZERO))


## One cell, taken through `CellStep`: the cell is set first -- that is the move, and the
## grid knows about it immediately -- and the artwork is then rewound and tweened across to
## catch up. `Character.step_to` walks a combat move through the same helper, so the
## ordering is written down once.
func _step(unit: Node, to: Vector2i) -> void:
	_face(unit, &"walk", to - unit.cell)
	var tween := CellStep.start(unit as Node3D, to, seconds_per_step)
	if tween == null:
		_update_marker()
		return
	var id := unit.get_instance_id()
	_steps[id] = tween
	await tween.finished
	if _steps.get(id) == tween:
		_steps.erase(id)
	_update_marker()


## A combat swap replaces the exploration sprite, so finish any visual catch-up
## at its already-registered cell before taking the body off the board.
func finish_step(unit: Node3D) -> void:
	var id := unit.get_instance_id()
	var tween: Tween = _steps.get(id)
	if tween == null:
		return
	tween.kill()
	_steps.erase(id)
	unit.position = IsoMetrics.cell_to_world(unit.cell)
	tween.finished.emit.call_deferred()


## One cell for a unit something else is moving, such as a follower, with the same facing, tween and marker as a walk
func step(unit: Node, to: Vector2i) -> void:
	await _step(unit, to)


## Shows unit in the prefix state (idle, walk) facing direction, when its sheet has that animation
func face(unit: Node, prefix: StringName, direction: Vector2i) -> void:
	_face(unit, prefix, direction)


func _face(unit: Node, prefix: StringName, direction: Vector2i) -> void:
	if not "animation" in unit or not "frames" in unit:
		return
	var facing: StringName = FACING.get(direction, &"down")
	var wanted := StringName("%s_%s" % [prefix, facing])
	# The sheet may not carry every state at every facing; keep the current animation
	# rather than clearing the sprite to nothing.
	if unit.frames == null or not unit.frames.has_animation(wanted):
		return
	# Setting the animation again would reset its phase at each cell of a walk.
	if unit.animation != wanted:
		unit.animation = wanted


# -- Context -------------------------------------------------------------------

## The leader is selected whenever exploration is on screen, so one click walks after a fight,
## a conversation or a menu. Nothing is marked anywhere else.
func _on_state_changed(new_state: int) -> void:
	# PAUSE leaves the world as it was underneath, so the selection outlives it -- and a
	# pause is two state changes, not one. Guarding only the way in would drop the walk
	# on the way back out, which is the opposite of what the guard is for. Coming back to
	# the state we were already in is a round trip and nothing has moved; the walk is still
	# in flight, having been held with the tree, and it goes on from where it stopped.
	if new_state == GameManager.State.PAUSE or new_state == _context_state:
		return
	_context_state = new_state
	_route_notice.hide()
	_abandon_walk()
	_select_default()


## A new grid is a new map: nothing on the old one is still standing where it was.
func _on_grid_ready(_grid: GridModel) -> void:
	_route_notice.hide()
	_abandon_walk()
	for id in _steps.keys():
		var tween := _steps[id]
		tween.kill()
		var unit := instance_from_id(id) as Node3D
		if unit != null:
			unit.cell = unit.cell
		# Finish the canceled walk once other grid listeners have reset their state.
		var resume_step := func() -> void: tween.finished.emit()
		resume_step.call_deferred()
	_steps.clear()
	_select_default()


func _abandon_walk() -> void:
	var count := _walks.size()
	_walks.clear()
	_redirect = null
	if _input != null:
		for _walk_index in count:
			_input.release(LOCK_REASON)
