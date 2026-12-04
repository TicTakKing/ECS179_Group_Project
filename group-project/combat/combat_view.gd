## Points the fight's view at the fight (board item #49).
##
## Nothing here draws anything. The camera, the floor and the cursor are the same nodes the
## world uses -- `CameraRig`, `GridRenderer` + `Battlefield`, `CellCursor` -- and this is the
## node that knows *when* to aim them: a fight's roster only exists once `CombatManager` has
## spawned it, which happens inside `start_battle()`, after the state change into combat. So
## the board is sized and the camera pointed on the first turn, not on the way in.
##
## It reads no rules and holds no state of the fight. The next piece -- walking fighters as
## they move and playing their attacks -- is the view *driver* and is #62, not this: it hangs
## off `EventBus.fighter_moved` / `ability_used`, which arrive with #48. When they land it
## attaches here, to `fighters` and `frame_cells`, without the camera or the floor changing.
class_name CombatView
extends Node

@export var rig: CameraRig
@export var battlefield: Battlefield
@export var cursor: CellCursor
## Parent of the spawned fighters. `CombatManager` parents each one to itself, so this is
## normally the combat root.
@export var fighters: Node
## `Main` binds the world's `CellCursor` to the input controller because it owns both. It
## knows nothing about this one, so this one is bound from here rather than by reaching into
## `Main` for a second special case.
@export var input_path: NodePath = ^"../../InputController"

## Whether this fight has been framed yet. One framing per fight: the fighters' spawn rows
## are fixed, and a view that re-centred itself every time somebody stepped would swim.
var _framed: bool = false

## The camera the fight took the view away from, put back when the fight ends. `Main` hides
## the world while a fight is on, but a hidden `Camera3D` goes on being the viewport's
## camera: without this handover the board renders through the world's camera, pointed at the
## hub, and every cursor ray is traced from there as well.
var _displaced_camera: Camera3D = null


func _ready() -> void:
	if cursor != null:
		var input := get_node_or_null(input_path) as InputController
		if input != null:
			cursor.bind_input(input)
		else:
			push_warning("CombatView: no InputController at '%s', so no cells can be picked"
					% input_path)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.turn_started.connect(_on_turn_started)
	# A fight can reach its first turn before any turn is announced -- an actor knocked out
	# on arrival is skipped silently -- and `combat_state_changed` fires either way.
	EventBus.combat_state_changed.connect(_frame_fight)
	if GameManager.is_state(GameManager.State.COMBAT):
		_take_the_view()
		_frame_fight()


## Cells the fight currently occupies, knocked-out fighters included: they are still bodies
## on the board and the view has to cover them.
func fighter_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if fighters == null:
		return cells
	for child: Node in fighters.get_children():
		# `_clear_fighters()` frees the last fight's actors with `queue_free`, so they are
		# still children for the rest of the frame.
		if child is Character and not child.is_queued_for_deletion():
			cells.append((child as Character).cell)
	return cells


## Fits `cells` on screen: the floor is grown around them and the camera centred on it.
func frame_cells(cells: Array[Vector2i]) -> void:
	if battlefield == null or rig == null:
		push_warning("CombatView: no battlefield or camera rig to frame the fight with")
		return
	battlefield.take_board(cells)
	rig.focus = battlefield.center()
	var span := Battlefield.span_of(cells)
	if span.size.x > IsoMetrics.VIEW_TILES.x or span.size.y > IsoMetrics.VIEW_TILES.y:
		# The rig is width-locked to `IsoMetrics.ORTHO_WIDTH` and has no zoom yet (SPEC.md,
		# "Camera setup"), so a fight wider than a screenful is centred, not fitted.
		push_warning("CombatView: %s is wider than the %s the camera frames"
				% [span.size, IsoMetrics.VIEW_TILES])
	print("[Combat] view | board %s | focus %v | fighters %d"
			% [battlefield.model.rect, rig.focus, cells.size()])


func _on_state_changed(new_state: int) -> void:
	# PAUSE leaves the fight, and the view of it, exactly as they were.
	if new_state == GameManager.State.PAUSE:
		return
	# The next fight is a different fight, wherever this one left the camera.
	_framed = false
	if new_state == GameManager.State.COMBAT:
		_take_the_view()
	else:
		_hand_the_view_back()


## The rig's camera. Found by name rather than asked for: `CameraRig` keeps its own reference
## private, and a public accessor on it would be a change to a file this issue does not own.
func camera() -> Camera3D:
	return rig.get_node_or_null(^"Camera3D") as Camera3D if rig != null else null


func _take_the_view() -> void:
	var mine := camera()
	if mine == null:
		push_warning("CombatView: the rig has no Camera3D, so the fight cannot be seen")
		return
	var current := get_viewport().get_camera_3d()
	if current != mine:
		_displaced_camera = current
	mine.make_current()


func _hand_the_view_back() -> void:
	if _displaced_camera != null and is_instance_valid(_displaced_camera):
		_displaced_camera.make_current()
	_displaced_camera = null


func _on_turn_started(_actor: Node) -> void:
	_frame_fight()


func _frame_fight() -> void:
	if _framed or not GameManager.is_state(GameManager.State.COMBAT):
		return
	var cells := fighter_cells()
	if cells.is_empty():
		return  # Spawning has not happened yet; the next turn or state change will do it.
	_framed = true
	frame_cells(cells)
