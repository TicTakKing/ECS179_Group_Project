## Single source of truth for the camera/grid contract (board item #17).
##
## The grid is flat and square in world space: one cell is 1x1 world units on the XZ
## plane, Y is up. The camera is orthographic and pitched 45 degrees down, which
## squashes both a cell's depth axis and a sprite's height by cos(45) = 0.707. Every
## world-space shader undoes that with a clip-space vertical stretch of 1/cos(45) =
## sqrt(2) -- see `common/shaders/iso_stretch.gdshaderinc`.
##
## Net result: one cell and one 32x32 sprite both land on exactly 32x32 artwork pixels.
class_name IsoMetrics
extends Object

## Artwork pixels along one edge of a tile, and of a one-cell sprite.
const TILE_PX: int = 32

## Artwork-resolution framing. 4:3, and an exact whole number of tiles.
const VIEW_PX: Vector2i = Vector2i(640, 480)

## Tiles visible on screen.
const VIEW_TILES: Vector2i = VIEW_PX / TILE_PX

## World units per cell edge. The grid stays square so grid math and physics do not
## have to know the camera exists.
const CELL: float = 1.0

## Camera pitch, down from the horizon, onto the grid plane.
const PITCH_DEG: float = 45.0

## Clip-space vertical stretch that makes a cell render square: 1 / cos(PITCH_DEG).
## Only exact at 45 degrees, which is why the pitch is fixed.
const STRETCH: float = 1.4142135623730951

## Horizontal frustum extent at the artwork resolution and 1x zoom.
const ORTHO_WIDTH: float = VIEW_TILES.x * CELL

## Vertical ground extent at the artwork resolution and 1x zoom, after stretch.
const ORTHO_HEIGHT: float = VIEW_TILES.y * CELL

## Artwork pixels per world unit, on both screen axes, after the stretch.
const PX_PER_UNIT: float = TILE_PX / CELL


## Cell -> world position of the cell's center, `levels` cells above the grid plane.
static func cell_to_world(cell: Vector2i, level: float = 0.0) -> Vector3:
	return Vector3((cell.x + 0.5) * CELL, level * CELL, (cell.y + 0.5) * CELL)


## World position -> the cell containing it. Inverse of `cell_to_world`.
static func world_to_cell(world: Vector3) -> Vector2i:
	return Vector2i(floori(world.x / CELL), floori(world.z / CELL))


## Artwork pixel size -> world-space quad size for a sprite, so it renders 1:1.
static func sprite_size(size_px: Vector2i) -> Vector2:
	return Vector2(size_px) * (CELL / float(TILE_PX))


## Mouse/screen position -> the position `Camera3D` thinks it is, undoing the shaders'
## clip-space stretch. Anything that raycasts from the cursor (`project_ray_origin`,
## `project_ray_normal`, tile and unit picking) must go through this first, because the
## camera's own projection does not know about the stretch.
static func screen_to_camera(screen: Vector2, viewport_size: Vector2) -> Vector2:
	var center: float = viewport_size.y * 0.5
	return Vector2(screen.x, center + (screen.y - center) / STRETCH)


## Inverse: a `Camera3D.unproject_position` result -> where it actually renders. Needed
## for world-space UI, damage numbers and any 2D overlay tracking a 3D point.
static func camera_to_screen(projected: Vector2, viewport_size: Vector2) -> Vector2:
	var center: float = viewport_size.y * 0.5
	return Vector2(projected.x, center + (projected.y - center) * STRETCH)


## Facing names by grid direction. A character sheet's rows are named the same way, but a
## row is drawn as seen on screen, so the two only agree while the camera is unturned (#203).
const FACING_BY_DIRECTION: Dictionary[Vector2i, StringName] = {
	Vector2i(0, 1): &"down",
	Vector2i(-1, 0): &"left",
	Vector2i(1, 0): &"right",
	Vector2i(0, -1): &"up",
}
const DIRECTION_BY_FACING: Dictionary[StringName, Vector2i] = {
	&"down": Vector2i(0, 1),
	&"left": Vector2i(-1, 0),
	&"right": Vector2i(1, 0),
	&"up": Vector2i(0, -1),
}


## A grid direction -> the way it points on screen through `camera` (x right, y down),
## snapped to the nearer axis. The reverse of `InputController._cell_delta_for`. With no
## camera, or one looking straight down, the grid is taken to be the screen.
static func screen_direction(direction: Vector2i, camera: Camera3D) -> Vector2i:
	if camera == null or direction == Vector2i.ZERO:
		return direction
	var basis := camera.global_transform.basis
	# Flattened onto the grid plane, where a cell's y is world Z. +basis.z points back at
	# the viewer, which is screen-down on the board.
	var right := Vector2(basis.x.x, basis.x.z)
	var toward_viewer := Vector2(basis.z.x, basis.z.z)
	if right.length_squared() < 0.01 or toward_viewer.length_squared() < 0.01:
		return direction
	var along := Vector2(direction)
	var x := along.dot(right.normalized())
	var y := along.dot(toward_viewer.normalized())
	# Exactly halfway through a quarter turn the two tie; either row is as right as the other.
	if absf(x) >= absf(y):
		return Vector2i(1 if x > 0.0 else -1, 0)
	return Vector2i(0, 1 if y > 0.0 else -1)


## The sheet row for a character facing `facing` on the grid, as `camera` sees it. A name
## that is not a direction (or no camera) passes through unchanged.
static func screen_facing(facing: StringName, camera: Camera3D) -> StringName:
	if not DIRECTION_BY_FACING.has(facing):
		return facing
	return FACING_BY_DIRECTION.get(screen_direction(DIRECTION_BY_FACING[facing], camera), facing)
