# Class of sprite which can stretch to fit 1:1 on the pixel grid
# Is motified through AnimationPlayer and AnimationTree nodes
# Swaps normal visuals for the visuals stretched by the shader
class_name IsoSprite3D
extends Sprite3D

const SHADER: Shader = preload("res://common/shaders/billboard_sprite.gdshader")

## The character's own box inside one frame, in artwork pixels from the frame's
## top-left. Its bottom edge is the ground line and its horizontal center the
## centerline, so this is what stands the sprite on its cell: `Rect2i(16, 15, 32, 32)`
## for the archer, a 32x32 character padded out to a 64x64 frame. Also the sprite's
## footprint -- see `footprint_px`.
##
## Empty means the whole frame, which is right for art drawn tight to the cell.


@export var body_px: Rect2i = Rect2i():
	set(value):
		body_px = value
		if is_inside_tree():
			_layout()

var _material: ShaderMaterial
## Frame size the current `offset` and AABB were built for. `hframes`, `vframes` and
## `region_rect` have no change signal, so `_process` compares against this.
var _laid_out_frame: Vector2i = Vector2i(-1, -1)


func _ready() -> void:
	# The shader rebuilds the quad from the mesh's XY plane around the node's origin,
	# and does the billboarding itself. Forced here so a stray inspector edit can't
	# double-billboard or lay the quad on the wrong axis.
	billboard = BaseMaterial3D.BILLBOARD_DISABLED
	axis = Vector3.AXIS_Z
	centered = true
	pixel_size = IsoMetrics.CELL / float(IsoMetrics.TILE_PX)

	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter(&"camera_right", CameraRig.screen_right)
	material_override = _material

	texture_changed.connect(_on_texture_changed)
	_on_texture_changed()


func _process(_delta: float) -> void:
	_material.set_shader_parameter(&"camera_right", CameraRig.screen_right)
	if frame_size_px() != _laid_out_frame:
		_layout()


## Size of one frame in artwork pixels: the texture (or `region_rect`) cut into
## `hframes` x `vframes`. Zero without a texture.
func frame_size_px() -> Vector2i:
	if texture == null:
		return Vector2i.ZERO
	var base: Vector2 = region_rect.size if region_enabled else texture.get_size()
	return Vector2i(base / Vector2(hframes, vframes))


## The character's footprint in artwork pixels, which is one cell square for a one-cell
## character however big the frame around him is. Anything that wants a sprite's size on
## the grid -- selection, a highlight, a health bar -- wants this and not the frame size.
func footprint_px() -> Vector2i:
	return body_px.size if body_px.has_area() else frame_size_px()


# Bypassing camera_contract.gd
## Drops back to `FakeArt`'s one-cell character with the magenta corner marks that
## `common/tests/camera_contract.gd` measures a sprite's on-screen size from.
func use_measurable_art() -> void:
	region_enabled = false
	hframes = 1
	vframes = 1
	frame = 0
	body_px = Rect2i()
	texture = FakeArt.character()


func _on_texture_changed() -> void:
	# A sampler uniform doesn't see Sprite3D's texture on its own. The frame's window
	# needs no help: Sprite3D writes it into the quad's UVs, so the shader's `region`
	# stays at its default of the whole texture.
	_material.set_shader_parameter(&"albedo", texture)
	_layout()


## Pivots the quad on the character's feet and centerline, and sizes the AABB for the
## shader's yaw. Sprite3D's `offset` is in artwork pixels with +Y up.
func _layout() -> void:
	var frame_px: Vector2i = frame_size_px()
	_laid_out_frame = frame_px
	var body: Rect2i = body_px if body_px.has_area() else Rect2i(Vector2i.ZERO, frame_px)
	var new_offset := Vector2(
		frame_px.x * 0.5 - (body.position.x + body.size.x * 0.5),
		body.end.y - frame_px.y * 0.5,
	)
	# Setting `offset` rebuilds the mesh even when the value is unchanged.
	if offset != new_offset:
		offset = new_offset

	# The shader rebuilds the quad around the origin from the camera's yaw, so the
	# mesh's own flat AABB would cull the sprite early once the rig rotates. The sweep
	# radius carries the horizontal offset too: a character off-center in his frame
	# swings the far edge of the quad out further than half its width.
	var world_size: Vector2 = IsoMetrics.sprite_size(frame_px)
	var shift: Vector2 = new_offset * pixel_size
	var radius: float = world_size.x * 0.5 + absf(shift.x)
	var bottom: float = shift.y - world_size.y * 0.5
	set_custom_aabb(AABB(
		Vector3(-radius, bottom, -radius),
		Vector3(radius * 2.0, world_size.y, radius * 2.0),
	))
