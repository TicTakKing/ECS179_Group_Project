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

## Artwork size of one frame, which is the texture region and not the size of the
## character in it. Sheets pad a character out to a square frame so the widest pose fits,
## so this is 64x64 for the archer even though he is a 32x32 character. The quad has to be
## the whole region or the art renders at a fraction of its scale.
@export var size_px: Vector2i = Vector2i(IsoMetrics.TILE_PX, IsoMetrics.TILE_PX):
	set(value):
		size_px = value
		if is_inside_tree():
			_build()

## The character's own box inside that frame, in artwork pixels from the frame's top-left.
## This is the sprite's footprint: `Rect2i(16, 15, 32, 32)` for the archer, one cell at
## `IsoMetrics.TILE_PX`. The padding around it is there for the attack poses to reach into
## and hangs over the neighbouring cells, which is correct -- a drawn bow is wider than the
## archer holding it.
##
## It is also what stands the sprite on its cell. The box's bottom edge is the ground line,
## so the archer's feet land on the cell instead of hovering the 17 empty rows the frame
## leaves under them, and the box's horizontal center is the one that lines up with the
## cell center rather than the canvas's.
##
## Empty means the whole frame, which is right for art drawn tight to the cell.
@export var body_px: Rect2i = Rect2i():
	set(value):
		body_px = value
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
	# Where the frame's own center sits relative to the character's, in world units.
	var padding := _body_padding()

	var quad := QuadMesh.new()
	quad.size = world_size
	# Pivot at the character's feet and on his centerline, so standing on a cell means
	# y = 0. Not the quad's own bottom edge or center -- see `body_px`.
	quad.center_offset = Vector3(padding.x, world_size.y * 0.5 - padding.y, 0.0)
	mesh = quad

	_material = ShaderMaterial.new()
	_material.shader = load("res://common/shaders/billboard_sprite.gdshader")
	_material.set_shader_parameter(&"albedo", _texture if _texture else FakeArt.character())
	_material.set_shader_parameter(&"camera_right", CameraRig.screen_right)
	material_override = _material

	# The shader rebuilds the quad around the origin from the camera's yaw, so the
	# mesh's own flat AABB would cull the sprite early once the rig rotates. The sweep
	# radius carries the horizontal padding too: a character sitting off-center in his
	# frame swings the far edge of the quad out further than half its width.
	var radius: float = world_size.x * 0.5 + absf(padding.x)
	set_custom_aabb(AABB(
		Vector3(-radius, -padding.y, -radius),
		Vector3(radius * 2.0, world_size.y, radius * 2.0),
	))


func _apply_cell() -> void:
	position = IsoMetrics.cell_to_world(cell)


## The character's footprint in artwork pixels, which is one cell square for a one-cell
## character however big the frame around him is. Anything that wants a sprite's size on
## the grid -- selection, a highlight, a health bar -- wants this and not `size_px`.
func footprint_px() -> Vector2i:
	return body_px.size if body_px.has_area() else size_px


## Frame padding, in world units: x is how far the frame's center sits right of the
## character's, y is how much empty frame is under his feet. Both zero when the character
## fills his frame.
func _body_padding() -> Vector2:
	var body := body_px if body_px.has_area() else Rect2i(Vector2i.ZERO, size_px)
	var per_px: float = IsoMetrics.CELL / float(IsoMetrics.TILE_PX)
	return Vector2(
		(size_px.x * 0.5 - body.position.x - body.size.x * 0.5) * per_px,
		(size_px.y - body.end.y) * per_px,
	)
