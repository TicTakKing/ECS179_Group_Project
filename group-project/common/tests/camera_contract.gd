## Checks the camera contract (board item #17) against a real rendered frame: one cell
## and one one-cell sprite must both measure exactly `IsoMetrics.TILE_PX` artwork
## pixels, with the whole grid landing on the artwork pixel grid.
##
## It also checks the parts of the rig that do not need a frame at all: the 90-degree step
## rotation, the level-bounds clamp (both #77) and the riser walls the frame measures.
##
## Run it from the project root:
##     godot --path . common/tests/camera_contract.tscn
## It prints the measurements, saves the frame to `user://camera_contract.png` and
## exits non-zero if anything is off. Under `--headless` no window exists to render
## into, so everything but the frame readback still runs and the readback is skipped
## loudly (#67).
extends Node

const OUT_PATH := "user://camera_contract.png"
## Sample offset (in artwork px) from a tile border pixel into its tile's interior:
## wider than a shared 2px seam, well inside a 32px cell.
const BORDER_STEP_ARTWORK_PX: float = 4.0
const BORDER_CONTRAST_RATIO: float = 1.15
const BORDER_CONTRAST_MIN: float = 0.05
## A yaw tween that never lands would otherwise hang the run forever.
const PATIENCE_SEC: float = 3.0

var _failures: int = 0


func _ready() -> void:
	var world: Node = load("res://levels/world.tscn").instantiate()
	# The shipped tileset is flat stone with no cell border, which the pitch check below
	# has nothing to measure against. Swap in the generated art, which exists for exactly
	# this. Set before the node enters the tree, so its own `_ready` picks it up.
	var grid: GridRenderer = world.get_node("GridRenderer")
	grid.measurable_art = true
	# Same reason for the sprites: the archer carries no corner marks and sits inside a
	# padded 64px frame, so `_check_sprites` has nothing to measure off him.
	_use_measurable_art(world)
	add_child(world)
	await get_tree().process_frame

	_check_camera(world)
	_check_riser_faces()
	# These two leave the rig as they found it -- yaw back on step 0, zoom back at 1.0, focus
	# back on the grid centre -- because the frame measurements below are taken through it.
	await _check_yaw(world)
	await _check_bounds(world)

	if DisplayServer.get_name() == "headless":
		print("rendered frame: SKIPPED (headless display cannot draw into a viewport)")
	else:
		await _check_the_frame()

	print("camera contract: ", "FAILED" if _failures > 0 else "ok")
	get_tree().quit(1 if _failures > 0 else 0)


func _check_the_frame() -> void:
	# Two full frames, so the world is built and drawn before the buffer is read back.
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var frame: Dictionary = _capture_frame()
	if frame.is_empty():
		return
	var image: Image = frame["image"]
	var scale: float = frame["scale"]
	print("viewport %dx%d, %.1f device px per artwork px" % [image.get_width(), image.get_height(), scale])

	_check_sprites(image, scale)
	_check_tiles(image, scale)
	_check_risers(image, scale)

	image.save_png(OUT_PATH)
	print("frame saved to ", ProjectSettings.globalize_path(OUT_PATH))


## Verifies the rig configures its Camera3D from `IsoMetrics` rather than editor defaults.
## Runs both headless and windowed so `--headless` still catches rig regressions.
func _check_camera(world: Node) -> void:
	print("camera rig")
	var camera := world.get_node_or_null(^"CameraRig/Camera3D") as Camera3D
	if camera == null:
		_failures += 1
		printerr("  FAIL CameraRig/Camera3D missing")
		return
	_expect("projection (orthogonal)", camera.projection, Camera3D.PROJECTION_ORTHOGONAL, "enum")
	_expect("keep_aspect (keep width)", camera.keep_aspect, Camera3D.KEEP_WIDTH, "enum")
	_expect("ortho width", camera.size, IsoMetrics.ORTHO_WIDTH, "world units")
	_expect("pitch", -rad_to_deg(camera.rotation.x), IsoMetrics.PITCH_DEG, "deg")


## Reads back the rendered viewport image and checks that its aspect matches `IsoMetrics.VIEW_PX`.
func _capture_frame() -> Dictionary:
	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		_failures += 1
		printerr("  FAIL rendered frame: viewport returned an empty image")
		return {}
	var scale_x: float = image.get_width() / float(IsoMetrics.VIEW_PX.x)
	var scale_y: float = image.get_height() / float(IsoMetrics.VIEW_PX.y)
	if scale_x <= 0.0 or not is_equal_approx(scale_x, scale_y):
		_failures += 1
		printerr("  FAIL viewport aspect %dx%d does not match %dx%d" % [
			image.get_width(), image.get_height(), IsoMetrics.VIEW_PX.x, IsoMetrics.VIEW_PX.y,
		])
		return {}
	return {"image": image, "scale": scale_x}


func _expect(label: String, got: float, want: float, unit: String = "artwork px") -> void:
	var ok: bool = absf(got - want) < 0.01
	if not ok:
		_failures += 1
	print("  %s %s: %.2f %s (want %.2f)" % ["ok  " if ok else "FAIL", label, got, unit, want])


func _expect_true(label: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", label])


## The riser bullet on #77 asks for walls on all four cell edges, which `GridRenderer` has
## built since it started looping `GridModel.SIDES`. This is the check that says so, rather
## than the change the issue body asks for: one raised cell in open ground has to come out as
## a closed box, or the three 90-degree views the rig now has look straight through it.
##
## Measured off the mesh and not the screenshot, because only one of the four walls faces the
## camera at any one yaw and the other three cannot be photographed without turning it.
func _check_riser_faces() -> void:
	print("riser faces")
	var grid := GridModel.new(Rect2i(0, 0, 3, 3), TileType.Id.FLOOR)
	grid.set_terrain(Vector2i(1, 1), TileType.Id.WALL)
	var mesh := GridRenderer.build_mesh(grid)
	if mesh == null or mesh.get_surface_count() == 0:
		_failures += 1
		printerr("  FAIL a raised cell in open ground drew nothing at all")
		return
	var normals: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	var walls: Dictionary[Vector2i, int] = {}
	for normal: Vector3 in normals:
		# Rounded rather than compared: `ArrayMesh` stores normals octahedron-compressed, so
		# the axis vector `_add_wall` set comes back a ten-thousandth off true and a straight
		# `is_zero_approx` on the vertical component throws away real walls.
		var axis := Vector3i(roundi(normal.x), roundi(normal.y), roundi(normal.z))
		if axis.y == 0:
			var side := Vector2i(axis.x, axis.z)
			walls[side] = walls.get(side, 0) + 1
	for side: Vector2i in GridModel.SIDES:
		_expect_true("a wall facing %v" % side, walls.has(side))
	_expect("walled edges", walls.size(), GridModel.SIDES.size(), "edges")


## 90-degree step rotation (#77): the pivot, the lock, and where `screen_right` ends up.
func _check_yaw(world: Node) -> void:
	print("camera yaw")
	var rig := world.get_node_or_null(^"CameraRig") as CameraRig
	var camera := world.get_node_or_null(^"CameraRig/Camera3D") as Camera3D
	if rig == null or camera == null:
		_failures += 1
		printerr("  FAIL no rig to turn")
		return
	var input := InputController.new()
	add_child(input)
	rig.bind_input(input)
	# The rig acts on a rotate intent only while it owns the live camera, so a hidden rig
	# cannot turn or take the lock. Everything below goes through that gate.
	_expect_true("the world's camera is the live one", camera.current)

	var focus_before: Vector3 = rig.focus
	var position_before: Vector3 = rig.position
	input.camera_rotate_requested.emit(1)
	_expect_true("camera_rotate_requested starts a turn", rig.is_rotating())
	_expect_true(
		"which holds world input off under a named lock",
		input.is_locked() and input.active_locks().has(CameraRig.LOCK_ROTATE)
	)
	_expect("the destination step is committed at once", rig.yaw_steps, 1, "steps")
	input.camera_rotate_requested.emit(1)
	_expect("a second request mid-turn is dropped, not queued", rig.yaw_steps, 1, "steps")
	_expect_true("the pivot stays put while the view swings", rig.position.is_equal_approx(position_before))
	_expect_true(
		"the span the view covers swaps axes at a quarter turn",
		rig.visible_size().is_equal_approx(Vector2(IsoMetrics.ORTHO_HEIGHT, IsoMetrics.ORTHO_WIDTH))
	)
	_expect_true("the turn lands", await _await_landing(rig))
	_expect_true("and hands the lock back", not input.is_locked())
	_expect("yaw lands exactly on the step", rad_to_deg(rig.rotation.y), CameraRig.YAW_STEP_DEG, "deg")
	await get_tree().process_frame
	_expect_true(
		"screen_right swings round to world -Z",
		CameraRig.screen_right.is_equal_approx(Vector3.FORWARD)
	)

	# Round the other three steps. The pixel snap is the thing to watch: it is only exact
	# because every step puts world X and world Z back on a screen axis (see `camera_rig.gd`).
	for step: int in [2, 3, 0]:
		rig.rotate_steps(1)
		_expect_true("the turn to step %d lands" % step, await _await_landing(rig))
		_expect("step", rig.yaw_steps, step, "steps")
		_expect_true(
			"the view is still on whole artwork pixels at step %d" % step,
			_is_pixel_aligned(rig.position)
		)
	_expect_true("a full lap leaves the focus where it started", rig.focus.is_equal_approx(focus_before))
	_expect("and the rig back on zero yaw", rad_to_deg(rig.rotation.y), 0.0, "deg")

	# Negative rotation wraps cleanly from 0 -> 3.
	rig.rotate_steps(-1)
	_expect_true("rotate_steps(-1) starts a turn", rig.is_rotating())
	_expect("rotate_steps(-1) wraps step 0 to 3", rig.yaw_steps, 3, "steps")
	_expect_true("the negative turn lands", await _await_landing(rig))
	_expect_true("and hands the lock back after negative turn", not input.is_locked())
	_expect("negative turn lands on 270 deg", rad_to_deg(rig.rotation.y), CameraRig.YAW_STEP_DEG * 3.0, "deg")
	await get_tree().process_frame
	_expect_true(
		"screen_right swings round to world +Z at step 3",
		CameraRig.screen_right.is_equal_approx(Vector3.BACK)
	)

	# Mid-turn snap via yaw_steps assignment (both a different step and the destination step
	# itself) aborts the tween, releases LOCK_ROTATE, and updates screen_right immediately.
	rig.rotate_steps(1)
	_expect_true("mid-turn snap test: turn to 0 starts", rig.is_rotating() and input.is_locked())
	rig.yaw_steps = 2
	_expect_true("snapping to a different step ends the turn", not rig.is_rotating())
	_expect_true("and releases LOCK_ROTATE", not input.is_locked())
	_expect("snapping lands at step 2", rig.yaw_steps, 2, "steps")
	_expect("rotation snaps to 180 deg", rad_to_deg(rig.rotation.y), CameraRig.YAW_STEP_DEG * 2.0, "deg")
	_expect_true(
		"and updates screen_right immediately on snap",
		CameraRig.screen_right.is_equal_approx(Vector3.LEFT)
	)

	rig.rotate_steps(1)
	_expect_true(
		"mid-turn snap to destination: turn to 3 starts",
		rig.is_rotating() and rig.yaw_steps == 3 and input.is_locked()
	)
	rig.yaw_steps = 3
	_expect_true("assigning the destination step mid-turn ends the turn", not rig.is_rotating())
	_expect_true("and releases LOCK_ROTATE on destination snap", not input.is_locked())
	_expect("rotation snaps to 270 deg on destination snap", rad_to_deg(rig.rotation.y), CameraRig.YAW_STEP_DEG * 3.0, "deg")
	_expect_true(
		"and updates screen_right immediately on destination snap",
		CameraRig.screen_right.is_equal_approx(Vector3.BACK)
	)

	# Disabling process_mode (as Main does on state switch) triggers NOTIFICATION_PAUSED,
	# aborting a mid-turn rotation and releasing LOCK_ROTATE cleanly.
	rig.yaw_steps = 0
	rig.rotate_steps(1)
	_expect_true("pause-abort test: turn to 1 starts", rig.is_rotating() and input.is_locked())
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	_expect_true("NOTIFICATION_PAUSED aborts the turn", not rig.is_rotating())
	_expect_true("and releases LOCK_ROTATE", not input.is_locked())
	_expect("rotation snaps to 90 deg on pause abort", rad_to_deg(rig.rotation.y), CameraRig.YAW_STEP_DEG, "deg")
	_expect_true(
		"and updates screen_right immediately on pause abort",
		CameraRig.screen_right.is_equal_approx(Vector3.FORWARD)
	)
	rig.process_mode = Node.PROCESS_MODE_INHERIT
	rig.yaw_steps = 0

	# The mutation: a rig taken out of the tree mid-turn never reaches its tween callback, and
	# a lock it kept would kill world input for the rest of the session. Also verify a
	# non-current rig cannot overwrite CameraRig.screen_right.
	var spare := CameraRig.new()
	var spare_camera := Camera3D.new()
	spare_camera.name = "Camera3D"
	spare.add_child(spare_camera)
	add_child(spare)
	spare.bind_input(input)
	spare.rotate_steps(1)
	_expect_true("a turn on a second rig takes the lock", input.is_locked())
	_expect_true(
		"a non-current rig does not overwrite screen_right",
		CameraRig.screen_right.is_equal_approx(Vector3.RIGHT)
	)
	remove_child(spare)
	_expect_true("and gives it back when the rig leaves mid-turn", not input.is_locked())
	_expect_true(
		"and leaving the tree does not overwrite screen_right either",
		CameraRig.screen_right.is_equal_approx(Vector3.RIGHT)
	)
	spare.free()
	input.free()


## The pan clamp (#77): the view stays over the level rather than running off the end of it.
func _check_bounds(world: Node) -> void:
	print("camera bounds")
	var rig := world.get_node_or_null(^"CameraRig") as CameraRig
	var tiles := world.get_node_or_null(^"TileController") as TileController
	if rig == null or tiles == null or tiles.model == null:
		_failures += 1
		printerr("  FAIL no rig or no grid to bound it with")
		return
	var level: Rect2i = tiles.model.rect
	_expect_true("the rig learns its bounds off grid_ready", rig.bounds == level)

	# The placeholder level is exactly one screenful, so at 1x there is no legal position
	# other than its centre, on either axis.
	var middle := Vector3(
		(level.position.x + level.size.x * 0.5) * IsoMetrics.CELL,
		0.0,
		(level.position.y + level.size.y * 0.5) * IsoMetrics.CELL,
	)
	rig.focus = Vector3(-50.0, 0.0, -50.0)
	_expect_true("a view wider than the level centres on it", rig.focus.is_equal_approx(middle))

	rig.zoom = 2.0
	var half := rig.visible_size() * 0.5
	rig.focus = Vector3(-50.0, 0.0, -50.0)
	_expect_true(
		"zoomed in, panning past the near edge stops on it",
		rig.focus.is_equal_approx(Vector3(half.x, 0.0, half.y))
	)
	rig.focus = Vector3(500.0, 0.0, 500.0)
	_expect_true(
		"and past the far edge stops on that",
		rig.focus.is_equal_approx(Vector3(
			float(level.end.x) * IsoMetrics.CELL - half.x,
			0.0,
			float(level.end.y) * IsoMetrics.CELL - half.y,
		))
	)

	# A damped pan has to settle, not creep at the clamp forever: `CombatView` reads
	# `is_panning()` and would never see it go false.
	rig.focus = middle
	rig.pan_to(Vector3(-50.0, 0.0, -50.0))
	var deadline := Time.get_ticks_msec() + roundi(PATIENCE_SEC * 1000.0)
	while rig.is_panning() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_expect_true("a pan past the edge settles on it rather than panning forever", not rig.is_panning())
	_expect_true(
		"on the edge itself",
		rig.focus.is_equal_approx(Vector3(half.x, 0.0, half.y))
	)

	# The mutation: with no bounds the same request is honoured, so the checks above are the
	# clamp doing the work and not the follow code refusing to move.
	rig.bounds = Rect2i()
	rig.focus = Vector3(-50.0, 0.0, -50.0)
	_expect_true("with no bounds the same pan is honoured", rig.focus.is_equal_approx(Vector3(-50.0, 0.0, -50.0)))

	rig.bounds = level
	_expect_true(
		"re-applying bounds at 2x pulls focus onto the near corner",
		rig.focus.is_equal_approx(Vector3(half.x, 0.0, half.y))
	)
	rig.zoom = 1.0
	_expect_true(
		"zooming back out to 1x reclamps focus to the level centre directly",
		rig.focus.is_equal_approx(middle)
	)


## Whether every axis of `world_pos` lands on a whole artwork pixel at 1x.
static func _is_pixel_aligned(world_pos: Vector3) -> bool:
	for axis: float in [world_pos.x, world_pos.y, world_pos.z]:
		var px: float = axis * IsoMetrics.PX_PER_UNIT
		if absf(px - roundf(px)) > 0.001:
			return false
	return true


func _await_landing(rig: CameraRig) -> bool:
	var deadline := Time.get_ticks_msec() + roundi(PATIENCE_SEC * 1000.0)
	while rig.is_rotating() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return not rig.is_rotating()


## Magenta corner marks bound each placeholder sprite's artwork cell.
func _check_sprites(image: Image, scale: float) -> void:
	print("sprite bounds")
	var clusters: Array[Rect2i] = _mark_clusters(image, scale)
	# Without this the check passes vacuously when nothing renders at all.
	_expect("sprites on screen", clusters.size(), _count_billboards(self), "sprites")
	for bounds: Rect2i in clusters:
		_expect("width", (bounds.size.x + 1) / scale, IsoMetrics.TILE_PX)
		_expect("height", (bounds.size.y + 1) / scale, IsoMetrics.TILE_PX)


## Tile borders are one artwork pixel of a lighter colour at every cell edge.
func _check_tiles(image: Image, scale: float) -> void:
	print("tile pitch")
	var columns: Array[int] = _borders_along(image, roundi(2.5 * IsoMetrics.TILE_PX * scale), true, scale)
	var rows: Array[int] = _borders_along(image, roundi(1.5 * IsoMetrics.TILE_PX * scale), false, scale)
	_expect("horizontal", _pitch(columns, scale), IsoMetrics.TILE_PX)
	_expect("vertical", _pitch(rows, scale), IsoMetrics.TILE_PX)
	# A full screenful of cells, with none left over.
	_expect("cells across", columns.size() - 1, IsoMetrics.VIEW_TILES.x, "cells")
	_expect("cells down", rows.size() - 1, IsoMetrics.VIEW_TILES.y, "cells")


## Spacing between tile borders, ignoring the first gap: the tile at the screen edge has
## no neighbour, so its shared border is half as wide and its gap reads one pixel short.
func _pitch(borders: Array[int], scale: float) -> float:
	if borders.size() < 3:
		return 0.0
	return (borders[borders.size() - 1] - borders[1]) / float(borders.size() - 2) / scale


## Finds tile border runs along one scanline by comparing each pixel's luminance against
## the nearby tile interiors on either side. Relative contrast avoids both hardcoded green
## thresholds and lighting-dependent cutoffs, so darker checkerboard variants at the
## screen edge are still detected where they have no lighter neighbour.
func _borders_along(image: Image, fixed: int, horizontal: bool, scale: float) -> Array[int]:
	var length: int = image.get_width() if horizontal else image.get_height()
	var step: int = maxi(3, roundi(BORDER_STEP_ARTWORK_PX * scale))
	var lums := PackedFloat32Array()
	lums.resize(length)
	for i: int in length:
		var p: Vector2i = Vector2i(i, fixed) if horizontal else Vector2i(fixed, i)
		lums[i] = image.get_pixel(p.x, p.y).get_luminance()

	var found: Array[int] = []
	var previous := false
	for i: int in length:
		var ref: float
		if i < step:
			ref = lums[i + step]
		elif i + step >= length:
			ref = lums[i - step]
		else:
			ref = maxf(lums[i - step], lums[i + step])
		var cur: float = lums[i]
		var is_border: bool = cur > ref * BORDER_CONTRAST_RATIO and (cur - ref) > BORDER_CONTRAST_MIN
		if is_border and not previous:
			found.append(i)
		previous = is_border
	return found


## Riser walls are one cell tall, so a raised tile's artwork is exactly 2x1: a 32px
## top face with a 32px wall under it.
func _check_risers(image: Image, scale: float) -> void:
	print("riser wall")
	var column: int = roundi(13.5 * IsoMetrics.TILE_PX * scale)
	var longest: int = 0
	var run: int = 0
	for y: int in image.get_height():
		var c: Color = image.get_pixel(column, y)
		# The wall is the floor stone in shadow: darker than any top face.
		if c.g < 0.25 and c.r < 0.15 and c.b < 0.2:
			run += 1
			longest = maxi(longest, run)
		else:
			run = 0
	_expect("height", longest / scale, IsoMetrics.TILE_PX)


## Puts every billboard under `node` back on `FakeArt`'s one-cell marked character.
func _use_measurable_art(node: Node) -> void:
	if node is Billboard:
		(node as Billboard).use_measurable_art()
	for child: Node in node.get_children():
		_use_measurable_art(child)


func _count_billboards(node: Node) -> int:
	var total: int = 1 if node is Billboard else 0
	for child: Node in node.get_children():
		total += _count_billboards(child)
	return total


func _mark_clusters(image: Image, scale: float) -> Array[Rect2i]:
	var clusters: Array[Rect2i] = []
	for y: int in image.get_height():
		for x: int in image.get_width():
			var c: Color = image.get_pixel(x, y)
			if not (c.r > 0.9 and c.g < 0.2 and c.b > 0.9):
				continue
			var point := Vector2i(x, y)
			var merged := false
			for i: int in clusters.size():
				if clusters[i].grow(roundi(IsoMetrics.TILE_PX * 2 * scale)).has_point(point):
					clusters[i] = clusters[i].expand(point)
					merged = true
					break
			if not merged:
				clusters.append(Rect2i(point, Vector2i.ZERO))
	return clusters
