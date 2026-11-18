## A sprite standing on the grid: a vertical quad, sized so one artwork pixel is one
## artwork pixel on screen, yawing with the camera but never tilting (board item #17).
##
## The upright-and-yaw-only billboard is done in `billboard_sprite.gdshader`, driven by
## `CameraRig.screen_right`, which this pushes into the material every frame.
##
## Deliberately not `@tool`: `mesh` and `material_override` are stored properties, so
## building them in the editor would serialize the generated quad, material and
## placeholder texture into whatever scene the billboard sits in.
class_name Billboard
extends MeshInstance3D

## Artwork size of the sprite. One cell is `IsoMetrics.TILE_PX` on a side.
@export var size_px: Vector2i = Vector2i(IsoMetrics.TILE_PX, IsoMetrics.TILE_PX):
	set(value):
		size_px = value
		if is_inside_tree():
			_build()

## Transparent artwork rows below the sprite's feet, in artwork pixels. Sheets pad a
## character out to a square frame so the widest pose fits, which leaves empty rows under
## the feet: the archer's ground line is row 46 of a 64px frame, so 17 rows are padding and
## `baseline_px` is 17. Without it the sprite hovers that many artwork pixels over its cell.
## Zero for art that is already trimmed to the feet.
@export var baseline_px: int = 0:
	set(value):
		baseline_px = value
		if is_inside_tree():
			_build()

## Cell the sprite stands on, in the parent's coordinate space. Its feet sit at the
## center of that cell, so a billboard's parent has to share the grid's origin.
@export var cell: Vector2i = Vector2i.ZERO:
	set(value):
		cell = value
		if is_inside_tree():
			_apply_cell()

var _texture: Texture2D
var _material: ShaderMaterial


func _ready() -> void:
	_build()
	_apply_cell()


func _process(_delta: float) -> void:
	_material.set_shader_parameter(&"camera_right", CameraRig.screen_right)


## Swaps the artwork. Takes a texture rather than a path so generated placeholder art
## and real imported art go through the same door.
func set_texture(texture: Texture2D) -> void:
	_texture = texture
	if is_inside_tree():
		_build()


func _build() -> void:
	var world_size := IsoMetrics.sprite_size(size_px)
	# Padding under the feet, in world units, so the pivot lands on the sprite's ground
	# line rather than on the bottom edge of its frame.
	var baseline := baseline_px * (IsoMetrics.CELL / float(IsoMetrics.TILE_PX))

	var quad := QuadMesh.new()
	quad.size = world_size
	# Pivot at the sprite's feet, so standing on a cell means y = 0.
	quad.center_offset = Vector3(0.0, world_size.y * 0.5 - baseline, 0.0)
	mesh = quad

	_material = ShaderMaterial.new()
	_material.shader = load("res://common/shaders/billboard_sprite.gdshader")
	_material.set_shader_parameter(&"albedo", _texture if _texture else FakeArt.character())
	_material.set_shader_parameter(&"camera_right", CameraRig.screen_right)
	material_override = _material

	# The shader rebuilds the quad around the origin from the camera's yaw, so the
	# mesh's own flat AABB would cull the sprite early once the rig rotates.
	set_custom_aabb(AABB(
		Vector3(-world_size.x * 0.5, -baseline, -world_size.x * 0.5),
		Vector3(world_size.x, world_size.y, world_size.x),
	))


func _apply_cell() -> void:
	position = IsoMetrics.cell_to_world(cell)
