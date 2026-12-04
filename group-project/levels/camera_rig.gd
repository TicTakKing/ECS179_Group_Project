## Orthographic 45-degree camera rig (board item #17).
##
## The rig node owns position and yaw; the `Camera3D` child is pushed back along the
## view direction and never moves on its own, so animating the rig is the only way the
## view changes. Framing comes from `IsoMetrics`, not from editor values.
##
## Yaw is still outstanding (see SPEC.md).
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

const ZOOM_MIN: float = 0.25
const ZOOM_MAX: float = 2.0
const ZOOM_STEP: float = 0.25
const DEFAULT_FOLLOW_DAMPING: float = 10.0
const DEFAULT_TELEPORT_CELLS: float = 2.5

signal zoom_changed(new_zoom: float)

## Point the view is centered on, in world space. Snapped to whole artwork pixels, so
## tile edges and sprite pixels never land on a half pixel. Y is honoured, for looking
## at raised ground. Assigning directly snaps immediately and stops any active follow/pan.
@export var focus: Vector3 = Vector3(10.0, 0.0, 7.5):
	set(value):
		focus = value
		_apply_focus()
		if not _internal_focus_write:
			_follow_target = null
			_desired_focus = focus
			_panning = false

## Discrete camera zoom factor (1.0 = native 20x15 cells at 32px/cell). Clamped to
## [ZOOM_MIN, ZOOM_MAX] in steps of ZOOM_STEP.
@export_range(ZOOM_MIN, ZOOM_MAX, ZOOM_STEP) var zoom: float = 1.0:
	set(value):
		var next := clampf(snappedf(value, ZOOM_STEP), ZOOM_MIN, ZOOM_MAX)
		if is_equal_approx(zoom, next):
			zoom = next
			return
		zoom = next
		_apply_zoom()
		_apply_focus()
		zoom_changed.emit(zoom)

## Exponential follow rate (1/s). Higher tracks tighter; <= 0 snaps immediately.
@export var follow_damping: float = DEFAULT_FOLLOW_DAMPING

## Single-frame target jump (world units) treated as a teleport rather than a walk, snapping
## the camera immediately instead of tweening across the map.
@export var teleport_distance: float = DEFAULT_TELEPORT_CELLS * IsoMetrics.CELL

## World-space "camera right", as seen on screen. Shared with shaders that billboard
## toward the camera (`billboard_sprite.gdshader`) as a uniform, rather than having
## them read `INV_VIEW_MATRIX`: that matrix is the *light's* view during a shadow
## pass, not the main camera's, which would billboard (and shadow-cast) sprites
## toward the light instead. Kept live for when the rig gains yaw (see SPEC.md).
static var screen_right: Vector3 = Vector3.RIGHT

@onready var _camera: Camera3D = $Camera3D

var _follow_target: Node3D = null
var _last_target_position: Vector3 = Vector3.ZERO
var _desired_focus: Vector3 = Vector3(10.0, 0.0, 7.5)
var _panning: bool = false
var _internal_focus_write: bool = false


func _ready() -> void:
	_configure_camera()
	_set_focus_immediate(focus)
	_desired_focus = focus
	_update_screen_right()


func _process(delta: float) -> void:
	_step_follow(delta)
	_update_screen_right()


func _update_screen_right() -> void:
	screen_right = _camera.global_transform.basis.x


func _configure_camera() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	# Width-locked framing: VIEW_TILES.x / zoom cells across at any window aspect.
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_apply_zoom()
	_camera.near = 0.05
	_camera.far = BOOM_LENGTH * 4.0

	# Fixed pitch, no yaw or roll of its own: the rig supplies yaw.
	var pitch := deg_to_rad(IsoMetrics.PITCH_DEG)
	_camera.rotation = Vector3(-pitch, 0.0, 0.0)
	_camera.position = Vector3(0.0, sin(pitch), cos(pitch)) * BOOM_LENGTH


## Binds `InputController.camera_zoom_requested` so zoom works only when this camera is live.
func bind_input(input: InputController) -> void:
	if input == null:
		return
	if not input.camera_zoom_requested.is_connected(_on_zoom_requested):
		input.camera_zoom_requested.connect(_on_zoom_requested)


func _on_zoom_requested(steps: int) -> void:
	if _camera != null and _camera.current:
		zoom_by(steps)


## Adjusts zoom by `steps` discrete increments, clamped to [ZOOM_MIN, ZOOM_MAX].
func zoom_by(steps: int) -> void:
	self.zoom = zoom + float(steps) * ZOOM_STEP


## Visible world-space extent (X width, Z depth on the ground plane) at the current zoom.
func visible_size(at_zoom: float = zoom) -> Vector2:
	return Vector2(IsoMetrics.ORTHO_WIDTH / at_zoom, IsoMetrics.ORTHO_HEIGHT / at_zoom)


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
	_follow_target = target
	var pos := local_position_of(target)
	_last_target_position = pos
	_desired_focus = pos
	if snap:
		_panning = false
		_set_focus_immediate(pos)
	else:
		_panning = true


## Smoothly damps `focus` toward `world_pos` without attaching a target node.
func pan_to(world_pos: Vector3) -> void:
	_follow_target = null
	_desired_focus = world_pos
	_panning = true


## Smoothly damps `focus` toward the center of `cell`.
func pan_to_cell(cell: Vector2i) -> void:
	pan_to(IsoMetrics.cell_to_world(cell))


func clear_follow() -> void:
	_follow_target = null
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
		if target_pos.distance_to(_last_target_position) >= teleport_distance:
			_last_target_position = target_pos
			_desired_focus = target_pos
			_panning = false
			_set_focus_immediate(target_pos)
			return
		_last_target_position = target_pos
		_desired_focus = target_pos
		_panning = true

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
		_camera.size = IsoMetrics.ORTHO_WIDTH / zoom


func _artwork_px() -> float:
	# One artwork pixel is CELL / (TILE_PX * zoom) world units on both screen axes.
	return IsoMetrics.CELL / (float(IsoMetrics.TILE_PX) * zoom)


func _apply_focus() -> void:
	position = focus.snappedf(_artwork_px())
