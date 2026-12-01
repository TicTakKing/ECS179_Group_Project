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

## Animation frames for the sprite, cut into 64x64 regions by the pack's own sheets.
## When this is set the billboard plays `animation` out of it and advances itself; when it
## is not, it draws whatever `set_texture` was handed, and `FakeArt`'s placeholder when
## nothing was.
@export var frames: SpriteFrames:
	set(value):
		frames = value
		_frame = 0
		_frame_clock = 0.0
		if is_inside_tree():
			_apply_frame()

## Which animation in `frames` to play. Ignored without `frames`.
@export var animation: StringName = &"idle_down":
	set(value):
		animation = value
		_frame = 0
		_frame_clock = 0.0
		if is_inside_tree():
			_apply_frame()

## Cell the sprite stands on, in the parent's coordinate space. Its feet sit at the
## center of that cell, so a billboard's parent has to share the grid's origin.
@export var cell: Vector2i = Vector2i.ZERO:
	set(value):
		cell = value
		if grid != null:
			grid.move_occupant(self, value)
		if is_inside_tree():
			_apply_cell()

## The grid this billboard is registered on, if any. Set by whoever owns the grid
## (`TileController`), never by the billboard itself, so one outside a grid works as before.
## While set, every change to `cell` keeps the grid's occupant registry in step.
var grid: GridModel = null

var _texture: Texture2D
var _material: ShaderMaterial
var _frame: int = 0
## Fractional frames owed to `animation` since the last step, so a sprite whose animation
## is slower than the display's refresh keeps its timing instead of advancing every frame.
var _frame_clock: float = 0.0


func _ready() -> void:
	_build()
	_apply_cell()


func _process(delta: float) -> void:
	_material.set_shader_parameter(&"camera_right", CameraRig.screen_right)
	_advance(delta)


## Swaps the artwork. Takes a texture rather than a path so generated placeholder art
## and real imported art go through the same door. `frames`, when set, wins over this.
func set_texture(texture: Texture2D) -> void:
	_texture = texture
	if is_inside_tree():
		_apply_frame()


## Drops back to `FakeArt`'s generated character, one cell square with the magenta corner
## marks `common/tests/camera_contract.gd` measures a sprite's on-screen size from. The
## real art carries no such marks and sits inside a padded 64px frame, so the contract
## test calls this on every billboard it finds, the way it sets `GridRenderer.measurable_art`.
func use_measurable_art() -> void:
	frames = null
	_texture = null
	size_px = Vector2i(IsoMetrics.TILE_PX, IsoMetrics.TILE_PX)
	body_px = Rect2i()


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
	_material.set_shader_parameter(&"camera_right", CameraRig.screen_right)
	material_override = _material
	_apply_frame()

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


## Steps `animation` along by `delta`, at the speed the `SpriteFrames` resource itself
## declares. A no-op for a still sprite, and for a finished one-shot.
##
## Frames are spent one at a time rather than by dividing the clock, because a
## `SpriteFrames` gives each frame its own relative duration and a sheet with a long hold
## on one pose would play evenly otherwise. The loop is capped at a full cycle, so a
## dropped frame or a debugger pause costs at most one cycle instead of spinning.
func _advance(delta: float) -> void:
	if frames == null or not frames.has_animation(animation):
		return
	var count: int = frames.get_frame_count(animation)
	var speed: float = frames.get_animation_speed(animation)
	if count <= 1 or speed <= 0.0:
		return

	var looping: bool = frames.get_animation_loop(animation)
	_frame_clock += delta * speed
	var next: int = _frame
	for _step: int in count:
		var owed: float = frames.get_frame_duration(animation, next)
		if owed <= 0.0 or _frame_clock < owed:
			break
		if next == count - 1 and not looping:
			# Nothing left to spend the clock on; parking it keeps a long-finished
			# one-shot from jumping a frame the moment it is set looping again.
			_frame_clock = 0.0
			break
		_frame_clock -= owed
		next = (next + 1) % count

	if next == _frame:
		return
	_frame = next
	_apply_frame()


## Pushes the current frame into the material, without rebuilding the quad around it:
## the mesh only changes when `size_px` or `body_px` do, and this runs every few frames.
##
## A frame off a `SpriteFrames` is an `AtlasTexture`, and binding one to a `sampler2D`
## binds its whole sheet -- the region is a 2D drawing feature and the shader never sees
## it -- so the window into the sheet goes across separately. Only a plain region is
## carried: an `AtlasTexture` with a `margin`, or one nested inside another, draws wrong
## here, and nothing the packs ship is cut that way.
func _apply_frame() -> void:
	if _material == null:
		return
	var texture: Texture2D = _current_texture()
	var atlas := texture as AtlasTexture
	if atlas == null or atlas.atlas == null:
		_material.set_shader_parameter(&"albedo", texture)
		_material.set_shader_parameter(&"region", Vector4(0.0, 0.0, 1.0, 1.0))
		return
	var sheet := Vector2(atlas.atlas.get_size())
	_material.set_shader_parameter(&"albedo", atlas.atlas)
	_material.set_shader_parameter(&"region", Vector4(
		atlas.region.position.x / sheet.x,
		atlas.region.position.y / sheet.y,
		atlas.region.size.x / sheet.x,
		atlas.region.size.y / sheet.y))


## The artwork to draw right now: the current animation frame, else whatever `set_texture`
## was handed, else placeholder art.
func _current_texture() -> Texture2D:
	var frame: Texture2D = _animation_frame()
	if frame != null:
		return frame
	return _texture if _texture else FakeArt.character()


## The current frame of `animation`, or null when `frames` has none to give. An empty slot
## in a `SpriteFrames` reads back as null, and binding that would blank the sprite rather
## than fall through to the art it does have.
func _animation_frame() -> Texture2D:
	if frames == null or not frames.has_animation(animation):
		return null
	var count: int = frames.get_frame_count(animation)
	if count == 0:
		return null
	return frames.get_frame_texture(animation, mini(_frame, count - 1))
