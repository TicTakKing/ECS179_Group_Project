## One cell of a stepped move, shared by everything that walks a unit a cell at a time:
## `UnitMover` in exploration and `Character.step_to` in combat (#68).
##
## The cell leads and the transform follows. The cell is written first -- that is the move,
## and the grid's occupancy registry knows about it immediately -- and the artwork is then
## put back where it was and tweened across to catch up. Writing `cell` snaps a unit onto
## it, which is what every other caller of `cell` wants, so the rewind here is the only
## thing that makes a step read as a step. An interrupted walk leaves the grid correct
## rather than mid-step, which is the ordering `PathGrid` and `MoveCommand` already assume.
##
## Static and stateless on purpose: the tween belongs to the unit and the walk belongs to
## whoever started it. A helper that held either would be a second owner of a move.
class_name CellStep
extends RefCounted

## Seconds a unit takes to cross one cell. Four cells a second reads as walking at this
## zoom; much faster and a route stops being legible as a route. Both movers default their
## `seconds_per_step` to this, so the hub and a fight walk at the same speed.
const SECONDS_PER_STEP: float = 0.25


## Moves `unit` onto cell `to` and hands back the tween that catches its artwork up, or
## null when there is nothing to catch up -- a unit outside the tree has no tween to wait
## on, and a step that does not move is a facing change. `unit.cell` is written either
## way, so a null answer still means the move happened.
##
## `unit` is typed as the `Node3D` it has to be rather than by what it carries: `Character`
## and `Billboard` share no base class that has a `cell`, and naming either here would
## point this file at the two that use it.
static func start(unit: Node3D, to: Vector2i, seconds: float = SECONDS_PER_STEP) -> Tween:
	if unit == null or not is_instance_valid(unit):
		return null
	var from_position: Vector3 = unit.position
	unit.cell = to
	var to_position: Vector3 = unit.position
	if not unit.is_inside_tree() or from_position.is_equal_approx(to_position):
		return null
	unit.position = from_position
	# Bound to the unit, so it dies with the thing it is moving instead of sliding a freed
	# node's replacement around.
	var tween := unit.create_tween()
	tween.tween_property(unit, ^"position", to_position, seconds)
	return tween
