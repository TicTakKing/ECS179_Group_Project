## Orthographic 45-degree camera rig (board item #17).
##
## The rig node owns position and yaw; the `Camera3D` child is pushed back along the
## view direction and never moves on its own, so animating the rig is the only way the
## view changes. Framing comes from `IsoMetrics`, not from editor values.
##
## Yaw turns in whole 90-degree steps and nothing in between (#77). Two reasons, both of
## them about pixels. The clip-space stretch in `common/shaders/iso_stretch.gdshaderinc` is
## only exact at 45 degrees of pitch, and the one thing that keeps a cell 32x32 artwork
## pixels at any yaw is that at a multiple of 90 both world X and world Z still land on a
## screen axis at `IsoMetrics.PX_PER_UNIT`. At any yaw in between, neither does, so
## `_apply_focus`'s snap to whole artwork pixels would be snapping to the wrong grid and tile
## edges would crawl. A turn is therefore a tween between two exact steps, and the only
## frames off the pixel grid are the ones the tween passes through -- which is also why world
## input is held off for its duration rather than for politeness.
##
## Deliberately not `@tool`: `Camera3D.projection`, `size` and the rest are stored
## properties, so configuring them in the editor would bake today's numbers into
## `world.tscn` and leave them to go stale when this contract changes.
##
## Lighting note (`world.tscn` and `combat.tscn` `SunLight`): `directional_shadow_mode = 0`
## (single orthogonal split) is intentional -- the camera frames one small, bounded
## screenful, so 4-split PSSM buys nothing and its split-boundary seams are pure
## downside here. Keep this rationale in `.gd` rather than `#` comments inside `.tscn`:
## Godot's text scene parser silently drops the property line after a `#` comment.
class_name CameraRig
extends Node3D

## How far back the camera sits. Orthographic, so this only sets clipping headroom.
const BOOM_LENGTH: float = 32.0

## Zoom is a magnification: ZOOM_MAX is the closest in, ZOOM_MIN the widest out, because
## `screen_span` divides the viewport by it. So "out" is *down*, and DEFAULT_ZOOM is where
## the player's own zoom-out stops while `InputController.zoom_out_locked` holds (#199).
const ZOOM_MIN: float = 0.25
const ZOOM_MAX: float = 2.0
const ZOOM_STEP: float = 0.25
const DEFAULT_ZOOM: float = 1.0
const DEFAULT_FOLLOW_DAMPING: float = 10.0
const DEFAULT_TELEPORT_CELLS: float = 2.5

## Distinct yaws, and the angle between two of them.
const YAW_STEPS: int = 4
const YAW_STEP_DEG: float = 90.0

## How long one step takes. Long enough that the player can keep track of which way the map
## turned, short enough that it is not a cutscene -- and it is dead time, because world input
## is locked for all of it.
const YAW_TWEEN_SEC: float = 0.22

## The `InputController` lock held for the length of a turn. Named rather than anonymous so
## `InputController.active_locks()` says which rig is holding input down when it is held down
## by mistake.
const LOCK_ROTATE := &"camera_yaw"

signal zoom_changed(new_zoom: float)
## The viewport changed shape. Combat extends its floor before the rig clamps to it.
signal viewport_framing_changed
## A turn to `to_steps` has started. Fired before the clamp re-runs, for the same reason
## `zoom_changed` is: a listener that grows the level to cover the new view has to have done
## it before the clamp decides what is in bounds.
signal yaw_turning(to_steps: int)
## A turn has landed on `new_steps`, exactly on the step.
signal yaw_landed(new_steps: int)

## Point the view is centered on, in world space. Snapped to whole artwork pixels, so
## tile edges and sprite pixels never land on a half pixel, and pulled inside `bounds`.
## Y is honoured, for looking at raised ground. Assigning directly snaps immediately and
## stops any active follow/pan.
@export var focus: Vector3 = Vector3(10.0, 0.0, 7.5):
	set(value):
		focus = _clamp_focus(value)
		if _internal_focus_write:
			focus = _keep_target_in_frame(focus)
		_apply_focus()
		if not _internal_focus_write:
			_follow_target = null
			_desired_focus = focus
			_panning = false

## Discrete camera zoom factor (1.0 = native 20x15 cells at 32px/cell). Clamped to
## [ZOOM_MIN, ZOOM_MAX] in steps of ZOOM_STEP.
@export_range(ZOOM_MIN, ZOOM_MAX, ZOOM_STEP) var zoom: float = DEFAULT_ZOOM:
	set(value):
		var next := clampf(snappedf(value, ZOOM_STEP), ZOOM_MIN, ZOOM_MAX)
		if is_equal_approx(zoom, next):
			zoom = next
			return
		zoom = next
		_apply_zoom()
		# The signal before the clamp, deliberately. A listener that grows the level to cover
		# the wider view -- `CombatView` does, through `Battlefield.ensure_covers` -- has to
		# have grown it before the clamp decides what counts as in bounds. The other order
		# shoves the camera to the middle of a board that is about to be big enough anyway.
		zoom_changed.emit(zoom)
		_reclamp()

## Which of the four 90-degree views is in force. `rotate_steps` is how the player changes it
## and tweens between steps; assigning it from outside is a snap, which ends any turn under
## way and hands back the input lock that turn was holding.
@export_range(0, YAW_STEPS - 1, 1) var yaw_steps: int = 0:
	set(value):
		var next := wrapi(value, 0, YAW_STEPS)
		if next == yaw_steps and not _rotating:
			return
		yaw_steps = next
		if not _internal_yaw_write:
			_abort_rotation()
		# Both routes announce before they clamp, so a listener that grows the level for the
		# swapped axes (`CombatView`) has grown it before the clamp reads it.
		yaw_turning.emit(yaw_steps)
		_reclamp()

## The level's extent in cells, or an empty rect for "no bounds, show whatever is there".
##
## Learned from `EventBus.grid_ready` rather than wired by anyone, because that signal
## already fires whenever `TileController` or `Battlefield` builds or swaps a grid, and
## several nodes subscribe to it directly already.
##
## Every rig in the tree hears every grid, so while a fight is on the world's rig holds the
## battlefield's extent and vice versa. Telling the two apart would mean a second rule about
## which grid belongs to which scene, so the adoption stays ungated and `_reclamp` carries
## the gate instead: a rig whose camera is not the live one records the bounds and leaves its
## focus alone. Without that the hidden world rig would be dragged onto the battlefield every
## time the board was republished and would come back from the fight pointing somewhere else
## -- invisible only while the placeholder world is exactly one screenful and re-centres.
var bounds: Rect2i = Rect2i():
	set(value):
		bounds = value
		_reclamp()

## Off, the view stays on whatever it follows, even past the level's edge
@export var clamp_to_bounds := true:
	set(value):
		clamp_to_bounds = value
		_reclamp()

## Exponential follow rate (1/s). Higher tracks tighter; <= 0 snaps immediately.
@export var follow_damping: float = DEFAULT_FOLLOW_DAMPING

## Single-frame target jump (world units) treated as a teleport rather than a walk, snapping
## the camera immediately instead of tweening across the map.
@export var teleport_distance: float = DEFAULT_TELEPORT_CELLS * IsoMetrics.CELL

@onready var _camera: Camera3D = $Camera3D

var follow_offset := Vector3.ZERO

var _follow_target: Node3D = null
var _last_target_position: Vector3 = Vector3.ZERO
var _desired_focus: Vector3 = Vector3(10.0, 0.0, 7.5)
var _panning: bool = false
var _internal_focus_write: bool = false
var _internal_yaw_write: bool = false

## The controller whose input a turn holds off, and whether this rig is currently holding it.
## The flag is what makes a double lock or a double release impossible, whichever way the
## turn ends -- landed, aborted, or the rig taken out of the tree underneath it.
var _input: InputController = null
var _holding_input: bool = false

var _yaw_tween: Tween = null
var _rotating: bool = false

## Mirrors `InputController.zoom_out_locked`, which owns the F7 toggle. Only
## `_on_zoom_requested` reads it, so the setter, `zoom_by` and `zoom_to_fit` are untouched
## and adaptive framing still goes as wide as it needs to.
var _zoom_out_locked: bool = true


func _ready() -> void:
	_configure_camera()
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	rotation.y = yaw_radians(yaw_steps)
	EventBus.grid_ready.connect(_on_grid_ready)
	_set_focus_immediate(focus)
	_desired_focus = focus


## A rig taken out of the tree or process-disabled mid-turn never reaches its tween callback,
## and the lock it is holding would outlive it: world input dead for the rest of the session,
## with `pause` the one intent that still answers.
func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PAUSED:
		_abort_rotation()


func _process(delta: float) -> void:
	_step_follow(delta)


func _configure_camera() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	# The projection expects a width. Supply the live viewport's width in artwork units.
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_apply_zoom()
	_camera.near = 0.05
	_camera.far = BOOM_LENGTH * 4.0

	# Fixed pitch, no yaw or roll of its own: the rig supplies yaw.
	var pitch := deg_to_rad(IsoMetrics.PITCH_DEG)
	_camera.rotation = Vector3(-pitch, 0.0, 0.0)
	_camera.position = Vector3(0.0, sin(pitch), cos(pitch)) * BOOM_LENGTH


func _on_viewport_size_changed() -> void:
	_apply_zoom()
	viewport_framing_changed.emit()
	_reclamp()


## Binds `InputController.camera_zoom_requested` and `camera_rotate_requested`, and keeps the
## controller so a turn can hold its input off. Both intents reach every rig in the tree, so
## each one checks that it owns the live camera before acting: without that, a keypress during
## a fight would turn the hidden world camera too, and both rigs would take the lock.
func bind_input(input: InputController) -> void:
	if input == null:
		return
	if _input != input:
		# A rig re-bound mid-turn would otherwise hand the lock back to the wrong controller.
		_release_input()
		_input = input
	if not input.camera_zoom_requested.is_connected(_on_zoom_requested):
		input.camera_zoom_requested.connect(_on_zoom_requested)
	if not input.camera_rotate_requested.is_connected(_on_rotate_requested):
		input.camera_rotate_requested.connect(_on_rotate_requested)
	if not input.zoom_out_lock_changed.is_connected(_on_zoom_out_lock_changed):
		input.zoom_out_lock_changed.connect(_on_zoom_out_lock_changed)
	_zoom_out_locked = input.zoom_out_locked


func _on_zoom_out_lock_changed(is_locked: bool) -> void:
	_zoom_out_locked = is_locked


## The player's own zoom request, and the only place the zoom-out lock applies. Zoom-in is
## never restricted, and an undo of a zoom-in is still a zoom-in's worth of room: the lock
## stops at `DEFAULT_ZOOM` rather than at wherever the player happens to be.
##
## A view already wider than the default -- `zoom_to_fit` fitting a big battlefield -- is
## left alone rather than pulled in. Snapping it to the default would make a zoom-out press
## zoom the camera in, which is a worse answer than doing nothing.
func _on_zoom_requested(steps: int) -> void:
	if _camera == null or not _camera.current:
		return
	if steps < 0 and _zoom_out_locked:
		var room := roundi((zoom - DEFAULT_ZOOM) / ZOOM_STEP)
		if room <= 0:
			return
		steps = maxi(steps, -room)
	zoom_by(steps)


func _on_rotate_requested(steps: int) -> void:
	if _camera != null and _camera.current:
		rotate_steps(steps)


## Adjusts zoom by `steps` discrete increments, clamped to [ZOOM_MIN, ZOOM_MAX].
func zoom_by(steps: int) -> void:
	self.zoom = zoom + float(steps) * ZOOM_STEP


# -- yaw -----------------------------------------------------------------------------------

## The rig's own rotation for a given step.
static func yaw_radians(steps: int) -> float:
	return deg_to_rad(float(wrapi(steps, 0, YAW_STEPS)) * YAW_STEP_DEG)


func is_rotating() -> bool:
	return _rotating


## Turns the view by `steps` 90-degree steps about the rig's own pivot, tweened, with world
## input held off until it lands.
##
## Rotating the rig is all a turn is: the rig node sits at `focus` and the `Camera3D` hangs
## off it on the boom, so a yaw on the rig swings the camera around the point it is looking
## at rather than orbiting the world origin.
##
## `yaw_steps` commits the moment the turn starts rather than when it finishes. Nothing
## cancels a turn once it is under way, and `visible_size()` has to answer for the view the
## player is about to have -- `Battlefield` sizes a board off it. A request arriving mid-turn
## is dropped rather than queued: input is locked for the duration, so the only way to make
## one is from code, and a queue would keep the camera spinning for as long as something kept
## asking.
func rotate_steps(steps: int) -> void:
	if steps == 0 or _rotating or not is_inside_tree():
		return
	var to: float = rotation.y + deg_to_rad(float(steps) * YAW_STEP_DEG)
	_rotating = true
	_internal_yaw_write = true
	self.yaw_steps = yaw_steps + steps
	_internal_yaw_write = false
	_hold_input()
	_yaw_tween = create_tween()
	(_yaw_tween.tween_method(_apply_yaw_angle, rotation.y, to, YAW_TWEEN_SEC)
			.set_trans(Tween.TRANS_SINE)
			.set_ease(Tween.EASE_IN_OUT))
	_yaw_tween.tween_callback(_land_rotation)


func _apply_yaw_angle(angle: float) -> void:
	rotation.y = angle
	# Tweens update after _process, so keep the target in frame at the new angle here.
	if is_instance_valid(_follow_target):
		_set_focus_immediate(focus)


func _land_rotation() -> void:
	_rotating = false
	_yaw_tween = null
	# Exact quarter turns keep world X and Z on screen axes for pixel snapping.
	_apply_yaw_angle(yaw_radians(yaw_steps))
	_release_input()
	yaw_landed.emit(yaw_steps)


## Ends a turn in progress without waiting for the tween, snapping to the step it was headed
## for. The lock comes back here too, which is the whole point.
func _abort_rotation() -> void:
	if _yaw_tween != null:
		if _yaw_tween.is_valid():
			_yaw_tween.kill()
		_yaw_tween = null
	_rotating = false
	rotation.y = yaw_radians(yaw_steps)
	_release_input()


func _hold_input() -> void:
	if _holding_input or _input == null or not is_instance_valid(_input):
		return
	_holding_input = true
	_input.lock(LOCK_ROTATE)


func _release_input() -> void:
	if not _holding_input:
		return
	_holding_input = false
	if _input != null and is_instance_valid(_input):
		_input.release(LOCK_ROTATE)


# -- framing -------------------------------------------------------------------------------

## Visible world-space extent (X width, Z depth on the ground plane) at the current zoom.
##
## The screen span follows the viewport at the current pixel scale. The numbers swap at an
## odd `yaw_steps`, when the screen's horizontal axis runs along world Z.
func visible_size(at_zoom: float = zoom) -> Vector2:
	var size := screen_span(at_zoom)
	return Vector2(size.y, size.x) if yaw_steps % 2 == 1 else size


## Envelope of the view during a turn. Its corners sweep a larger area than either stop.
func swept_tiles() -> Vector2i:
	var cells := ceili(screen_span().length() / IsoMetrics.CELL)
	return Vector2i(cells, cells)


## View size on screen axes before yaw, measured in ground-plane world units.
func screen_span(at_zoom: float = zoom) -> Vector2:
	var design := Vector2(IsoMetrics.VIEW_PX)
	var viewport := get_viewport()
	var pixels := viewport.get_visible_rect().size if viewport != null else design
	if pixels.x <= 0.0 or pixels.y <= 0.0:
		pixels = design
	# If this rig is used in a smaller subviewport, scale both axes together.
	var design_scale := maxf(1.0, maxf(design.x / pixels.x, design.y / pixels.y))
	return pixels * (design_scale / (IsoMetrics.PX_PER_UNIT * at_zoom))


## Whole-cell span needed to cover the viewport at the current zoom.
func visible_tiles(at_zoom: float = zoom) -> Vector2i:
	var vis := visible_size(at_zoom)
	return Vector2i(ceili(vis.x / IsoMetrics.CELL), ceili(vis.y / IsoMetrics.CELL))


## Whether `span_cells` fits comfortably within the viewport at `candidate_zoom`.
## Leaves 1.0 / zoom cells of margin per side (32px at 1x) so edge units stay unclipped
## and clear of the combat follow deadzone.
func fits_span(span_cells: Vector2i, candidate_zoom: float = zoom) -> bool:
	var vis_cells := visible_size(candidate_zoom) / IsoMetrics.CELL
	var clearance: float = 2.0 / candidate_zoom + 0.01
	return vis_cells.x >= float(span_cells.x) + clearance and vis_cells.y >= float(span_cells.y) + clearance


## Picks the largest discrete zoom step <= `max_zoom` that fits `span_cells`, returning
## false (clamped at `ZOOM_MIN`) if even min zoom cannot contain it.
func zoom_to_fit(span_cells: Vector2i, max_zoom: float = 1.0) -> bool:
	var start := clampf(snappedf(max_zoom, ZOOM_STEP), ZOOM_MIN, ZOOM_MAX)
	var steps := roundi((start - ZOOM_MIN) / ZOOM_STEP)
	for i in range(steps + 1):
		var candidate := clampf(start - float(i) * ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
		if fits_span(span_cells, candidate):
			self.zoom = candidate
			return true
	self.zoom = ZOOM_MIN
	return false


## Follows `target` with damping, snapping immediately if `snap` is true or if `target`
## teleports (`>= teleport_distance` in one frame).
func follow(target: Node3D, snap: bool = false) -> void:
	if target == null or not is_instance_valid(target):
		clear_follow()
		return
	if target != _follow_target:
		follow_offset = Vector3.ZERO  # A new target doesn't inherit the old one's lean
	_follow_target = target
	var pos := local_position_of(target)
	_last_target_position = pos
	_desired_focus = _keep_target_in_frame(_clamp_focus(pos + follow_offset))
	if snap:
		_panning = false
		_set_focus_immediate(pos + follow_offset)
	else:
		_panning = true


## Smoothly damps `focus` toward `world_pos` without attaching a target node.
##
## The destination is clamped here and not only on arrival: `_step_follow` stops panning when
## `focus` has reached `_desired_focus`, and a destination the clamp will never let `focus`
## reach would leave `is_panning()` true forever -- which `CombatView` reads.
func pan_to(world_pos: Vector3) -> void:
	_follow_target = null
	_desired_focus = _clamp_focus(world_pos)
	_panning = true


## Smoothly damps `focus` toward the center of `cell`.
func pan_to_cell(cell: Vector2i) -> void:
	pan_to(IsoMetrics.cell_to_world(cell))


func clear_follow() -> void:
	_follow_target = null
	follow_offset = Vector3.ZERO
	_panning = false


func follow_target() -> Node3D:
	return _follow_target


func is_panning() -> bool:
	return _panning


## Centers the view on a cell immediately.
func focus_on_cell(cell: Vector2i) -> void:
	self.focus = IsoMetrics.cell_to_world(cell)


func _step_follow(delta: float) -> void:
	if _follow_target != null:
		if not is_instance_valid(_follow_target):
			_follow_target = null
			_panning = false
			return
		var target_pos := local_position_of(_follow_target)
		var teleported := target_pos.distance_to(_last_target_position) >= teleport_distance
		_last_target_position = target_pos
		var aim := target_pos + follow_offset
		_desired_focus = _keep_target_in_frame(_clamp_focus(aim))
		_panning = not teleported
		if teleported:
			_set_focus_immediate(aim)
			return

	if not _panning:
		return
	var artwork_px := _artwork_px()
	if follow_damping <= 0.0 or focus.distance_to(_desired_focus) <= artwork_px * 0.5:
		_set_focus_immediate(_desired_focus)
		_panning = false
		return
	var weight: float = 1.0 - exp(-follow_damping * delta)
	var next: Vector3 = focus.lerp(_desired_focus, weight)
	if next.distance_to(_desired_focus) <= artwork_px * 0.5:
		next = _desired_focus
		_panning = false
	_set_focus_immediate(next)



## Position of `target` in this rig's parent coordinate space.
func local_position_of(target: Node3D) -> Vector3:
	if target.is_inside_tree() and is_inside_tree():
		var parent := get_parent() as Node3D
		if parent != null:
			return parent.to_local(target.global_position)
		return target.global_position
	return target.position


func _set_focus_immediate(value: Vector3) -> void:
	_internal_focus_write = true
	self.focus = value
	_internal_focus_write = false


func _apply_zoom() -> void:
	if _camera != null:
		_camera.size = screen_span().x


func _artwork_px() -> float:
	# One artwork pixel is CELL / (TILE_PX * zoom) world units on both screen axes.
	return IsoMetrics.CELL / (float(IsoMetrics.TILE_PX) * zoom)


## Snapping on world axes rather than screen axes is correct at every yaw the rig can be at:
## at a multiple of 90 degrees, world X and world Z are each on a screen axis at
## `IsoMetrics.PX_PER_UNIT`, and so is world Y (`sin(45) * STRETCH` is 1). Mid-tween none of
## the three is, which is one of the reasons a turn is input-locked.
func _apply_focus() -> void:
	position = focus.snappedf(_artwork_px())


# -- level bounds --------------------------------------------------------------------------

func _on_grid_ready(grid: GridModel) -> void:
	bounds = grid.rect if grid != null else Rect2i()


## Re-applies the clamp to the focus already in force, after something other than a focus
## write changed what "in bounds" means: a zoom step, a yaw step, or a new level.
func _reclamp() -> void:
	if _camera == null or not _camera.current:
		return
	_desired_focus = _keep_target_in_frame(_clamp_focus(_desired_focus))
	_set_focus_immediate(focus)


## Near a map edge, the map clamp can move the pivot far enough from the hero for a
## turning view to clip their sprite. Leave room around the hero while follow catches up.
func _keep_target_in_frame(value: Vector3) -> Vector3:
	if not is_instance_valid(_follow_target):
		return value
	var offset := (local_position_of(_follow_target) - value).rotated(Vector3.UP, -rotation.y)
	var half := (screen_span() * 0.5 - Vector2.ONE * IsoMetrics.CELL).max(Vector2.ZERO)
	var correction := Vector3(
		offset.x - clampf(offset.x, -half.x, half.x),
		0.0,
		offset.z - clampf(offset.z, -half.y, half.y),
	)
	return value + correction.rotated(Vector3.UP, rotation.y)


## `value` pulled inside the level, so the view never runs off the end of the map.
##
## An axis the view is wider than is centred rather than clamped: no position keeps the void
## off both of its edges, and the centre is the one that is wrong evenly. Y is left alone --
## a `Rect2i` of cells says nothing about height, and the focus's Y is there for looking at
## raised ground.
func _clamp_focus(value: Vector3) -> Vector3:
	if not clamp_to_bounds or not bounds.has_area():
		return value

	var half := visible_size() * 0.5
	var low := Vector2(bounds.position) * IsoMetrics.CELL
	var high := Vector2(bounds.end) * IsoMetrics.CELL
	return Vector3(
		_clamp_axis(value.x, low.x, high.x, half.x),
		value.y,
		_clamp_axis(value.z, low.y, high.y, half.y),
	)



static func _clamp_axis(value: float, low: float, high: float, half: float) -> float:
	if high - low <= half * 2.0:
		return (low + high) * 0.5
	return clampf(value, low + half, high - half)
