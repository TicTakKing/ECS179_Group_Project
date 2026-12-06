## Holds the rules `Character` placement is built on (#61):
##
##  - a fighter stands on its cell, at the cell's centre, one cell to 1.0 world unit --
##    the `IsoMetrics` contract `Billboard`, `GridModel` and `CameraRig.focus_on_cell`
##    already share;
##  - every write to `cell` places it, so `setup()` has placed the fighter before the
##    visual is mounted and two fighters on two cells are never in the same place;
##  - a stepped move animates: the cell leads and the transform catches up, so the grid's
##    occupancy registry is right at every step rather than only at the end;
##  - facing follows the step direction, and a character with no visual attached faces
##    nowhere rather than failing;
##  - `Character.tscn` itself draws nothing, so the child scene mounted at runtime is the
##    one path a fighter's artwork reaches the screen by (#75).
##
##     godot --headless --path . common/tests/character_placement_contract.tscn
##
## Exits non-zero on failure. Runs headless on a `GridModel` built here: none of the above
## needs a camera, and the camera is what needs a window.
extends Node

const CharacterScript := preload("res://entities/character.gd")
const CHARACTER_SCENE := preload("res://entities/Character.tscn")

var _failures: PackedStringArray = []
var _grid: GridModel = null


func _ready() -> void:
	_check_setup_places()
	_check_two_fighters_do_not_stack()
	_check_a_direct_write_places()
	_check_cell_still_leads_the_grid()
	await _check_a_step_animates()
	await _check_a_walk_takes_every_cell()
	_check_facing_without_a_visual()
	await _check_facing_follows_the_step()
	_check_the_step_speed_is_shared()
	await _check_a_write_mid_step_wins()
	_check_the_scene_draws_nothing()
	if _failures.is_empty():
		print("character placement contract: OK")
		get_tree().quit(0)
		return
	for failure in _failures:
		printerr("character placement contract: %s" % failure)
	get_tree().quit(1)


func _fail(message: String) -> void:
	_failures.append(message)


## A fighter with the stats `CombatManager` gives one, on `cell`, in the tree.
func _spawn(display_name: String, cell: Vector2i) -> Character:
	var unit: Character = CharacterScript.new()
	unit.seconds_per_step = 0.01
	add_child(unit)
	unit.setup(PartyMemberData.new(StringName(display_name), display_name, CharacterStats.new()), cell)
	return unit


func _placed_at(unit: Character, cell: Vector2i) -> bool:
	return unit.position.distance_to(IsoMetrics.cell_to_world(cell)) <= 0.001


## Waits for a move left running to put `unit` on `cell`, answering false if it never
## does. Polled with a frame budget rather than awaited: a coroutine cannot be held in a
## variable, and a test that waits forever reads as a crash rather than as the failure it
## is. `per_frame` is called once a frame while waiting, for anything sampling the move.
func _arrived(unit: Character, cell: Vector2i, per_frame: Callable = Callable()) -> bool:
	for _frame in 600:
		if not is_instance_valid(unit):
			return false
		if _placed_at(unit, cell) and unit.cell == cell:
			return true
		await get_tree().process_frame
		if not per_frame.is_null():
			per_frame.call()
	return false


## The headline bug: every fighter `CombatManager._spawn_party()` added sat at the Combat
## node's origin whatever cell it was given.
func _check_setup_places() -> void:
	var unit := _spawn("Placed", Vector2i(3, 0))
	if unit.cell != Vector2i(3, 0):
		_fail("setup() did not take the start cell")
	if not _placed_at(unit, Vector2i(3, 0)):
		_fail("setup() on cell (3, 0) left the fighter at %s, not (3.5, 0, 0.5)" % unit.position)
	unit.queue_free()


func _check_two_fighters_do_not_stack() -> void:
	var one := _spawn("One", Vector2i(1, 1))
	var two := _spawn("Two", Vector2i(6, 4))
	if one.position.is_equal_approx(two.position):
		_fail("two fighters on different cells are both at %s" % one.position)
	if not _placed_at(two, Vector2i(6, 4)):
		_fail("the second fighter is at %s, not on cell (6, 4)" % two.position)
	one.queue_free()
	two.queue_free()


## The placement is the `cell` setter's, not `setup()`'s. That is what makes `setup()`
## place the fighter before `_mount_visual()` runs -- it writes `cell` first -- and it is
## what catches a `MoveCommand` writing `cell` straight through.
func _check_a_direct_write_places() -> void:
	var unit: Character = CharacterScript.new()
	add_child(unit)
	unit.cell = Vector2i(7, 2)
	if not _placed_at(unit, Vector2i(7, 2)):
		_fail("a fighter that was never set up is at %s after cell = (7, 2)" % unit.position)
	unit.cell = Vector2i.ZERO
	if not _placed_at(unit, Vector2i.ZERO):
		_fail("cell = (0, 0) did not place at the first cell's centre: %s" % unit.position)
	unit.queue_free()


## Placing must not have cost the occupancy registry, which is what the setter was for.
func _check_cell_still_leads_the_grid() -> void:
	_grid = GridModel.new(Rect2i(0, 0, 10, 10), TileType.Id.FLOOR)
	var unit := _spawn("Registered", Vector2i(2, 2))
	unit.grid = _grid
	unit.cell = Vector2i(5, 5)
	if _grid.occupant_at(Vector2i(5, 5)) != unit:
		_fail("the grid does not know the unit is on (5, 5)")
	if _grid.is_occupied(Vector2i(2, 2)):
		_fail("the grid still has the unit on the cell it left")
	if not _placed_at(unit, Vector2i(5, 5)):
		_fail("a registered unit is at %s, not on cell (5, 5)" % unit.position)
	_grid.remove_occupant(unit)
	unit.queue_free()


## A step moves the cell at once and the artwork afterwards. A `step_to` that teleported
## would pass "it arrived" and fail the mid-step check; one that moved the artwork without
## the cell would fail the first.
func _check_a_step_animates() -> void:
	var unit := _spawn("Stepper", Vector2i(1, 1))
	unit.seconds_per_step = 0.4
	var start := unit.position
	# Left running on purpose: the step is only interesting while it is in flight, and a
	# coroutine cannot be held in a variable to await later.
	unit.step_to(Vector2i(2, 1))
	await get_tree().process_frame
	await get_tree().process_frame
	if unit.cell != Vector2i(2, 1):
		_fail("the cell had not moved during the step: %s" % unit.cell)
	if _placed_at(unit, Vector2i(2, 1)):
		_fail("the step put the artwork on the new cell immediately -- a teleport, not a walk")
	if unit.position.is_equal_approx(start):
		_fail("the artwork never left %s during the step" % start)
	if not await _arrived(unit, Vector2i(2, 1)):
		_fail("the step ended at %s, which is not cell (2, 1)" % unit.position)
	unit.queue_free()


## Every cell of the route, in order, and placed on the last one when it is over.
func _check_a_walk_takes_every_cell() -> void:
	var unit := _spawn("Walker", Vector2i(1, 1))
	# A few frames a step, so a step cannot start and finish between two samples.
	unit.seconds_per_step = 0.05
	var route: Array[Vector2i] = [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(3, 2)]
	var seen: Array[Vector2i] = []
	var sample := func() -> void:
		if seen.is_empty() or seen[-1] != unit.cell:
			seen.append(unit.cell)
	sample.call()
	unit.walk_path(route)
	# Sampled per frame rather than off a signal, because the cell is the only record a
	# step leaves: a `walk_path` that jumped to the end would show two cells here.
	var arrived: bool = await _arrived(unit, route[-1], sample)
	if not arrived:
		_fail("the walk did not reach %s: stopped on %s at %s" % [route[-1], unit.cell, unit.position])
	if seen != route:
		_fail("the walk went %s, not the route %s" % [seen, route])
	unit.queue_free()


## `step_to()` and `UnitMover` walk the same units at the same pace, off the one constant
## they both default to (`CellStep.SECONDS_PER_STEP`, #68). Two defaults are what this is
## here to stop drifting apart again.
func _check_the_step_speed_is_shared() -> void:
	var unit: Character = CharacterScript.new()
	if not is_equal_approx(unit.seconds_per_step, CellStep.SECONDS_PER_STEP):
		_fail("a new character steps at %.3fs, not CellStep's %.3fs"
				% [unit.seconds_per_step, CellStep.SECONDS_PER_STEP])
	unit.free()


## A cell written from anywhere else during a step wins: `MoveCommand` writes `cell`
## straight through, and the artwork must not go on sliding towards a cell the fighter has
## already left. `_apply_cell()` kills the step's tween, which is why `step_to()` can only
## take the tween back from `CellStep` after the cell has been written and not before.
func _check_a_write_mid_step_wins() -> void:
	var unit := _spawn("Interrupted", Vector2i(1, 1))
	unit.seconds_per_step = 0.4
	# Left running: the write has to land while the step is still in flight.
	unit.step_to(Vector2i(2, 1))
	await get_tree().process_frame
	await get_tree().process_frame
	unit.cell = Vector2i(5, 5)
	if not _placed_at(unit, Vector2i(5, 5)):
		_fail("a write mid-step left the fighter at %s, not on cell (5, 5)" % unit.position)
	await get_tree().process_frame
	await get_tree().process_frame
	if not _placed_at(unit, Vector2i(5, 5)):
		_fail("the killed step kept sliding: %s" % unit.position)
	unit.queue_free()


## `CharacterVisuals` is the artist's and is not on every branch. A character with nothing
## attached must still take a facing call.
func _check_facing_without_a_visual() -> void:
	var unit := _spawn("Bare", Vector2i(0, 0))
	unit.face(Vector2i(1, 0))
	unit.face(Vector2i.ZERO)
	if not _placed_at(unit, Vector2i.ZERO):
		_fail("facing moved a fighter with no visual")
	unit.queue_free()


## And when one is attached, the step direction reaches it -- `CharacterVisuals.FACING` is
## what turns that direction into a sprite row.
func _check_facing_follows_the_step() -> void:
	var unit := _spawn("Facer", Vector2i(4, 4))
	var visual := FakeVisual.new()
	unit.add_child(visual)
	await unit.step_to(Vector2i(4, 5))
	await unit.step_to(Vector2i(3, 5))
	if visual.directions != [Vector2i(0, 1), Vector2i(-1, 0)]:
		_fail("the visual was faced %s, not down then left" % [visual.directions])
	unit.queue_free()


## A sprite saved into `Character.tscn` is a second way of drawing the same 32x32 sheets,
## and the `Sprite` node in there draws nothing only because nothing ever assigns it frames
## (#75). So rather than name that node, this holds the line at inert: whatever
## `Character.tscn` carries, none of it may arrive with artwork of its own.
func _check_the_scene_draws_nothing() -> void:
	var unit: Node = CHARACTER_SCENE.instantiate()
	for node: Node in _descendants(unit):
		var carries := ""
		if node is AnimatedSprite3D and (node as AnimatedSprite3D).sprite_frames != null:
			carries = "sprite_frames"
		elif node is Sprite3D and (node as Sprite3D).texture != null:
			carries = "a texture"
		elif node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			carries = "a mesh"
		if carries != "":
			_fail("Character.tscn's %s arrives with %s; drawing the fighter is the mounted visual's job"
					% [node.name, carries])
	unit.free()


func _descendants(root: Node) -> Array[Node]:
	var found: Array[Node] = []
	for child: Node in root.get_children():
		found.append(child)
		found.append_array(_descendants(child))
	return found


## Stands in for `CharacterVisuals`, which has the same one-argument `face()` and is on the
## artist's branch only. Nothing here depends on its class existing.
class FakeVisual extends Node3D:
	var directions: Array[Vector2i] = []

	func face(direction: Vector2i) -> void:
		directions.append(direction)
