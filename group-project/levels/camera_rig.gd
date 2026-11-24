## Orthographic 45-degree camera rig (board item #17).
##
## The rig node owns position and yaw; the `Camera3D` child is pushed back along the
## view direction and never moves on its own, so animating the rig is the only way the
## view changes. Framing comes from `IsoMetrics`, not from editor values.
##
## Yaw, zoom, damped follow and combat framing are still outstanding (see SPEC.md).
##
## Deliberately not `@tool`: `Camera3D.projection`, `size` and the rest are stored
## properties, so configuring them in the editor would bake today's numbers into
## `world.tscn` and leave them to go stale when this contract changes.
class_name CameraRig
extends Node3D

## How far back the camera sits. Orthographic, so this only sets clipping headroom.
const BOOM_LENGTH: float = 32.0

## Point the view is centered on, in world space. Snapped to whole artwork pixels, so
## tile edges and sprite pixels never land on a half pixel. Y is honoured, for looking
## at raised ground.
@export var focus: Vector3 = Vector3(10.0, 0.0, 7.5):
	set(value):
		focus = value
		_apply_focus()

## World-space "camera right", as seen on screen. Shared with shaders that billboard
## toward the camera (`billboard_sprite.gdshader`) as a uniform, rather than having
## them read `INV_VIEW_MATRIX`: that matrix is the *light's* view during a shadow
## pass, not the main camera's, which would billboard (and shadow-cast) sprites
## toward the light instead. Kept live for when the rig gains yaw (see SPEC.md).
static var screen_right: Vector3 = Vector3.RIGHT

@onready var _camera: Camera3D = $Camera3D


func _ready() -> void:
	_configure_camera()
	_apply_focus()
	_update_screen_right()


func _process(_delta: float) -> void:
	_update_screen_right()


func _update_screen_right() -> void:
	screen_right = _camera.global_transform.basis.x


func _configure_camera() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	# Width-locked framing: exactly VIEW_TILES.x cells across at any window aspect.
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_camera.size = IsoMetrics.ORTHO_WIDTH
	_camera.near = 0.05
	_camera.far = BOOM_LENGTH * 4.0

	# Fixed pitch, no yaw or roll of its own: the rig supplies yaw.
	var pitch := deg_to_rad(IsoMetrics.PITCH_DEG)
	_camera.rotation = Vector3(-pitch, 0.0, 0.0)
	_camera.position = Vector3(0.0, sin(pitch), cos(pitch)) * BOOM_LENGTH


## Centers the view on a cell.
func focus_on_cell(cell: Vector2i) -> void:
	focus = IsoMetrics.cell_to_world(cell)


func _apply_focus() -> void:
	# One artwork pixel is CELL / TILE_PX world units on both screen axes, because the
	# stretch cancels the 45-degree squash exactly.
	var artwork_px: float = IsoMetrics.CELL / float(IsoMetrics.TILE_PX)
	position = focus.snappedf(artwork_px)
