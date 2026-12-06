## Checks that a `Billboard` stands its character on his cell, whatever padding the sheet
## wraps him in, and that it steps a `SpriteFrames` at the resource's own timing. The archer is a 32x32 character on a 64x64 frame with 17 empty rows under
## his feet, so a quad built from the frame alone puts him half a cell in the air and, for
## art that is not centered in its frame, half a cell sideways as well.
##
## Run it from the project root:
##     godot --headless --path . common/tests/billboard_contract.tscn
##
## Headless is fine: this reads the generated mesh and AABB, and never draws them.
extends Node

## Frame, body box, and what the character's footprint should come to.
const CASES: Array[Dictionary] = [
	{
		"name": "untrimmed art, body fills the frame",
		"size": Vector2i(32, 32),
		"body": Rect2i(),
		"footprint": Vector2i(32, 32),
	},
	{
		"name": "archer: 32x32 body centered on a 64x64 frame, ground line at row 46",
		"size": Vector2i(64, 64),
		"body": Rect2i(16, 15, 32, 32),
		"footprint": Vector2i(32, 32),
	},
	{
		"name": "body in the frame's bottom-left corner",
		"size": Vector2i(64, 64),
		"body": Rect2i(0, 32, 32, 32),
		"footprint": Vector2i(32, 32),
	},
]

var _failures: int = 0


const ARCHER_FRAMES: String = "res://common/assets/characters/archer/sprite_sheets/archer_frames.tres"


func _ready() -> void:
	for case: Dictionary in CASES:
		_check(case)
	_check_animation()
	if _failures == 0:
		print("billboard contract: all checks passed")
	else:
		printerr("billboard contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


## The archer's idle is 12 frames at speed 8, every frame weighted 1.0, so a frame is owed
## an eighth of a second and a cycle takes a second and a half. Stepped in 60ths rather
## than in whole frames, because the clock has to carry a remainder between steps for a
## sprite whose animation is slower than the display.
##
## The tick counts deliberately land between frame boundaries. Summing 1/60 fifteen times
## comes out a hair under the quarter second a whole number of frames would need, so a
## check sitting exactly on a boundary measures float drift rather than the animation.
func _check_animation() -> void:
	print("archer idle steps at the resource's own speed")
	var billboard := Billboard.new()
	billboard.size_px = Vector2i(64, 64)
	billboard.body_px = Rect2i(16, 15, 32, 32)
	billboard.frames = load(ARCHER_FRAMES)
	billboard.animation = &"idle_down"
	add_child(billboard)

	var tick: float = 1.0 / 60.0
	for step: int in 16:
		billboard._advance(tick)
	# 16 ticks is about 0.267s, which owes two frames and a seventh of a third.
	if billboard._frame != 2:
		_fail("after 16 ticks the frame is %d, want 2" % billboard._frame)

	for step: int in 90:
		billboard._advance(tick)
	# 90 more is a second and a half: one whole cycle, back to the same frame.
	if billboard._frame != 2:
		_fail("a cycle later the frame is %d, want 2" % billboard._frame)

	# A one-shot holds its last frame instead of wrapping.
	billboard.animation = &"attack_down"
	var count: int = billboard.frames.get_frame_count(&"attack_down")
	for step: int in 600:
		billboard._advance(tick)
	if billboard._frame != count - 1:
		_fail("finished attack rests on frame %d, want %d" % [billboard._frame, count - 1])

	billboard.queue_free()
	_check_frame_durations()


## A frame's duration is a weight, not a time: a `SpriteFrames` can hold one pose three
## times as long as the next. Nothing the packs ship does, so this builds a resource that
## does -- otherwise the uniform-weight archer passes just as well without the feature.
func _check_frame_durations() -> void:
	print("a frame held three times as long is shown three times as long")
	var held := SpriteFrames.new()
	held.add_animation(&"held")
	held.set_animation_speed(&"held", 1.0)
	held.set_animation_loop(&"held", false)
	var art: Texture2D = FakeArt.character()
	held.add_frame(&"held", art, 3.0)
	held.add_frame(&"held", art, 1.0)

	var billboard := Billboard.new()
	billboard.frames = held
	billboard.animation = &"held"
	add_child(billboard)

	# Two and a half seconds is most of the first frame's three, so it has not moved.
	billboard._advance(2.5)
	if billboard._frame != 0:
		_fail("at 2.5s of a 3s frame the frame is %d, want 0" % billboard._frame)

	# A second more spends the first frame's three and starts the second.
	billboard._advance(1.0)
	if billboard._frame != 1:
		_fail("at 3.5s the frame is %d, want 1" % billboard._frame)

	billboard.queue_free()


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _check(case: Dictionary) -> void:
	print(case["name"])
	var billboard := Billboard.new()
	billboard.size_px = case["size"]
	billboard.body_px = case["body"]
	add_child(billboard)

	if billboard.footprint_px() != case["footprint"]:
		_fail("footprint is %s, want %s" % [billboard.footprint_px(), case["footprint"]])

	# The quad has to be the whole frame, or the art renders at a fraction of its scale.
	var quad: QuadMesh = billboard.mesh
	var frame: Vector2 = IsoMetrics.sprite_size(case["size"])
	if not quad.size.is_equal_approx(frame):
		_fail("quad is %s world units, want the whole frame at %s" % [quad.size, frame])

	# The character's own ground line and centerline, read back off the built mesh rather
	# than recomputed the way the billboard computes them. Both belong at the origin: that
	# is what "standing on the cell" means.
	var anchor := _body_anchor(billboard, case)
	if not anchor.is_equal_approx(Vector2.ZERO):
		_fail("body sits %.3f right of and %.3f above its cell, want 0 and 0" % [anchor.x, anchor.y])

	# The shader sweeps the quad around the origin with the camera's yaw, so the AABB has
	# to hold the quad at every yaw, not just the one it was built at.
	var aabb: AABB = billboard.get_custom_aabb()
	var reach: float = maxf(absf(quad.center_offset.x - quad.size.x * 0.5), absf(quad.center_offset.x + quad.size.x * 0.5))
	# Grown by a hair: the corners land exactly on the box's faces, and the point of the
	# check is that the AABB covers them, not that float32 agrees about the boundary.
	for corner: Vector3 in _swept_corners(quad, reach):
		if not aabb.grow(0.0001).has_point(corner):
			_fail("AABB %s does not hold swept corner %s" % [aabb, corner])
			break

	billboard.queue_free()


## Where the character's bottom-center lands in the billboard's own space, taken from the
## generated quad: its frame corner plus the body's offset inside the frame.
func _body_anchor(billboard: Billboard, case: Dictionary) -> Vector2:
	var quad: QuadMesh = billboard.mesh
	var size: Vector2i = case["size"]
	var body: Rect2i = case["body"]
	if not body.has_area():
		body = Rect2i(Vector2i.ZERO, size)
	var per_px: float = IsoMetrics.CELL / float(IsoMetrics.TILE_PX)
	var left: float = quad.center_offset.x - quad.size.x * 0.5
	var bottom: float = quad.center_offset.y - quad.size.y * 0.5
	return Vector2(
		left + (body.position.x + body.size.x * 0.5) * per_px,
		bottom + (size.y - body.end.y) * per_px,
	)


## The quad's corners at the two yaws that reach furthest: along X and along Z.
func _swept_corners(quad: QuadMesh, reach: float) -> Array[Vector3]:
	var low: float = quad.center_offset.y - quad.size.y * 0.5
	var high: float = quad.center_offset.y + quad.size.y * 0.5
	var corners: Array[Vector3] = []
	for y: float in [low, high]:
		for extent: float in [-reach, reach]:
			corners.append(Vector3(extent, y, 0.0))
			corners.append(Vector3(0.0, y, extent))
	return corners
