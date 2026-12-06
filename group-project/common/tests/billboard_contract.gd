## Checks that a `Billboard` stands its character on his cell, whatever padding the sheet
## wraps him in, and that it steps a `SpriteFrames` at the resource's own timing. The archer is a 32x32 character on a 64x64 frame with 17 empty rows under
## his feet, so a quad built from the frame alone puts him half a cell in the air and, for
## art that is not centered in its frame, half a cell sideways as well.
##
## Also the two things combat needs of the animation (#75): a one-shot says when it has
## finished instead of being polled, and two sprites sharing one `SpriteFrames` start their
## loop at different points, taken from their cells so the same scene draws the same frames
## every run.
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
	_check_idle_durations()
	_check_cell_phase()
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

	var finished: Array[StringName] = []
	billboard.animation_finished.connect(
		func(anim: StringName) -> void: finished.append(anim)
	)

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

	# A loop has no end, so nothing has finished yet.
	if not finished.is_empty():
		_fail("a looping idle reported animation_finished%s" % [finished])

	# A one-shot holds its last frame instead of wrapping, and says so once rather than
	# leaving combat to poll the frame number (#75).
	billboard.animation = &"attack_down"
	var count: int = billboard.frames.get_frame_count(&"attack_down")
	for step: int in 600:
		billboard._advance(tick)
	if billboard._frame != count - 1:
		_fail("finished attack rests on frame %d, want %d" % [billboard._frame, count - 1])
	if finished.size() != 1 or finished[0] != &"attack_down":
		_fail("the finished attack reported %s, want one animation_finished(attack_down)"
				% [finished])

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


## Every idle facing should breathe at the same cadence: `idle_up` has four frames where
## the other three have twelve, so its speed is a third of theirs for all four cycles to
## take 1.5 seconds (#84).
func _check_idle_durations() -> void:
	print("archer idle cycles share one duration across all four facings")
	var frames: SpriteFrames = load(ARCHER_FRAMES)
	var expected: float = _cycle_duration(frames, &"idle_down")
	if not is_equal_approx(expected, 1.5):
		_fail("idle_down cycle takes %.6fs, want 1.5s" % expected)
	for anim: StringName in [&"idle_down", &"idle_left", &"idle_right", &"idle_up"]:
		var actual: float = _cycle_duration(frames, anim)
		if not is_equal_approx(actual, expected):
			_fail("%s cycle takes %.6fs, want %.6fs (matching idle_down)"
					% [anim, actual, expected])


## Cycle duration in seconds for `anim` in `frames`, dividing summed frame weights by speed.
func _cycle_duration(frames: SpriteFrames, anim: StringName) -> float:
	if frames == null or not frames.has_animation(anim):
		_fail("missing animation %s in %s" % [anim, ARCHER_FRAMES])
		return 0.0
	var speed: float = frames.get_animation_speed(anim)
	if speed <= 0.0:
		_fail("%s has non-positive speed %.6f" % [anim, speed])
		return 0.0
	var total_weight: float = 0.0
	for index: int in frames.get_frame_count(anim):
		total_weight += frames.get_frame_duration(anim, index)
	return total_weight / speed


## `world.tscn`'s three archers share one `SpriteFrames` and used to start on frame 0
## together, which read as one animation played three times rather than three characters
## breathing (#75). The offset is a hash of the cell and not a random draw, which is what
## lets this assert exact frames at all: the same cell is the same frame every run.
func _check_cell_phase() -> void:
	print("billboards on different cells idle out of step, reproducibly")
	# The three cells `world.tscn` puts Hero, Follower and Enemy on.
	var hero := _idling_on(Vector2i(10, 7))
	var follower := _idling_on(Vector2i(7, 9))
	var enemy := _idling_on(Vector2i(14, 4))
	var frames_seen: Array[int] = [hero._frame, follower._frame, enemy._frame]
	print("  cells (10, 7), (7, 9) and (14, 4) start on frames %s of the 12-frame idle" % [frames_seen])
	for frame: int in frames_seen:
		if frames_seen.count(frame) > 1:
			_fail("the three world cells start on frames %s -- at least two are in lockstep"
					% [frames_seen])
			break

	var hero_again := _idling_on(Vector2i(10, 7))
	if hero_again._frame != hero._frame:
		_fail("cell (10, 7) started on frame %d and then on %d, so the phase is not reproducible"
				% [hero._frame, hero_again._frame])

	var unphased := _idling_on(Vector2i(10, 7), false)
	if unphased._frame != 0:
		_fail("phase_from_cell off started on frame %d, want 0" % unphased._frame)

	# A one-shot takes no phase: an attack that began halfway through would miss its own
	# wind-up, and a death would start mid-fall.
	var attacker := _idling_on(Vector2i(10, 7))
	attacker.animation = &"attack_down"
	if attacker._frame != 0:
		_fail("an attack on cell (10, 7) started on frame %d, want its first" % attacker._frame)

	for billboard: Billboard in [hero, follower, enemy, hero_again, unphased, attacker]:
		billboard.queue_free()


## An archer idling on `cell`, in the tree, with its phase already dealt. The cell is set
## before the billboard is added, because the phase is read when the animation starts and
## `_ready()` is the first moment a sprite placed in a scene has its real cell.
func _idling_on(cell: Vector2i, phased: bool = true) -> Billboard:
	var billboard := Billboard.new()
	billboard.phase_from_cell = phased
	billboard.size_px = Vector2i(64, 64)
	billboard.body_px = Rect2i(16, 15, 32, 32)
	billboard.frames = load(ARCHER_FRAMES)
	billboard.animation = &"idle_down"
	billboard.cell = cell
	add_child(billboard)
	return billboard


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
