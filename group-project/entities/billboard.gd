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

## A one-shot has played out its last frame. `anim` names the animation that finished, so a
## listener waiting on an attack is not woken by a death (#75).
##
## A loop never emits this: it has no end. A finished one-shot stays finished until
## `animation` or `frames` is set again, so the signal fires once per play rather than once
## a frame. `CharacterVisuals` carries the same signal with the same shape, so combat can
## await either visual without knowing which one it has.
signal animation_finished(anim: StringName)

## Odd multipliers for the cell hash behind `phase_from_cell`, one per axis, so that two
## neighbouring cells land far apart in the cycle rather than a frame apart.
const PHASE_MIX_X: int = 73856093
const PHASE_MIX_Y: int = 19349663
## How finely the cycle is divided: a phase is one of this many positions in it, which is
## finer than a frame of any sheet in the packs.
const PHASE_STEPS: int = 64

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
		_restart()
		if is_inside_tree():
			_apply_frame()

## Which animation in `frames` to play. Ignored without `frames`.
@export var animation: StringName = &"idle_down":
	set(value):
		animation = value
		_restart()
		if is_inside_tree():
			_apply_frame()

## Whether a loop starts partway through, at a point taken from the cell the sprite stands
## on. Billboards sharing one `SpriteFrames` otherwise all start on frame 0, so the three
## archers in `world.tscn` idle in lockstep and read as one animation played three times
## rather than as three characters breathing (#75).
##
## The cell and not `randf()`: the same cell gives the same frame on every run, so a
## screenshot taken twice is the same screenshot. The cell is read when the animation
## starts, which for a sprite placed in a scene file is `_ready()` -- the first moment its
## `cell` is the one the scene gave it rather than the default.
##
## A move does not re-deal the phase, but only because the callers do not re-assign
## `animation` mid-walk: this setter cannot tell "face the other way" from "play it again",
## so anything that writes the same animation name every step re-cuts the cycle from the new
## cell. `UnitMover._face()` assigns only on a change for exactly that reason; a new caller
## that walks a unit has to do the same.
##
## One-shots ignore it: an attack that began halfway through would miss its own wind-up.
@export var phase_from_cell: bool = true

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
## Whether the one-shot in `animation` has played out. Latched, so the sprite rests on its
## last frame and `animation_finished` is emitted once rather than every frame after.
var _finished: bool = false


func _enter_tree() -> void:
	ShaderLighting.subscribe(_on_lighting_changed)
	if _material != null:
		ShaderLighting.apply_to(_material)


func _ready() -> void:
	_build()
	_apply_cell()
	# After `_apply_cell()`, because the phase comes off the cell and this is the first
	# point at which a scene's own cell has been deserialized.
	_restart()


func _exit_tree() -> void:
	ShaderLighting.unsubscribe(_on_lighting_changed)


func _process(delta: float) -> void:
	_material.set_shader_parameter(&"camera_right", CameraRig.screen_right)
	_advance(delta)


func _on_lighting_changed() -> void:
	if _material != null:
		ShaderLighting.apply_to(_material)


## Swaps the artwork. Takes a texture rather than a path so generated placeholder art
## and real imported art go through the same door. `frames`, when set, wins over this.
func set_texture(texture: Texture2D) -> void:
	_texture = texture
	if is_inside_tree():
		_apply_frame()


## Drops back to `FakeArt`'s generated character, one cell square with the magenta corner
## marks `common/tests/camera_contract.gd` measures a sprite's on-screen size from. The
## real art carries no such marks and sits inside a padded 64px frame, so the contract
## test calls this on every billboard it finds.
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
	ShaderLighting.apply_to(_material)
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
func _advance(delta: float) -> void:
	if _finished or frames == null or not frames.has_animation(animation):
		return
	var count: int = frames.get_frame_count(animation)
	var speed: float = frames.get_animation_speed(animation)
	if count < 1 or speed <= 0.0:
		return
	var looping: bool = frames.get_animation_loop(animation)
	# A loop of one frame has nowhere to go. A one-shot of one frame does have somewhere to
	# go: it still owes an `animation_finished`, or whatever is awaiting it waits for ever.
	if looping and count == 1:
		return
	_frame_clock += delta * speed
	_spend_clock(count, looping)


## Pays `_frame_clock` out in frames of `animation` and reports a one-shot that has run
## out of them.
##
## Frames are spent one at a time rather than by dividing the clock, because a
## `SpriteFrames` gives each frame its own relative duration and a sheet with a long hold
## on one pose would play evenly otherwise. The walk is capped at a full cycle, so a
## dropped frame or a debugger pause costs at most one cycle instead of spinning.
func _spend_clock(count: int, looping: bool) -> void:
	var next: int = _frame
	var ended: bool = false
	for _step: int in count:
		var owed: float = frames.get_frame_duration(animation, next)
		if owed <= 0.0 or _frame_clock < owed:
			break
		if next == count - 1 and not looping:
			# Nothing left to spend the clock on; parking it keeps a long-finished
			# one-shot from jumping a frame the moment it is set looping again.
			_frame_clock = 0.0
			ended = true
			break
		_frame_clock -= owed
		next = (next + 1) % count

	if next != _frame:
		_frame = next
		_apply_frame()
	if ended and not _finished:
		_finished = true
		animation_finished.emit(animation)


## Puts `animation` back to the frame a fresh play of it starts on: the first frame for a
## one-shot, and `phase_from_cell`'s way into the cycle for a loop.
func _restart() -> void:
	_frame = 0
	_frame_clock = 0.0
	_finished = false
	if not phase_from_cell or frames == null or not frames.has_animation(animation):
		return
	var count: int = frames.get_frame_count(animation)
	if count <= 1 or not frames.get_animation_loop(animation):
		return
	var phase: float = _cell_phase(cell)
	if phase <= 0.0:
		return
	# Walked rather than divided, for the same reason `_spend_clock` walks: the phase is a
	# fraction of the cycle's weight, and the frames that weight is spread over are uneven.
	_frame_clock = phase * _cycle_weight(count)
	_spend_clock(count, true)


## What one cycle of `animation` costs in the units `_frame_clock` counts. Those are frame
## weights and not seconds: a frame's duration in a `SpriteFrames` is relative to the
## animation's own speed.
func _cycle_weight(count: int) -> float:
	var total: float = 0.0
	for index: int in count:
		total += frames.get_frame_duration(animation, index)
	return total


## Where in its cycle a sprite standing on `at` starts, as a fraction of one cycle. A hash
## of the cell rather than a random draw, so two neighbours idle out of step while the same
## cell answers the same on every run, which is what keeps a screenshot reproducible and
## lets `billboard_contract` assert exact frame numbers.
static func _cell_phase(at: Vector2i) -> float:
	var mixed: int = absi((at.x * PHASE_MIX_X) ^ (at.y * PHASE_MIX_Y))
	return float(mixed % PHASE_STEPS) / float(PHASE_STEPS)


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
