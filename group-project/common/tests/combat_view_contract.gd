## Checks that a fight has a view (board item #49): a camera on the board, floor under every
## pixel of it, and cells a click can actually land on.
##
## Run it from the project root:
##     godot --headless --path . common/tests/combat_view_contract.tscn
## Headless covers everything but the frame itself. Run it with a window as well and it also
## measures the rendered frame and saves it:
##     godot --path . common/tests/combat_view_contract.tscn
##
## It drives `main.tscn` rather than `combat.tscn` alone, because half of what is worth
## catching is the two views sharing one `EventBus`: the fight's grid has to displace the
## world's while the fight is on and hand it back afterwards, and the combat camera has to be
## the one the cursor rays come out of.
##
## Each claim is paired with the mutation that would break it -- the camera left where it was
## and the cursor's stretch correction skipped -- so neither check can pass vacuously.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")
const OUT_PATH := "user://combat_view_contract.png"
## A fight that stalls would otherwise hang the run forever.
const PATIENCE_SEC := 10.0
## Where the mutation check moves the fight to: far enough from the first board that the old
## framing cannot still cover it.
const FAR_AWAY := Vector2i(40, 40)

var _failures: int = 0
var _main: Node = null
var _combat: Node = null
var _world: Node = null
var _hud: CombatHud = null
var _input: InputController = null
var _view: CombatView = null
var _battlefield: Battlefield = null


func _ready() -> void:
	_main = MAIN.instantiate()
	add_child(_main)
	_combat = _main.get_node("Combat")
	_world = _main.get_node("World")
	_hud = _main.get_node("UI/CombatHud") as CombatHud
	_input = _main.get_node("InputController") as InputController
	await get_tree().process_frame

	_check_the_stack_is_there()
	if _failures > 0:
		# Everything below reads those nodes; a missing one would report as ten failures.
		printerr("  the scene is not assembled, so the rest of the contract is moot")
		_finish()
		return
	_check_the_fight_is_player_driven()
	_check_the_world_keeps_its_grid_until_a_fight()

	if not await _start_a_fight():
		_finish()
		return
	_check_the_board_covers_the_fight()
	_check_the_camera_is_the_fight_s()
	_check_the_fight_is_on_screen()
	_check_a_cell_can_be_picked()
	await _check_the_gesture_reaches_the_fight()
	if DisplayServer.get_name() == "headless":
		print("-- the rendered frame: skipped, there is no window to draw into")
	else:
		await _check_the_frame_is_all_floor()
	_check_the_world_gets_its_grid_back()
	_finish()


func _finish() -> void:
	if _failures == 0:
		print("combat view contract: all checks passed")
	else:
		printerr("combat view contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


# -- the scene -----------------------------------------------------------------------------

## `combat.tscn` is hand-written, and both ways it can go wrong are silent: a node that is
## not there, and a script reference that resolves to nothing because the class cache never
## picked the class up. Either leaves a scene that loads and does nothing.
func _check_the_stack_is_there() -> void:
	print("-- the fight has a view stack")
	_expect(_combat.get_node_or_null(^"CombatLighting") is WorldEnvironment, "an environment")
	_expect(_combat.get_node_or_null(^"SunLight") is DirectionalLight3D, "a light")
	_expect(_combat.get_node_or_null(^"CameraRig") is CameraRig, "a camera rig")
	_expect(_combat.get_node_or_null(^"CameraRig/Camera3D") is Camera3D, "a camera on it")
	_expect(_combat.get_node_or_null(^"GridRenderer") is GridRenderer, "a floor renderer")
	_expect(_combat.get_node_or_null(^"Battlefield") is Battlefield, "a battlefield")
	_expect(_combat.get_node_or_null(^"CellCursor") is CellCursor, "a cell cursor")
	_expect(_combat.get_node_or_null(^"CombatView") is CombatView, "and a view to aim them")
	if _failures > 0:
		return
	_view = _combat.get_node(^"CombatView") as CombatView
	_battlefield = _combat.get_node(^"Battlefield") as Battlefield
	_expect(_view.rig == _combat.get_node(^"CameraRig"), "the view holds the rig")
	_expect(_view.battlefield == _battlefield, "and the battlefield")
	_expect(_view.fighters == _combat, "and looks for fighters where the manager spawns them")
	_expect(
		_battlefield.renderer == _combat.get_node(^"GridRenderer"),
		"the battlefield draws through the renderer"
	)
	_expect(
		(_combat.get_node(^"CellCursor") as CellCursor).tile_controller == _battlefield,
		"and the cursor resolves clicks against it"
	)


## The flags both views were waiting on. They are scene overrides, not script defaults, so
## this is the check that they actually shipped on the scenes.
func _check_the_fight_is_player_driven() -> void:
	print("-- the party's turns belong to the player now there is something to pick with")
	_expect(_hud.drive_player_turns, "the HUD claims the party's turns")
	_expect(not _combat.auto_play_party, "and the manager hands them over")


func _check_the_world_keeps_its_grid_until_a_fight() -> void:
	print("-- out of combat, the published grid is the world's")
	var tiles := _world.get_node(^"TileController") as TileController
	_expect(Pathfinder.get_grid() == tiles.model, "the world's grid is the one in play")
	_expect(_battlefield.model == null, "and the battlefield has no board between fights")
	_expect(_clicks_on(Vector2i(5, 5)) == 1, "so a click out there is resolved once, by it")


# -- the fight -----------------------------------------------------------------------------

func _start_a_fight() -> bool:
	print("-- a fight starts")
	EventBus.encounter_started.emit({})
	var deadline := Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if not GameManager.is_state(GameManager.State.COMBAT):
			_fail("the fight ended before the party got a turn")
			return false
		var actor := _combat.current_actor as Character
		if actor != null and actor.is_player_side:
			_expect(true, "and holds on a player turn, with the view up")
			return true
	_fail("no player turn arrived within %.0fs" % PATIENCE_SEC)
	return false


func _check_the_board_covers_the_fight() -> void:
	print("-- the board is the fight's, and it is the one in play")
	var board: GridModel = _battlefield.model
	_expect(Pathfinder.get_grid() == board, "the battlefield displaces the world's grid")
	var cells := _view.fighter_cells()
	_expect(not cells.is_empty(), "there are fighters to stand on it")
	for cell: Vector2i in cells:
		_expect(board.is_walkable(cell), "%s is floor a fighter can stand and move on" % cell)
	# Smaller than a screenful and the camera would see past its edge.
	_expect(
		board.rect.size.x >= IsoMetrics.VIEW_TILES.x
		and board.rect.size.y >= IsoMetrics.VIEW_TILES.y,
		"the board is at least the screenful the camera frames (%s)" % board.rect.size
	)
	# Occupancy is `CombatManager`'s, deliberately: see `battlefield.gd`.
	_expect(
		board.occupied_cells().is_empty(),
		"and carries terrain only -- occupancy stays with the manager"
	)


func _check_the_camera_is_the_fight_s() -> void:
	print("-- the fight's camera is the one in use")
	var camera := _combat.get_node(^"CameraRig/Camera3D") as Camera3D
	_expect(get_viewport().get_camera_3d() == camera, "rays come out of the combat camera")
	_expect(camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "orthographic")
	_expect(camera.keep_aspect == Camera3D.KEEP_WIDTH, "width-locked")
	_expect(
		is_equal_approx(camera.size, IsoMetrics.ORTHO_WIDTH),
		"framed off IsoMetrics, not off values baked into the scene (%.1f)" % camera.size
	)


## Every fighter has to be on screen, and the camera has to be the reason. Moving the fight
## and re-framing proves the framing follows it; putting the camera back where it was and
## finding the fight off screen proves the check is not passing by luck.
func _check_the_fight_is_on_screen() -> void:
	print("-- the camera frames the fight")
	for cell: Vector2i in _view.fighter_cells():
		_expect(_on_screen(cell), "%s is on screen" % cell)

	var stale: Vector3 = (_view.rig as CameraRig).focus
	var moved: Array[Vector2i] = [FAR_AWAY, FAR_AWAY + Vector2i(3, 3)]
	_view.frame_cells(moved)
	for cell: Vector2i in moved:
		_expect(_on_screen(cell), "a fight at %s is framed too" % cell)
		_expect(
			_battlefield.model.is_walkable(cell),
			"with floor under it, wherever it is"
		)
	(_view.rig as CameraRig).focus = stale
	var all_off := true
	for cell: Vector2i in moved:
		all_off = all_off and not _on_screen(cell)
	_expect(all_off, "and without the camera following, it would be off screen entirely")

	# Put the view back on the real fight, for the checks below.
	_view.frame_cells(_view.fighter_cells())


## Whether a fighter standing on `cell` would be wholly inside the view. A cell's center has
## to be at least half a tile from the edge, or the figure on it is clipped.
func _on_screen(cell: Vector2i) -> bool:
	var size := get_viewport().get_visible_rect().size
	var screen := _screen_position(cell)
	var margin := IsoMetrics.TILE_PX * 0.5
	return Rect2(Vector2.ZERO, size).grow(-margin).has_point(screen)


## Where a cell's center renders, which is not where the camera thinks it projects: the world
## shaders stretch clip space by sqrt(2) and `Camera3D` knows nothing about it.
func _screen_position(cell: Vector2i) -> Vector2:
	var camera := get_viewport().get_camera_3d()
	var projected := camera.unproject_position(IsoMetrics.cell_to_world(cell))
	return IsoMetrics.camera_to_screen(projected, get_viewport().get_visible_rect().size)


## The cursor's half of the same correction. A ray cast from a raw mouse position lands on
## the wrong cell, increasingly wrong toward the top and bottom of the screen, so the
## round trip is what proves `IsoMetrics.screen_to_camera` is in the path.
func _check_a_cell_can_be_picked() -> void:
	print("-- a cell under the cursor resolves to that cell")
	var cells := _view.fighter_cells()
	for cell: Vector2i in cells:
		var picked: Variant = _input._cell_at_screen(_screen_position(cell))
		_expect(picked == cell, "the cursor over %s picks %s" % [cell, picked])
	# The mutation: the same point without the correction. The error grows with the distance
	# from the screen's horizontal midline -- a fighter standing near it would be picked
	# correctly either way -- so this is measured well away from it, five rows up.
	var high_up := IsoMetrics.world_to_cell((_view.rig as CameraRig).focus) + Vector2i(0, -5)
	_expect(_on_screen(high_up), "a cell five rows up the screen is in view (%s)" % high_up)
	_expect(
		_input._cell_at_screen(_screen_position(high_up)) == high_up,
		"and the cursor picks it"
	)
	var camera := get_viewport().get_camera_3d()
	var raw := camera.unproject_position(IsoMetrics.cell_to_world(high_up))
	_expect(
		_input._cell_at_screen(raw) != high_up,
		"whereas skipping the stretch correction picks the wrong cell (%s)"
		% _input._cell_at_screen(raw)
	)


## End to end, the thing the issue is about: a click on the board moves the fighter whose
## turn it is. `CellCursor` resolves the cell against the battlefield and the HUD spends the
## move through `CombatManager`; this test only supplies the cursor.
func _check_the_gesture_reaches_the_fight() -> void:
	print("-- picking a cell moves the fighter whose turn it is")
	var actor := _combat.current_actor as Character
	if actor == null or not actor.is_player_side:
		_fail("the player's turn went away before the gesture could be tried")
		return
	var step := actor.cell + Vector2i(0, 1)
	if _hud.occupant_of(step) != null:
		step = actor.cell + Vector2i(1, 0)
	_expect(_clicks_on(step) > 0, "the cursor reports %s against the battlefield" % step)
	_expect(actor.cell == step, "and the fighter walks there")
	await get_tree().process_frame


## How many cursors answered for `cell`. One per bound `CellCursor` holding a grid that the
## cell is on -- so the count is also the check that two views are not both answering.
func _clicks_on(cell: Vector2i) -> int:
	# An array, not an int: a lambda captures locals by value, so a counter would never
	# count.
	var seen: Array[Vector2i] = []
	var watch := func(clicked: Vector2i, info: Dictionary) -> void:
		if bool(info["in_bounds"]):
			seen.append(clicked)
	EventBus.cell_clicked.connect(watch)
	_input.cell_selected.emit(cell)
	EventBus.cell_clicked.disconnect(watch)
	return seen.count(cell)


# -- the frame -----------------------------------------------------------------------------

## The one check that needs a window: whether anything is actually on screen. Floor under
## every pixel is also the proof that the board is big enough for the view, which no amount
## of arithmetic about the rect can show.
func _check_the_frame_is_all_floor() -> void:
	print("-- the rendered frame")
	var renderer := _combat.get_node(^"GridRenderer") as GridRenderer
	var material := renderer.material_override as ShaderMaterial
	var shipped: Variant = material.get_shader_parameter(&"atlas")
	# `FakeArt`'s tiles carry a 1px border per cell, so the floor is measurable rather than
	# flat stone. For the screenshot only -- the shipped scene uses `TileAtlas`.
	material.set_shader_parameter(&"atlas", FakeArt.tile_atlas())
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var image: Image = get_viewport().get_texture().get_image()
	var background := Color(0.03, 0.035, 0.03)
	var void_pixels := 0
	for y: int in image.get_height():
		for x: int in image.get_width():
			if image.get_pixel(x, y).is_equal_approx(background):
				void_pixels += 1
	_expect(
		void_pixels == 0,
		"floor under every pixel of the view, no background showing (%d pixels)" % void_pixels
	)
	image.save_png(OUT_PATH)
	print("  frame saved to ", ProjectSettings.globalize_path(OUT_PATH))
	material.set_shader_parameter(&"atlas", shipped)


# -- the way out ---------------------------------------------------------------------------

## The grid the fight displaced has to come back, or exploration paths over a battlefield.
func _check_the_world_gets_its_grid_back() -> void:
	print("-- leaving the fight")
	var tiles := _world.get_node(^"TileController") as TileController
	GameManager.change_state(GameManager.State.EXPLORATION)
	_expect(Pathfinder.get_grid() == tiles.model, "the world gets its grid back")
	_expect(
		get_viewport().get_camera_3d() == _world.get_node(^"CameraRig/Camera3D"),
		"and its camera"
	)
	_expect(_battlefield.model == null, "and the board is put away")
	var cell := Vector2i(5, 5)
	_expect(_clicks_on(cell) == 1, "so an exploration click is resolved once, not twice")
	# The mutation: a board left standing between fights is a second cursor answering for
	# cells nobody is fighting over, and `UnitMover` acts on exploration clicks.
	_battlefield.take_board([cell] as Array[Vector2i])
	_expect(_clicks_on(cell) == 2, "whereas a board left standing would answer as well")
	_battlefield.clear_board()
	EventBus.grid_ready.emit(tiles.model)
