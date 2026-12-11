## Checks the camera contract (board item #17) against a real rendered frame: one cell
## and one one-cell sprite must both measure exactly `IsoMetrics.TILE_PX` artwork
## pixels, with the whole grid landing on the artwork pixel grid.
##
## The tile measurements are taken off a probe pattern punched into the level -- alternate
## cells cleared to `TileType.Id.VOID`, and one lone raised cell -- so what gets measured is
## floor against the flat background colour. Nothing reads a shade out of the tileset, which
## is what used to tie the measurement to `FakeArt`'s green placeholder floor and to a
## lighting setup dark enough for a riser to be the only near-black thing on screen (#26).
##
## It also checks the parts of the rig that do not need a frame at all: the 90-degree step
## rotation, the level-bounds clamp (both #77), the riser walls the frame measures, and the
## scan arithmetic itself, on a line of pixels built by hand.
##
## Run it from the project root:
##     godot --path . common/tests/camera_contract.tscn
## It prints the measurements, saves both frames under `user://` and exits non-zero if
## anything is off. Under `--headless` no window exists to render into, so everything but
## the frame readback still runs and the readback is skipped loudly (#67).
extends Node

const OUT_PATH := "user://camera_contract.png"
const PROBE_PATH := "user://camera_contract_probe.png"

## How far a pixel may sit from the background colour and still count as background.
##
## The colour itself is sampled off a punched-out cell rather than read from the
## `Environment`, because the two are not the same number: once fog is enabled the flat
## `background_mode` colour is drawn by a sky pass that exposes and tonemaps it like
## everything else. What the scan needs is that it is *uniform*, which it is -- nothing
## lights it, and `fog_sky_affect` is 0 -- so the slack here is only for a driver that
## rounds the sRGB write.
const BACKGROUND_TOLERANCE: float = 0.02
## Luminance the floor has to clear the background by before a scan is believed. The lit
## floor clears it by an order of magnitude; a frame that drew nothing clears it by nothing,
## so a vacuous pass reads as a failure instead.
const PROBE_CONTRAST_MIN: float = 0.01
## The grid row and column the probe pattern punches alternate cells out of. Both are clear
## of `TileController.PLACEHOLDER_WALLS`, so nothing stands up to cast or occlude along
## them, and they punch opposite parities so neither puts a hole in the other's floor.
const PROBE_ROW: int = 2
const PROBE_COLUMN: int = 1
## One raised cell left standing in a patch cleared around it. On screen that island is
## exactly 2x1 cells -- a top face with a riser wall under it -- and it is the only thing in
## its screen column between the top and bottom of the patch.
const RISER_CELL := Vector2i(14, 11)
const RISER_PATCH := Rect2i(12, 8, 5, 6)
## A yaw tween that never lands would otherwise hang the run forever.
const PATIENCE_SEC: float = 3.0

var _failures: int = 0


func _ready() -> void:
	var world: Node = load("res://levels/world.tscn").instantiate()
	# The frame probe is authored against the fixed placeholder floor.
	world.get_node(^"DungeonLoader").free()
	# The sprites do need measurable art: the archer carries no corner marks and sits inside
	# a padded 64px frame, so `_check_sprites` has nothing to measure off him. The floor does
	# not any more -- `_punch_probe_pattern` measures the shipped tileset as it ships.
	_use_measurable_art(world)
	add_child(world)
	await get_tree().process_frame

	_check_camera(world)
	_check_riser_faces()
	_check_the_scan()
	# These two leave the rig as they found it -- yaw back on step 0, zoom back at 1.0, focus
	# back on the grid centre -- because the frame measurements below are taken through it.
	await _check_yaw(world)
	await _check_exploration_projection(world)
	await _check_facing_follows_yaw(world)
	await _check_bounds(world)
	_check_party_anchor(world)
	_check_combat_anchor()
	_check_follow_and_snap()
	await _check_expanded_viewport()

	if DisplayServer.get_name() == "headless":
		print("rendered frame: SKIPPED (headless display cannot draw into a viewport)")
	else:
		await _check_the_frame(world)

	print("camera contract: ", "FAILED" if _failures > 0 else "ok")
	get_tree().quit(1 if _failures > 0 else 0)


## Two frames: the scene as it ships, for the sprite bounds, and then the probe pattern, for
## the tile pitch and the riser. They cannot be one frame, because the pattern that makes the
## floor measurable is holes in the floor.
func _check_the_frame(world: Node) -> void:
	await _settle()
	var frame: Dictionary = _capture_frame()
	if frame.is_empty():
		return
	var image: Image = frame["image"]
	var scale: float = frame["scale"]
	print("viewport %dx%d, %.1f device px per artwork px" % [image.get_width(), image.get_height(), scale])
	_check_sprites(image, scale)
	image.save_png(OUT_PATH)
	print("frame saved to ", ProjectSettings.globalize_path(OUT_PATH))

	var tiles := world.get_node_or_null(^"TileController") as TileController
	if tiles == null or tiles.model == null:
		_failures += 1
		printerr("  FAIL no grid to punch the probe pattern into")
		return
	# A sprite standing over a probe row is a second thing in the scanline, and the probe
	# cares only about floor against background.
	var characters := world.get_node_or_null(^"Characters") as Node3D
	if characters != null:
		characters.visible = false
	_punch_probe_pattern(tiles.model)
	await _settle()

	var probe: Dictionary = _capture_frame()
	if probe.is_empty():
		return
	var probe_image: Image = probe["image"]
	var background: Color = _sample_cell(probe_image, probe["scale"], Vector2i(PROBE_COLUMN, PROBE_ROW + 1))
	_check_tiles(probe_image, probe["scale"], background)
	_check_risers(probe_image, probe["scale"], background)
	probe_image.save_png(PROBE_PATH)
	print("probe frame saved to ", ProjectSettings.globalize_path(PROBE_PATH))


## Long enough for a deferred mesh rebuild to run and be drawn before the buffer is read.
func _settle() -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


## Clears the level down to what the measurements need: alternate cells along one row and one
## column punched out to void, and one raised cell alone in a cleared patch.
##
## Holes are the measurement. A punched cell is not drawn and nothing stands behind it, so it
## renders as the environment's flat background colour, and a cell edge is where that colour
## starts or stops. Which tile the floor is painted with, how brightly it is lit and whether
## it is in shadow all stop mattering -- the old scan needed a 1px lighter border on every
## cell, which is why it needed `FakeArt`'s generated floor swapped in for the real one.
func _punch_probe_pattern(grid: GridModel) -> void:
	for x: int in range(grid.rect.position.x, grid.rect.end.x, 2):
		grid.set_terrain(Vector2i(x, PROBE_ROW), TileType.Id.VOID)
	for z: int in range(grid.rect.position.y + 1, grid.rect.end.y, 2):
		grid.set_terrain(Vector2i(PROBE_COLUMN, z), TileType.Id.VOID)
	for z: int in range(RISER_PATCH.position.y, RISER_PATCH.end.y):
		for x: int in range(RISER_PATCH.position.x, RISER_PATCH.end.x):
			var cell := Vector2i(x, z)
			grid.set_terrain(cell, TileType.Id.WALL if cell == RISER_CELL else TileType.Id.VOID)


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


func _check_exploration_projection(world: Node) -> void:
	var rig := world.get_node(^"CameraRig") as CameraRig
	var camera := rig.get_node(^"Camera3D") as Camera3D
	var hero := world.get_node(^"Characters/Hero") as ExplorationCharacter
	var artwork := hero.get_node(^"Artwork") as AnimatedSprite2D
	var material := artwork.material as ShaderMaterial
	var tiles := world.get_node(^"TileController") as TileController
	var original_yaw := rig.yaw_steps
	var viewport_size := get_viewport().get_visible_rect().size
	for step in range(CameraRig.YAW_STEPS):
		rig.yaw_steps = step
		await get_tree().process_frame
		await get_tree().process_frame
		var expected := IsoMetrics.camera_to_screen(camera.unproject_position(hero.global_position), viewport_size)
		_expect_true("hero art stays pinned after quarter turn %d" % step,
			artwork.visible and artwork.position.is_equal_approx(expected.round()))
		var view_direction := camera.global_basis.z.normalized()
		var toward := Vector2i(roundi(view_direction.x), roundi(view_direction.z))
		var front_cell := hero.cell + toward
		var back_cell := hero.cell - toward
		var front_terrain := tiles.model.terrain_at(front_cell)
		var back_terrain := tiles.model.terrain_at(back_cell)
		tiles.model.set_terrain(front_cell, TileType.Id.WALL)
		tiles.model.set_terrain(back_cell, TileType.Id.WALL)
		await get_tree().process_frame
		await get_tree().process_frame
		var anchor: Vector3 = material.get_shader_parameter(&"anchor")
		var pixel_down: Vector3 = material.get_shader_parameter(&"pixel_down")
		var ray: Vector3 = material.get_shader_parameter(&"toward_camera")
		var walls: PackedVector3Array = material.get_shader_parameter(&"wall_cells")
		var wall_count: int = material.get_shader_parameter(&"wall_count")
		var front_wall := IsoMetrics.cell_to_world(front_cell, 1)
		var back_wall := IsoMetrics.cell_to_world(back_cell, 1)
		var sampled := walls.slice(0, wall_count)
		var lower_body := anchor - pixel_down * 4.0
		var upper_body := anchor - pixel_down * 24.0
		var front_box := AABB(front_wall - Vector3(0.5, 1.0, 0.5), Vector3.ONE)
		var back_box := AABB(back_wall - Vector3(0.5, 1.0, 0.5), Vector3.ONE)
		_expect_true("foreground wall masks only the covered sprite pixels at yaw %d" % step,
			sampled.has(front_wall)
			and front_box.intersects_ray(lower_body, ray) != null
			and front_box.intersects_ray(upper_body, ray) == null)
		_expect_true("background wall does not cover the sprite at yaw %d" % step,
			sampled.has(back_wall) and back_box.intersects_ray(lower_body, ray) == null)
		tiles.model.set_terrain(front_cell, front_terrain)
		tiles.model.set_terrain(back_cell, back_terrain)
	rig.yaw_steps = original_yaw


## A sheet's rows are drawn as seen on screen, so the row a character plays has to come
## from the camera, not from the grid direction alone (#203). At every quarter turn, a unit
## walking each grid direction must play the row for the way that walk points on screen,
## and a unit standing still must swap rows as the view turns under it. The expected row is
## read off the projection itself, two cell centres apart, so this does not lean on
## `IsoMetrics.screen_direction` to check `IsoMetrics.screen_direction`.
func _check_facing_follows_yaw(world: Node) -> void:
	print("facing follows the camera's yaw (#203)")
	var rig := world.get_node(^"CameraRig") as CameraRig
	var camera := rig.get_node(^"Camera3D") as Camera3D
	var original_yaw := rig.yaw_steps
	var cell := Vector2i(6, 6)
	# Real art: the world's own characters were swapped onto measurable placeholders.
	var walker := ExplorationCharacter.new()
	walker.art = ExplorationCharacter.Art.FIGHTER
	walker.cell = cell
	world.add_child(walker)
	var stander := ExplorationCharacter.new()
	stander.art = ExplorationCharacter.Art.ARCHER
	stander.cell = cell + Vector2i(2, 0)
	stander.animation = &"idle_down"
	world.add_child(stander)
	var fighter := (load("res://entities/visuals/hero_visuals.tscn") as PackedScene).instantiate() as CharacterVisuals
	world.add_child(fighter)
	fighter.position = IsoMetrics.cell_to_world(cell + Vector2i(-2, 0))
	fighter.face(Vector2i(0, 1))
	var walker_art := walker.get_node(^"Artwork") as AnimatedSprite2D
	var stander_art := stander.get_node(^"Artwork") as AnimatedSprite2D
	var downed_cell := cell + Vector2i(0, 2)
	var downed := (load("res://entities/visuals/hero_visuals.tscn") as PackedScene).instantiate() as CharacterVisuals
	world.add_child(downed)
	downed.position = IsoMetrics.cell_to_world(downed_cell)
	downed.face(Vector2i(0, 1))
	downed.play(&"death")
	var deadline := Time.get_ticks_msec() + 3000
	while downed.player.is_playing() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame

	for step in range(CameraRig.YAW_STEPS):
		rig.yaw_steps = step
		await get_tree().process_frame
		await get_tree().process_frame
		for direction: Vector2i in IsoMetrics.FACING_BY_DIRECTION:
			var row := _row_on_screen(camera, cell, direction)
			walker.animation = StringName("walk_%s" % IsoMetrics.FACING_BY_DIRECTION[direction])
			await get_tree().process_frame
			_expect_true("at yaw %d a walk toward %s plays walk_%s (played %s)"
					% [step, direction, row, walker_art.animation],
				walker_art.animation == StringName("walk_%s" % row))
		var standing_row := _row_on_screen(camera, stander.cell, Vector2i(0, 1))
		_expect_true("at yaw %d a unit standing toward +y shows idle_%s (shows %s)"
				% [step, standing_row, stander_art.animation],
			stander.animation == &"idle_down" and stander_art.animation == StringName("idle_%s" % standing_row))
		var fighter_row := _row_on_screen(camera, cell + Vector2i(-2, 0), Vector2i(0, 1))
		_expect_true("at yaw %d a combat fighter facing +y plays idle_%s (plays %s)"
				% [step, fighter_row, fighter.player.current_animation],
			fighter.facing == &"down"
				and fighter.player.current_animation == String(fighter.find(&"idle", fighter_row)))
		var downed_row := _row_on_screen(camera, downed_cell, Vector2i(0, 1))
		_expect_true("at yaw %d a downed fighter facing +y lies in death_%s (shows %s)"
				% [step, downed_row, downed.player.assigned_animation],
			downed.state == &"death"
				and downed.player.assigned_animation == String(downed.find(&"death", downed_row))
				and not downed.player.is_playing())

	rig.yaw_steps = original_yaw
	await get_tree().process_frame
	walker.queue_free()
	stander.queue_free()
	fighter.queue_free()
	downed.queue_free()


## The sheet row for a step from `cell` toward `direction`, read off where the two cell
## centres land on screen.
func _row_on_screen(camera: Camera3D, cell: Vector2i, direction: Vector2i) -> StringName:
	var from := camera.unproject_position(IsoMetrics.cell_to_world(cell))
	var to := camera.unproject_position(IsoMetrics.cell_to_world(cell + direction))
	var delta := to - from
	if absf(delta.x) >= absf(delta.y):
		return &"right" if delta.x > 0.0 else &"left"
	return &"down" if delta.y > 0.0 else &"up"


func _check_expanded_viewport() -> void:
	print("wide and tall camera views")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(960, 480)
	add_child(viewport)
	var rig := CameraRig.new()
	var camera := Camera3D.new()
	camera.name = &"Camera3D"
	rig.add_child(camera)
	viewport.add_child(rig)
	camera.make_current()
	await get_tree().process_frame

	for size: Vector2i in [Vector2i(960, 480), Vector2i(640, 800)]:
		viewport.size = size
		await get_tree().process_frame
		var span := Vector2(size) / IsoMetrics.PX_PER_UNIT
		rig.yaw_steps = 0
		_expect("the frustum width follows the resized viewport", camera.size, span.x, "world units")
		_expect_true("the frame expands along the extra viewport area", rig.visible_size().is_equal_approx(span))

		var cell := Vector2i(0, 0)
		var hero := Node3D.new()
		hero.position = IsoMetrics.cell_to_world(cell)
		viewport.add_child(hero)
		rig.bounds = Rect2i(0, 0, 48, 48)
		rig.follow(hero, true)
		rig.rotate_steps(1)
		_expect_true("the frustum extent swaps with the destination yaw",
				rig.visible_size().is_equal_approx(Vector2(span.y, span.x)))
		_expect_true("the turning coverage includes the diagonal of the viewport",
				rig.swept_tiles().x >= ceili(span.length()))
		var view := Rect2(Vector2.ZERO, Vector2(size))
		var kept_sprite_in_view := true
		var patience := get_tree().create_timer(PATIENCE_SEC)
		while rig.is_rotating() and patience.time_left > 0.0:
			await get_tree().process_frame
			var top := camera.unproject_position(hero.global_position + Vector3.UP * 0.75)
			kept_sprite_in_view = kept_sprite_in_view and view.has_point(
					IsoMetrics.camera_to_screen(top, view.size))
		_expect_true("the turn lands on the resized viewport", not rig.is_rotating())
		_expect_true("the followed sprite stays visible through the turn", kept_sprite_in_view)
		await get_tree().process_frame

		var surface := view.size
		var screen := IsoMetrics.camera_to_screen(camera.unproject_position(hero.global_position), surface)
		_expect_true("the corner cell stays visible after rotation", Rect2(Vector2.ZERO, surface).has_point(screen))
		var ray := IsoMetrics.screen_to_camera(screen, surface)
		var ground: Variant = Plane(Vector3.UP, 0).intersects_ray(
				camera.project_ray_origin(ray), camera.project_ray_normal(ray))
		_expect_true("a visible corner cell still resolves to its grid cell",
				ground is Vector3 and IsoMetrics.world_to_cell(ground) == cell)
		rig.clear_follow()
		hero.queue_free()

	viewport.queue_free()


## Checks the complete rendered viewport, then extracts the centered artwork-sized
## region where the fixed probe floor is drawn for the pitch and phase measurements.
func _capture_frame() -> Dictionary:
	var viewport := get_viewport()
	var image: Image = viewport.get_texture().get_image()
	if image == null or image.is_empty():
		_failures += 1
		printerr("  FAIL rendered frame: viewport returned an empty image")
		return {}
	var logical_size := viewport.get_visible_rect().size
	if logical_size.x <= 0.0 or logical_size.y <= 0.0:
		_failures += 1
		printerr("  FAIL rendered frame: viewport has no logical area")
		return {}
	var scale: float = image.get_width() / logical_size.x
	if scale <= 0.0 or absf(image.get_height() - logical_size.y * scale) > 1.0:
		_failures += 1
		printerr("  FAIL viewport aspect %dx%d does not match %dx%d" % [
			image.get_width(), image.get_height(), logical_size.x, logical_size.y,
		])
		return {}
	var probe_size := Vector2i((Vector2(IsoMetrics.VIEW_PX) * scale).round())
	var probe_position := (image.get_size() - probe_size) / 2
	return {"image": image.get_region(Rect2i(probe_position, probe_size)), "scale": scale}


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


## 90-degree step rotation (#77): the pivot, the lock, and the camera's basis.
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
	var span_before := rig.visible_size()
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
		rig.visible_size().is_equal_approx(Vector2(span_before.y, span_before.x))
	)
	_expect_true("the turn lands", await _await_landing(rig))
	_expect_true("and hands the lock back", not input.is_locked())
	_expect("yaw lands exactly on the step", rad_to_deg(rig.rotation.y), CameraRig.YAW_STEP_DEG, "deg")
	await get_tree().process_frame
	_expect_true(
		"camera right swings around to world -Z",
		camera.global_basis.x.is_equal_approx(Vector3.FORWARD)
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
		"camera right swings around to world +Z at step 3",
		camera.global_basis.x.is_equal_approx(Vector3.BACK)
	)

	# Mid-turn snap via yaw_steps assignment (both a different step and the destination step
	# itself) aborts the tween, releases LOCK_ROTATE, and updates the camera basis immediately.
	rig.rotate_steps(1)
	_expect_true("mid-turn snap test: turn to 0 starts", rig.is_rotating() and input.is_locked())
	rig.yaw_steps = 2
	_expect_true("snapping to a different step ends the turn", not rig.is_rotating())
	_expect_true("and releases LOCK_ROTATE", not input.is_locked())
	_expect("snapping lands at step 2", rig.yaw_steps, 2, "steps")
	_expect("rotation snaps to 180 deg", rad_to_deg(rig.rotation.y), CameraRig.YAW_STEP_DEG * 2.0, "deg")
	_expect_true(
		"and updates the camera basis immediately on snap",
		camera.global_basis.x.is_equal_approx(Vector3.LEFT)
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
		"and updates the camera basis immediately on destination snap",
		camera.global_basis.x.is_equal_approx(Vector3.BACK)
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
		"and updates the camera basis immediately on pause abort",
		camera.global_basis.x.is_equal_approx(Vector3.FORWARD)
	)
	rig.process_mode = Node.PROCESS_MODE_INHERIT
	rig.yaw_steps = 0

	# The mutation: a rig taken out of the tree mid-turn never reaches its tween callback, and
	# a lock it kept would kill world input for the rest of the session.
	var spare := CameraRig.new()
	var spare_camera := Camera3D.new()
	spare_camera.name = "Camera3D"
	spare.add_child(spare_camera)
	add_child(spare)
	spare.bind_input(input)
	spare.rotate_steps(1)
	_expect_true("a turn on a second rig takes the lock", input.is_locked())
	remove_child(spare)
	_expect_true("and gives it back when the rig leaves mid-turn", not input.is_locked())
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
	_expect_true("the world rig ships unclamped", not rig.clamp_to_bounds)
	rig.focus = Vector3(-50.0, 0.0, -50.0)
	_expect_true("so a focus past the edge is honoured",
			rig.focus.is_equal_approx(Vector3(-50.0, 0.0, -50.0)))
	# The clamp is still there for rigs that want it, so the rest checks it switched on
	rig.clamp_to_bounds = true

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
	rig.clamp_to_bounds = false


## `focus_on_cell()` pixel snapping across yaws/zooms, damped `follow()`, and `teleport_distance`.
func _check_follow_and_snap() -> void:
	print("camera follow and snap")
	var rig := CameraRig.new()
	var rig_camera := Camera3D.new()
	rig_camera.name = "Camera3D"
	rig.add_child(rig_camera)
	add_child(rig)

	var cell := Vector2i(3, 7)
	var cell_world: Vector3 = IsoMetrics.cell_to_world(cell)
	var zoom_levels: Array[float] = [0.5, 1.0, 2.0]
	for step: int in range(CameraRig.YAW_STEPS):
		rig.yaw_steps = step
		for z: float in zoom_levels:
			rig.zoom = z
			rig.focus_on_cell(cell)
			_expect_true(
				"focus_on_cell centers on cell at yaw %d, zoom %.1f" % [step, z],
				rig.focus.is_equal_approx(cell_world)
			)
			_expect_true(
				"focus_on_cell lands on whole artwork pixels at yaw %d, zoom %.1f" % [step, z],
				_is_pixel_aligned(rig.position, z)
			)
			var artwork_px: float = IsoMetrics.CELL / (float(IsoMetrics.TILE_PX) * z)
			rig.focus = cell_world + Vector3(artwork_px * 0.37, 0.0, artwork_px * 0.63)
			_expect_true(
				"sub-pixel focus snaps to whole artwork pixels at yaw %d, zoom %.1f" % [step, z],
				_is_pixel_aligned(rig.position, z)
				and not rig.position.is_equal_approx(rig.focus)
				and absf(rig.position.x - rig.focus.x) <= artwork_px * 0.5 + 0.0001
				and absf(rig.position.z - rig.focus.z) <= artwork_px * 0.5 + 0.0001
			)

	rig.yaw_steps = 0
	rig.zoom = 1.0
	var target := Node3D.new()
	add_child(target)

	var start_focus := Vector3(2.0, 0.0, 2.0)
	rig.focus = start_focus
	target.position = start_focus
	rig.follow(target)
	_expect_true("follow attaches target", rig.follow_target() == target)

	var near_target := start_focus + Vector3(rig.teleport_distance - 0.5, 0.0, 0.0)
	target.position = near_target
	rig._process(0.016)
	var after_step: Vector3 = rig.focus
	_expect_true(
		"follow moves focus toward target on _process(dt)",
		after_step.x > start_focus.x and after_step.x < near_target.x
	)
	_expect_true(
		"follow does not teleport when target step < teleport_distance",
		rig.is_panning() and not after_step.is_equal_approx(near_target)
	)
	_expect_true(
		"damped follow position stays pixel-aligned",
		_is_pixel_aligned(rig.position, rig.zoom)
	)

	for _i: int in range(60):
		rig._process(0.05)
	_expect_true(
		"damped follow converges onto target",
		rig.focus.is_equal_approx(near_target) and not rig.is_panning()
	)

	var far_target := near_target + Vector3(rig.teleport_distance + 1.01, 0.0, 0.52)
	target.position = far_target
	rig._process(0.016)
	var px_size: float = IsoMetrics.CELL / (float(IsoMetrics.TILE_PX) * rig.zoom)
	_expect_true(
		"moving target >= teleport_distance snaps focus immediately",
		rig.focus.is_equal_approx(far_target) and not rig.is_panning()
	)
	_expect_true(
		"teleport snap lands on target's pixel-snapped position",
		rig.position.is_equal_approx(far_target.snappedf(px_size))
		and _is_pixel_aligned(rig.position, rig.zoom)
	)

	rig.clear_follow()
	remove_child(target)
	target.free()
	remove_child(rig)
	rig.free()


## Whether every axis of `world_pos` lands on a whole artwork pixel at `at_zoom`.
static func _is_pixel_aligned(world_pos: Vector3, at_zoom: float = 1.0) -> bool:
	for axis: float in [world_pos.x, world_pos.y, world_pos.z]:
		var px: float = axis * IsoMetrics.PX_PER_UNIT * at_zoom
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
	_expect("sprites on screen", clusters.size(), _count_exploration_characters(self), "sprites")
	for bounds: Rect2i in clusters:
		_expect("width", (bounds.size.x + 1) / scale, IsoMetrics.TILE_PX)
		_expect("height", (bounds.size.y + 1) / scale, IsoMetrics.TILE_PX)


## Tile pitch, the grid's phase against the screen, and how many cells fit across the view.
##
## The cell count comes from the pitch, not from counting detected cell edges. Counting them
## made the outermost edge on each side part of the answer, and that is exactly the pixel
## that read a shade off and cost the count a cell or two (#26, #67). A pitch and a phase
## measured away from the screen edge answer the same question -- a whole number of cells
## across, all the same size, with their edges on whole tiles from the screen's own edge --
## and the first and last pixel of a scanline never enter into either.
func _check_tiles(image: Image, scale: float, background: Color) -> void:
	print("tile pitch")
	var floor_sample: Color = _sample_cell(image, scale, Vector2i(PROBE_COLUMN, PROBE_ROW))
	var contrast: float = floor_sample.get_luminance() - background.get_luminance()
	_expect_true(
		"the floor reads clear of the background (%.3f luminance over %.3f)"
		% [floor_sample.get_luminance(), background.get_luminance()],
		contrast > PROBE_CONTRAST_MIN
	)

	var across: PackedByteArray = _solid_along(image, background, _middle_of(PROBE_ROW, scale), true, 0, image.get_width())
	var down: PackedByteArray = _solid_along(image, background, _middle_of(PROBE_COLUMN, scale), false, 0, image.get_height())
	var horizontal: Array[int] = _flips_of(across)
	var vertical: Array[int] = _flips_of(down)
	var horizontal_pitch: float = _pitch_of(horizontal, scale)
	var vertical_pitch: float = _pitch_of(vertical, scale)
	_expect("horizontal", horizontal_pitch, IsoMetrics.TILE_PX)
	_expect("vertical", vertical_pitch, IsoMetrics.TILE_PX)
	_expect("cells across", image.get_width() / scale / maxf(horizontal_pitch, 1.0), IsoMetrics.VIEW_TILES.x, "cells")
	_expect("cells down", image.get_height() / scale / maxf(vertical_pitch, 1.0), IsoMetrics.VIEW_TILES.y, "cells")
	_expect_true("the cells across sit on whole tiles from the screen edge", _is_on_tile_grid(horizontal, scale))
	_expect_true("the cells down sit on whole tiles from the screen edge", _is_on_tile_grid(vertical, scale))


## A riser wall is one cell tall, so a raised cell is exactly 2x1 on screen: a `TILE_PX` top
## face with a `TILE_PX` wall under it. `RISER_CELL` stands alone in cleared ground, so that
## island is the only thing in its screen column within the patch and its height is the
## whole measurement. The old check found the wall by it being near-black, which held only
## while every lit surface in the scene was near-black too.
func _check_risers(image: Image, scale: float, background: Color) -> void:
	print("riser wall")
	var column: int = _middle_of(RISER_CELL.x, scale)
	var top: int = _middle_of(RISER_PATCH.position.y, scale)
	var bottom: int = _middle_of(RISER_PATCH.end.y - 1, scale)
	var solid: PackedByteArray = _solid_along(image, background, column, false, top, bottom)
	var run: Array[int] = _lone_run_of(solid)
	_expect_true("one raised cell in cleared ground draws one island", run.size() == 2)
	if run.size() == 2:
		_expect("top face plus wall", run[1] / scale, IsoMetrics.TILE_PX * 2)


## The scan arithmetic on a line of pixels built by hand, so the part of the measurement that
## was off by a pixel or two is checked where no window is needed -- which is also the one
## thing this file can say about the frame under `--headless` (#67).
func _check_the_scan() -> void:
	print("scan arithmetic")
	var scale: float = 2.0
	var cell: int = roundi(IsoMetrics.TILE_PX * scale)

	# A screenful of the probe pattern: floor, hole, floor, hole.
	var line := PackedByteArray()
	line.resize(roundi(IsoMetrics.VIEW_PX.x * scale))
	for i: int in line.size():
		line[i] = 1 if (i / cell) % 2 == 1 else 0
	var flips: Array[int] = _flips_of(line)
	_expect("flips across a screenful", flips.size(), IsoMetrics.VIEW_TILES.x - 1, "flips")
	_expect("pitch off the flips", _pitch_of(flips, scale), IsoMetrics.TILE_PX)
	_expect("cells from the pitch", IsoMetrics.VIEW_PX.x / _pitch_of(flips, scale), IsoMetrics.VIEW_TILES.x, "cells")
	_expect_true("and they sit on whole tiles", _is_on_tile_grid(flips, scale))

	# The mutation: both screen-edge pixels taken away. The old scan lost a cell per missing
	# edge, which is the defect; a pitch taken between flips loses nothing.
	var clipped: Array[int] = _flips_of(line.slice(1, line.size() - 1))
	_expect("pitch with both screen-edge pixels gone", _pitch_of(clipped, scale), IsoMetrics.TILE_PX)
	_expect("cells with both screen-edge pixels gone", IsoMetrics.VIEW_PX.x / _pitch_of(clipped, scale), IsoMetrics.VIEW_TILES.x, "cells")

	# A line with nothing on it measures nothing, rather than passing vacuously.
	var blank := PackedByteArray()
	blank.resize(cell * 4)
	_expect("a blank line has no pitch", _pitch_of(_flips_of(blank), scale), 0.0, "artwork px")
	_expect_true("and no phase", not _is_on_tile_grid(_flips_of(blank), scale))

	# The 2x1 island a raised cell draws, with cleared ground above and below it.
	var island := PackedByteArray()
	island.resize(cell * 6)
	for i: int in range(cell * 2, cell * 4):
		island[i] = 1
	var run: Array[int] = _lone_run_of(island)
	_expect("island bounds found", run.size(), 2, "values")
	if run.size() == 2:
		_expect("island height", run[1] / scale, IsoMetrics.TILE_PX * 2)
	island[0] = 1
	_expect("a second island in the column is refused", _lone_run_of(island).size(), 0, "values")

	# Where the scan aims, at both the resolutions the window can be run at.
	_expect("probe scanline at 1x", _middle_of(PROBE_ROW, 1.0), (PROBE_ROW + 0.5) * IsoMetrics.TILE_PX, "device px")
	_expect("probe scanline at 2x", _middle_of(PROBE_ROW, scale), (PROBE_ROW + 0.5) * IsoMetrics.TILE_PX * scale, "device px")
	_expect_true(
		"the riser window holds the island it measures, with a cell to spare each side",
		_middle_of(RISER_PATCH.position.y, 1.0) < (RISER_CELL.y - 1) * IsoMetrics.TILE_PX
		and _middle_of(RISER_PATCH.end.y - 1, 1.0) > (RISER_CELL.y + 1) * IsoMetrics.TILE_PX
	)

	# And the colour classification the whole scan rests on.
	var swatch := Image.create(3, 1, false, Image.FORMAT_RGBA8)
	var background := Color(0.03, 0.035, 0.03)
	swatch.set_pixel(0, 0, background)
	swatch.set_pixel(1, 0, background.lightened(0.01))
	swatch.set_pixel(2, 0, Color(0.15, 0.23, 0.33))
	var classified: PackedByteArray = _solid_along(swatch, background, 0, true, 0, 3)
	_expect_true("the background, and a pixel a hair off it, read as background", classified[0] == 0 and classified[1] == 0)
	_expect_true("lit floor reads as geometry", classified[2] == 1)


## Device-pixel middle of the band cell index `index` covers on one screen axis.
##
## Framing arithmetic rather than `Camera3D.unproject_position`: the level is exactly one
## screenful and the rig centres on it, so cell `n` runs from `n` to `n + 1` tiles from that
## edge of the screen. That is the framing the phase check exists to verify, which is exactly
## why aiming at the middle of a 32px band is safe -- a grid a pixel or two out still puts
## the right cell under the scanline, and the phase check is what says it is out.
##
## The checked region is cropped from the rendered image, so these indices are device
## pixels within the artwork-sized probe, not viewport coordinates.
static func _middle_of(index: int, scale: float) -> int:
	return roundi((float(index) + 0.5) * float(IsoMetrics.TILE_PX) * scale)


## The pixel at the middle of a cell's own screen footprint.
func _sample_cell(image: Image, scale: float, cell: Vector2i) -> Color:
	return image.get_pixel(
		clampi(_middle_of(cell.x, scale), 0, image.get_width() - 1),
		clampi(_middle_of(cell.y, scale), 0, image.get_height() - 1))


## One line of pixels split into geometry (1) and flat background (0). The only thing this
## knows about the artwork is that no tile in it is the background colour.
func _solid_along(image: Image, background: Color, fixed: int, horizontal: bool, from: int, to: int) -> PackedByteArray:
	var solid := PackedByteArray()
	solid.resize(maxi(to - from, 0))
	for i: int in solid.size():
		var at: Vector2i = Vector2i(from + i, fixed) if horizontal else Vector2i(fixed, from + i)
		solid[i] = 0 if _is_background(image.get_pixel(at.x, at.y), background) else 1
	return solid


static func _is_background(color: Color, background: Color) -> bool:
	return (absf(color.r - background.r) <= BACKGROUND_TOLERANCE
			and absf(color.g - background.g) <= BACKGROUND_TOLERANCE
			and absf(color.b - background.b) <= BACKGROUND_TOLERANCE)


## Indices where the classification changes, so one gap between two of them is one cell of
## the probe pattern. Neither end pixel of the line can be a flip, which is the point.
static func _flips_of(solid: PackedByteArray) -> Array[int]:
	var flips: Array[int] = []
	for i: int in range(1, solid.size()):
		if solid[i] != solid[i - 1]:
			flips.append(i)
	return flips


## Mean spacing between flips, in artwork px. Zero when there is nothing to measure.
static func _pitch_of(flips: Array[int], scale: float) -> float:
	if flips.size() < 2:
		return 0.0
	return float(flips[flips.size() - 1] - flips[0]) / float(flips.size() - 1) / scale


## Whether every flip lands a whole number of tiles from the screen's own edge: the grid's
## phase, which is the half of the old cell count that was worth keeping.
static func _is_on_tile_grid(flips: Array[int], scale: float) -> bool:
	if flips.is_empty():
		return false
	for flip: int in flips:
		var tiles: float = float(flip) / scale / float(IsoMetrics.TILE_PX)
		if absf(tiles - roundf(tiles)) > 0.01:
			return false
	return true


## The one run of geometry in `solid`, as `[start, length]`. Empty when there is not exactly
## one: a second run means something other than the island is standing in the column.
static func _lone_run_of(solid: PackedByteArray) -> Array[int]:
	var runs: Array[int] = []
	var start: int = -1
	for i: int in solid.size():
		if solid[i] == 1 and start < 0:
			start = i
		elif solid[i] == 0 and start >= 0:
			runs.append(start)
			runs.append(i - start)
			start = -1
	if start >= 0:
		runs.append(start)
		runs.append(solid.size() - start)
	return runs if runs.size() == 2 else []


## Puts every exploration character under `node` back on `FakeArt`'s one-cell marked character.
func _use_measurable_art(node: Node) -> void:
	if node is ExplorationCharacter:
		(node as ExplorationCharacter).use_measurable_art()
	for child: Node in node.get_children():
		_use_measurable_art(child)


func _count_exploration_characters(node: Node) -> int:
	var total: int = 1 if node is ExplorationCharacter else 0
	for child: Node in node.get_children():
		total += _count_exploration_characters(child)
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


## The weighted middle, the mouse lean and the unclamped follow
func _check_party_anchor(world: Node) -> void:
	print("party camera anchor")
	var anchor := world.get_node_or_null(^"PartyCameraAnchor") as PartyCameraAnchor
	if anchor == null:
		_failures += 1
		printerr("  FAIL no PartyCameraAnchor directly under World, where Main looks for it")
		return
	var rig := anchor.rig
	var party := anchor.party_follow
	var start := party.leader.global_position
	var kept_followers := party.followers.duplicate()
	var kept_focus := rig.focus

	var near := Node3D.new()
	var far := Node3D.new()
	world.add_child(near)
	world.add_child(far)
	near.global_position = start + Vector3(1, 0, 0)
	far.global_position = start + Vector3(2, 0, 0)
	party.followers.assign([near, far])
	_expect_true("weights 3/1/1 put the centre 0.6 cells toward the followers",
			anchor.party_centre().is_equal_approx(start + Vector3(0.6, 0, 0)))
	far.global_position = start + Vector3(20, 0, 0)
	_expect_true("a follower left behind only pulls from 3 cells",
			anchor.party_centre().is_equal_approx(start + Vector3(0.8, 0, 0)))

	var view := anchor.get_viewport().get_visible_rect().size
	var reach := rig.screen_span() * 0.5 * anchor.lean_fraction
	var right_edge := Vector2(view.x, view.y * 0.5)
	_expect_true("a centred mouse does not lean", anchor.lean_for(view * 0.5) == Vector3.ZERO)
	_expect_true("the right edge leans the full reach",
			anchor.lean_for(right_edge).is_equal_approx(Vector3(reach.x, 0, 0)))
	_expect_true("a corner leans no further than that",
			anchor.lean_for(view).length() <= reach.x + 0.001)
	rig.yaw_steps = 1
	_expect_true("the lean turns with the view",
			anchor.lean_for(right_edge).is_equal_approx(Vector3(0, 0, -reach.x)))
	rig.yaw_steps = 0

	near.global_position = IsoMetrics.cell_to_world(Vector2i.ZERO)
	rig.follow_offset = Vector3.ZERO
	rig.follow(near, true)
	_expect_true("an unclamped rig centres on a target in the map corner",
			rig.focus.is_equal_approx(near.global_position))
	rig.follow_offset = Vector3(5, 0, 0)
	rig._step_follow(0.016)
	_expect_true("a big lean change pans rather than snaps",
			rig.is_panning() and rig.focus.x < near.global_position.x + 5.0)

	rig.clear_follow()
	rig.follow_offset = Vector3.ZERO
	rig.focus = kept_focus
	party.followers.assign(kept_followers)
	near.free()
	far.free()


## The combat camera's weighting: mostly the actor, then the party, then the enemies
func _check_combat_anchor() -> void:
	print("combat camera anchor")
	var fight := Node.new()
	add_child(fight)
	var actor := _fighter(fight, true, Vector2i(0, 0))
	_fighter(fight, true, Vector2i(3, 0))
	_fighter(fight, false, Vector2i(0, 3))
	var anchor := CombatCameraAnchor.new()
	anchor.fighters = fight
	anchor.actor = actor
	fight.add_child(anchor)
	# Weights 6, 2, 1: the party member pulls 3 x 2/9 across, the enemy 3 x 1/9 down
	_expect_true("weights 6/2/1 put the middle 2/3 cell toward the party and 1/3 toward the enemy",
			(anchor.fight_centre() - actor.global_position).is_equal_approx(Vector3(2.0 / 3.0, 0, 1.0 / 3.0)))
	_fighter(fight, false, Vector2i(0, 40))
	_expect_true("a far enemy only pulls from 6 cells",
			(anchor.fight_centre() - actor.global_position).is_equal_approx(Vector3(2.0 / 3.0, 0, 0.5)))
	for child in fight.get_children():
		if child is Character and child != actor and not child.is_player_side:
			child.data.hp = 0
	_expect_true("knocked-out fighters don't count",
			(anchor.fight_centre() - actor.global_position).is_equal_approx(Vector3(2.0 / 3.0 * 9.0 / 8.0, 0, 0)))
	fight.free()


func _fighter(parent: Node, player_side: bool, cell: Vector2i) -> Character:
	var fighter := Character.new()
	parent.add_child(fighter)
	fighter.setup(PartyMemberData.new(&"probe", "Probe"), cell, player_side)
	return fighter
