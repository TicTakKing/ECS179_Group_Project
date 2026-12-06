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
## One step of a walk has landed, with the cell just arrived on. Animation and VFX hang
## off this rather than off the walk as a whole.
signal step_taken(unit: Node, cell: Vector2i)
## A walk ran out of path, either by arriving or by being cut short.
signal move_finished(unit: Node, cell: Vector2i)

const MARKER_SHADER := preload("res://common/shaders/selection_marker.gdshader")
const LOCK_REASON := InputController.WALK_LOCK

## Seconds a unit takes to cross one cell, defaulted to the figure `Character` steps a
## combat move with, so one speed is agreed in one place (`CellStep.SECONDS_PER_STEP`).
@export var seconds_per_step: float = CellStep.SECONDS_PER_STEP

## Hovering the marker a hair off the floor. The grid's top face is at y=0 and so is the
## marker, so without this the two z-fight.
@export var marker_lift: float = 0.01

@export var tile_controller: TileController

## Facing by step direction, in cell space: +y is away from the camera at yaw 0.
##
## Row order in the CraftPix sheets is taken to be down / left / right / up. Rows 1 and 2
## are an exact mirror pair so they are certainly the two sides, but which is which is a
## guess that nobody has confirmed in the editor yet (SPEC, art integration notes). If the
## archers walk the wrong way sideways, swap these two names and nothing else.
const FACING := {
	Vector2i(0, 1): &"down",
	Vector2i(-1, 0): &"left",
	Vector2i(1, 0): &"right",
	Vector2i(0, -1): &"up",
}

var _selected: Node = null
var _marker: MeshInstance3D = null
var _input: InputController = null
## The last non-PAUSE state seen, so a pause round trip can be told from a real move to
## somewhere else. `PAUSE -> MAIN_MENU` is a real move and still clears.
var _context_state: int = -1
var _walking: bool = false
## Bumped per walk so a walk abandoned by a context change cannot keep stepping a unit
## that a later walk is already moving.
var _walk_id: int = 0


func _ready() -> void:
	_context_state = GameManager.current_state
	_marker = _build_marker()
	add_child(_marker)
	EventBus.cell_clicked.connect(_on_cell_clicked)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.grid_ready.connect(_on_grid_ready)


## Called by whoever owns both this world and the `InputController`, the same way
## `CellCursor` is bound. Only used to hold input still during a walk; the cells
## themselves arrive already resolved against the grid, on `EventBus.cell_clicked`.
func bind_input(input: InputController) -> void:
	_input = input


# -- Selection -----------------------------------------------------------------

func selected() -> Node:
	return _selected


## Selects `unit`, or clears the selection when given null. A unit that has left the tree
## clears instead, so a freed character cannot stay selected.
func select(unit: Node) -> void:
	if unit != null and not is_instance_valid(unit):
		unit = null
	if unit == _selected:
		return
	_selected = unit
	_update_marker()
	selection_changed.emit(_selected)


func _update_marker() -> void:
	var show := _selected != null and is_instance_valid(_selected)
	_marker.visible = show
	if show:
		_marker.position = _marker_position(_selected.cell)


func _marker_position(cell: Vector2i) -> Vector3:
	return IsoMetrics.cell_to_world(cell) + Vector3(0.0, marker_lift, 0.0)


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
	if _walking:
		return
	var occupants: Array = info.get("occupants", [])
	var unit: Node = occupants[0] if not occupants.is_empty() else null
	if unit != null:
		# Clicking the selected unit again puts it down, which is the only way to clear a
		# selection with a mouse -- cancel is the keyboard's way and is bound below.
		select(null if unit == _selected else unit)
		return
	if _selected == null or not info.get("walkable", false):
		return
	walk(_selected, cell)


## Walks `unit` to `to` along the `Pathfinder` route, one cell at a time. Returns false if
## there is no route, if the unit is already there, or if a walk is already running.
##
## The path is taken once, at the start. A unit that steps into a route being blocked
## behind it is a problem for the day something else moves during exploration; until then
## re-pathing every step would be cost for nothing.
func walk(unit: Node, to: Vector2i) -> bool:
	if _walking or unit == null or not is_instance_valid(unit):
		return false
	var path := Pathfinder.find_path(unit.cell, to)
	if path.size() < 2:
		return false
	_walk(unit, path)
	return true


func _walk(unit: Node, path: Array[Vector2i]) -> void:
	_walking = true
	_walk_id += 1
	var walk := _walk_id
	# Everything that tweens holds input still while it owns the screen
	# (SHARED_INTERFACES). Without this a second click lands mid-walk and the unit is
	# being moved by two routes at once.
	if _input != null:
		_input.lock(LOCK_REASON)
	for i in range(1, path.size()):
		if walk != _walk_id or not is_instance_valid(unit):
			break
		await _step(unit, path[i])
		if walk != _walk_id or not is_instance_valid(unit):
			break
		step_taken.emit(unit, path[i])
	if is_instance_valid(unit):
		_face(unit, &"idle", _last_direction(unit, path))
	# The walk is put away before anyone is told it finished. Emitting first resumes every
	# listener while this node still reads as busy, so a listener that answers
	# `move_finished` by starting the next walk -- a patrol, a queued order, a test -- is
	# refused by a walk that is already over.
	if walk == _walk_id:
		_walking = false
		if _input != null:
			_input.release(LOCK_REASON)
	if is_instance_valid(unit):
		move_finished.emit(unit, unit.cell)


## One cell, taken through `CellStep`: the cell is set first -- that is the move, and the
## grid knows about it immediately -- and the artwork is then rewound and tweened across to
## catch up. `Character.step_to` walks a combat move through the same helper, so the
## ordering is written down once.
func _step(unit: Node, to: Vector2i) -> void:
	_face(unit, &"walk", to - unit.cell)
	var tween := CellStep.start(unit as Node3D, to, seconds_per_step)
	if tween == null:
		# Nothing to catch up, so the step is already finished. A `Pathfinder` route never
		# repeats a cell, so this is a unit that has left the tree mid-walk.
		_update_marker()
		return
	# The marker rides along rather than snapping a cell at a time, so the mark and the
	# unit it marks are never a cell apart mid-stride.
	if unit == _selected:
		tween.parallel().tween_property(
			_marker, ^"position", _marker_position(to), seconds_per_step
		)
	await tween.finished
	if is_instance_valid(unit):
		_update_marker()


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
	# Only on a real change. `Billboard.animation`'s setter restarts the animation, and for
	# a loop that means re-dealing `phase_from_cell` from whatever cell the unit now stands
	# on. `_step()` faces the unit every cell, so assigning unconditionally re-cut the walk
	# cycle once per step: walking six cells played frames 5 0 1 | 2 3 4 | 4 5 0 1 instead of
	# running the cycle through, and the back half of a short walk never showed at all.
	#
	# Setting the same name again to replay something is still available to one-shots, which
	# are assigned directly rather than through here.
	if unit.animation != wanted:
		unit.animation = wanted


## Which way the unit finished facing, so it idles looking where it walked rather than
## snapping back to `idle_down`.
static func _last_direction(unit: Node, path: Array[Vector2i]) -> Vector2i:
	for i in range(path.size() - 1, 0, -1):
		if path[i] == unit.cell:
			return path[i] - path[i - 1]
	return Vector2i(0, 1)


# -- Context -------------------------------------------------------------------

## The selection is per-context and does not survive leaving it: a unit still marked on
## return from a menu would be one the player did not choose.
func _on_state_changed(new_state: int) -> void:
	# PAUSE leaves the world as it was underneath, so the selection outlives it -- and a
	# pause is two state changes, not one. Guarding only the way in cleared the selection
	# on the way back out, which is the opposite of what the guard was for. Coming back to
	# the state we were already in is a round trip and nothing has moved; the walk is still
	# in flight, having been held with the tree, and it goes on from where it stopped.
	if new_state == GameManager.State.PAUSE or new_state == _context_state:
		return
	_context_state = new_state
	_abandon_walk()
	# Cleared on every change, not only on leaving exploration: a unit still marked on
	# return from a fight or a menu is one the player did not choose.
	select(null)


## A new grid is a new map: nothing on the old one is still standing where it was.
func _on_grid_ready(_grid: GridModel) -> void:
	_abandon_walk()
	select(null)


func _abandon_walk() -> void:
	if not _walking:
		return
	_walk_id += 1
	_walking = false
	if _input != null:
		_input.release(LOCK_REASON)
