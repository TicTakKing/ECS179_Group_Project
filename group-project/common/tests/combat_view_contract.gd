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
## Slack around the sampled sky/background colour for sRGB write rounding.
const BACKGROUND_TOLERANCE := 0.015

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
	GameManager.change_state(GameManager.State.EXPLORATION)
	_check_the_world_keeps_its_grid_until_a_fight()

	if not await _start_a_fight():
		_finish()
		return
	_check_the_board_covers_the_fight()
	_check_live_wall_cover()
	_check_attack_highlights_follow_targeting()
	_check_area_footprint_follows_hover()
	_check_the_camera_is_the_fight_s()
	_check_the_fight_is_on_screen()
	await _check_combat_sides()
	_check_a_cell_can_be_picked()
	await _check_reachable_highlight_tracks_turn()
	await _check_the_gesture_reaches_the_fight()
	await _check_reachable_highlight_updates_and_clears()
	_check_zoom_is_clamped_and_discrete()
	await _check_the_view_turns_without_eating_input()
	_check_the_camera_stays_on_the_board()
	_check_wide_roster_fits_and_picks()
	await _check_turns_pan_to_the_actor()
	await _check_damped_follow_tracks_walking_fighter()
	await _check_teleport_snaps_instantly()
	await _check_pause_and_terrain_preservation()
	await _check_the_turn_mark_is_lit()
	await _check_combat_lighting_parity()
	if DisplayServer.get_name() == "headless":
		print("-- the rendered frame: skipped, there is no window to draw into")
	else:
		await _check_the_frame_is_all_floor()
	_check_the_world_gets_its_grid_back()
	await _check_in_place_combat_view()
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
	_expect(_combat.get_node_or_null(^"GridOverlay") is GridOverlay, "a reach overlay")
	_expect(_combat.get_node_or_null(^"Battlefield") is Battlefield, "a battlefield")
	_expect(_combat.get_node_or_null(^"CellCursor") is CellCursor, "a cell cursor")
	_expect(_combat.get_node_or_null(^"CombatView") is CombatView, "and a view to aim them")
	if _failures > 0:
		return
	_view = _combat.get_node(^"CombatView") as CombatView
	_battlefield = _combat.get_node(^"Battlefield") as Battlefield
	_expect(_view.rig == _combat.get_node(^"CameraRig"), "the view holds the rig")
	_expect(_view.battlefield == _battlefield, "and the battlefield")
	_expect(_view.overlay == _combat.get_node(^"GridOverlay"), "and the overlay")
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


func _check_live_wall_cover() -> void:
	print("-- live combat cover blocks attacks and keeps paths open")
	var from := Vector2i.ZERO
	var covered := Vector2i(0, 3)
	var clear := Vector2i(2, 3)
	var wall := Battlefield.COVER_CELL
	var shot := AbilityData.new()
	shot.target = AbilityData.Target.CELL
	shot.max_range = 6
	shot.needs_clear_line = true
	_expect(_battlefield.model.terrain_at(wall) == TileType.Id.WALL,
		"the fight builds a wall without a test fixture")
	_expect(not Pathfinder.find_path(from, covered).is_empty(),
		"movement can route around the wall")
	_expect(not _combat.can_target_cell(shot, covered) and _combat.can_target_cell(shot, clear),
		"the same action rejects a covered cell and accepts a clear cell")


func _check_attack_highlights_follow_targeting() -> void:
	print("-- an armed ability highlights only legal targets")
	var overlay := _view.overlay
	var bar := _hud.get_node(^"Actions/Bar") as AbilityBar
	var actor := _combat.current_actor as Character
	var enemy := _combat._enemies[0] as Character
	var original_cell := enemy.cell
	var diagonal := actor.cell + Vector2i(1, 1)
	var adjacent := actor.cell + Vector2i(0, 1)
	var covered := actor.cell + Vector2i(0, 3)

	var melee := AbilityData.new()
	bar._toggle(melee)
	# With no moves left, a melee attack can only reach who is beside it now
	var moves := actor.moves_left
	actor.moves_left = 0
	enemy.cell = diagonal
	EventBus.combat_state_changed.emit()
	_expect(not overlay.has_layer(CombatView.LAYER_ATTACK), "a one-step melee attack excludes diagonal targets")
	enemy.cell = adjacent
	EventBus.combat_state_changed.emit()
	_expect(overlay.layer_cells(CombatView.LAYER_ATTACK) == [adjacent], "a one-step melee attack marks the adjacent enemy")
	actor.moves_left = moves
	enemy.cell = diagonal
	EventBus.combat_state_changed.emit()
	_expect(overlay.layer_cells(CombatView.LAYER_ATTACK) == [diagonal],
		"with moves left, a melee attack also marks an enemy it can walk up to")

	var ranged := AbilityData.new()
	ranged.max_range = 6
	ranged.needs_clear_line = true
	bar._toggle(ranged)
	enemy.cell = diagonal
	EventBus.combat_state_changed.emit()
	_expect(overlay.layer_cells(CombatView.LAYER_ATTACK) == [diagonal], "a ranged attack marks a legal diagonal enemy")
	enemy.cell = covered
	EventBus.combat_state_changed.emit()
	_expect(not overlay.has_layer(CombatView.LAYER_ATTACK), "wall cover removes the enemy's attack highlight")

	var area := ranged.duplicate() as AbilityData
	area.target = AbilityData.Target.CELL
	area.area_radius = 1
	bar._toggle(area)
	var aims := overlay.layer_cells(CombatView.LAYER_ATTACK)
	_expect(aims.has(diagonal) and not aims.has(covered) and not aims.has(Battlefield.COVER_CELL),
		"an area attack marks valid empty aim cells and excludes walls and covered cells")
	enemy.cell = original_cell
	_hud._on_cancel()
	_expect(not overlay.has_layer(CombatView.LAYER_ATTACK) and overlay.has_layer(CombatView.LAYER_REACH),
		"cancel clears attack highlights while leaving move reach")


func _check_area_footprint_follows_hover() -> void:
	print("-- an armed area previews the cells it would reach, and walls stop it")
	var overlay := _view.overlay
	var bar := _hud.get_node(^"Actions/Bar") as AbilityBar
	var wall := Battlefield.COVER_CELL
	var aim := wall + Vector2i.RIGHT
	var behind := wall + Vector2i.LEFT
	var cross := AbilityData.new()
	cross.target = AbilityData.Target.CELL
	cross.min_range = 0
	cross.max_range = 8
	cross.area_radius = 2
	cross.area_shape = GridModel.AreaShape.CROSS
	_expect(Pathfinder.is_walkable(aim) and Pathfinder.is_walkable(behind) and Pathfinder.is_walkable(aim + Vector2i.RIGHT),
		"the cells either side of the cover wall are floor, so the wall is what separates them")
	bar._toggle(cross)
	_expect(overlay.layer_cells(CombatView.LAYER_ATTACK).has(aim), "the cell beside the wall is a legal aim")
	_expect(not overlay.has_layer(CombatView.LAYER_AREA), "nothing is previewed until the pointer is over a cell")
	_view._on_cell_hovered(aim, {})
	var footprint := overlay.layer_cells(CombatView.LAYER_AREA)
	_expect(footprint.has(aim) and footprint.has(aim + Vector2i.RIGHT),
		"hovering an aim cell previews the cross around it (%s)" % [footprint])
	_expect(not footprint.has(wall) and not footprint.has(behind),
		"the wall and the floor behind it are left out, because a wall stops the spread")
	_expect(not footprint.has(aim + Vector2i(1, 1)) and not footprint.has(aim + Vector2i(1, -1)),
		"a cross leaves its corners out")
	_expect(overlay.layer_cells(CombatView.LAYER_HOVER) == [aim], "the hovered cell itself is still marked on top")

	var square := cross.duplicate() as AbilityData
	square.area_shape = GridModel.AreaShape.SQUARE
	square.area_radius = 1
	bar._toggle(square)
	_view._on_cell_hovered(aim + Vector2i.RIGHT, {})
	var block := overlay.layer_cells(CombatView.LAYER_AREA)
	_expect(block.has(aim + Vector2i(1, 1)) and block.has(aim + Vector2i(2, -1)) and block.has(aim) and not block.has(wall),
		"a square previews its 3x3 including the corners, still without the wall")

	var single := AbilityData.new()
	single.max_range = 6
	bar._toggle(single)
	_view._on_cell_hovered(aim, {})
	_expect(not overlay.has_layer(CombatView.LAYER_AREA), "a single-target ability previews no footprint")
	bar._toggle(cross)
	_view._on_cell_hovered(aim, {})
	_expect(overlay.has_layer(CombatView.LAYER_AREA), "arming the area again brings it back")
	_view._on_cell_hover_cleared()
	_expect(not overlay.has_layer(CombatView.LAYER_AREA), "moving the pointer off the board clears the footprint")
	_view._on_cell_hovered(aim, {})
	_hud._on_cancel()
	_expect(not overlay.has_layer(CombatView.LAYER_AREA), "cancelling the ability clears it as well")
	_view._on_cell_hover_cleared()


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
	# The bounds come off for the mutation. The pan clamp (#77) will not let the camera be
	# parked on a board it is no longer over, which is the whole point of it -- so with it in
	# force the old focus is unreachable and this would pass without proving anything.
	var rig := _view.rig as CameraRig
	var kept: Rect2i = rig.bounds
	rig.bounds = Rect2i()
	rig.focus = stale
	var all_off := true
	for cell: Vector2i in moved:
		all_off = all_off and not _on_screen(cell)
	_expect(all_off, "and without the camera following, it would be off screen entirely")
	rig.bounds = kept

	# Put the view back on the real fight, for the checks below.
	_view.frame_cells(_view.fighter_cells())


func _check_combat_sides() -> void:
	print("-- combatants display their side on the board and in the queue")
	await get_tree().process_frame
	await get_tree().process_frame
	var queue := _hud.get_node(^"TurnOrder/Entries") as TurnOrderBar
	var actors: Array[Character] = _combat.turn_order()
	var sides: Array[String] = []
	var found_player_label := false
	var label_areas: Array[Rect2] = []
	for index in actors.size():
		var actor := actors[index]
		var label: Label = _view._side_labels.get(actor)
		var entry := queue.get_child(index) as Control
		var badge := entry.get_node_or_null(^"Side") as Label
		var expected := "Ally" if actor.is_player_side else "Enemy"
		var expected_label := expected
		if actor.is_player_side and actor.data.id == PartyManager.HERO.id:
			expected_label = "%s (You)" % PartyManager.HERO.display_name
			found_player_label = true
		var expected_badge := "A" if actor.is_player_side else "E"
		_expect(
			label != null and label.visible and label.text == expected_label
			and label.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"%s has a visible, click-through %s label" % [actor.name, expected_label]
		)
		_expect(
			badge != null and badge.text == expected_badge
			and queue._tooltip_lines(entry.get_instance_id()).figures.has(expected),
			"the %s's queue entry carries its side in text" % expected
		)
		_expect(label != null and label.theme_type_variation == &"CombatSideLabel"
			and not label.has_theme_font_size_override(&"font_size")
			and label.get_theme_constant(&"outline_size") == 4,
			"the %s label inherits its size and outline from the theme" % expected)
		if label != null and label.visible:
			var area := label.get_rect()
			_expect(not label_areas.any(func(previous: Rect2) -> bool: return area.intersects(previous)),
				"%s's label does not overlap other fighters' labels" % actor.name)
			label_areas.append(area)
		sides.append(expected)
	_expect(sides.has("Ally") and sides.has("Enemy"), "the test exercises both sides")
	_expect(found_player_label, "the test exercises the player identity label")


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
	return _project_to_screen(IsoMetrics.cell_to_world(cell))


func _project_to_screen(world_position: Vector3) -> Vector2:
	var camera := get_viewport().get_camera_3d()
	var projected := camera.unproject_position(world_position)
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


func _check_reachable_highlight_tracks_turn() -> void:
	print("-- reachable cells are highlighted on the player turn")
	var overlay := _view.overlay
	var actor := _combat.current_actor as Character
	var expected: Dictionary[Vector2i, int] = _combat.reachable_cells()
	await get_tree().process_frame
	_expect(overlay.has_layer(CombatView.LAYER_REACH), "the overlay carries a reach layer")
	_expect(
		_same_cell_set(overlay.layer_cells(CombatView.LAYER_REACH), expected.keys()),
		"the reach layer matches CombatManager.reachable_cells() (%d cells)" % expected.size()
	)
	_expect(
		overlay.mesh != null and overlay.mesh.get_surface_count() == 1,
		"and renders as one single-surface mesh, however many layers it is carrying"
	)
	# Through `layer_cells()` rather than by counting triangles: the mesh holds every layer
	# the view has lit, so a vertex count is a claim about the other layers as much as about
	# this one. The set is checked above; the size is what catches a duplicated cell.
	_expect(
		overlay.layer_cells(CombatView.LAYER_REACH).size() == expected.size(),
		"carrying one cell per reachable cell and no duplicates (%d)" % expected.size()
	)
	_expect(not expected.has(actor.cell), "the actor's own cell is not highlighted as a move destination")
	for cell: Vector2i in _view.fighter_cells():
		_expect(
			not overlay.layer_cells(CombatView.LAYER_REACH).has(cell),
			"fighter cell %s is excluded from reachable highlights" % cell
		)

	# Obstacles on the battlefield remove cells from both reachable_cells() and the overlay.
	var probe := Vector2i(actor.cell.x - 1, actor.cell.y)
	if expected.has(probe):
		_battlefield.model.set_terrain(probe, TileType.Id.WALL)
		EventBus.combat_state_changed.emit()
		await get_tree().process_frame
		var blocked_reach: Dictionary[Vector2i, int] = _combat.reachable_cells()
		_expect(
			not blocked_reach.has(probe)
			and not overlay.layer_cells(CombatView.LAYER_REACH).has(probe),
			"adding a wall drops %s from reachable cells and from the overlay" % probe
		)
		_battlefield.model.set_terrain(probe, TileType.Id.FLOOR)
		EventBus.combat_state_changed.emit()
		await get_tree().process_frame

	# Hovering a reachable cell shows a path preview and hover highlight; arming an ability
	# suppresses the walk path preview; clearing hover drops both while keeping reach.
	if not expected.is_empty():
		var target: Vector2i = expected.keys()[0]
		_input.cell_hovered.emit(target)
		await get_tree().process_frame
		_expect(
			overlay.has_layer(CombatView.LAYER_PATH) and overlay.has_layer(CombatView.LAYER_HOVER),
			"hovering a reachable cell adds path preview and hover highlight layers"
		)
		var bar := _hud.get_node("Actions/Bar") as AbilityBar
		for child in bar.get_children():
			if child is AbilityButton:
				(child as AbilityButton).emit_signal("pressed")
				break
		await get_tree().process_frame
		_expect(
			not overlay.has_layer(CombatView.LAYER_PATH) and overlay.has_layer(CombatView.LAYER_REACH),
			"arming an ability hides the walk path preview while keeping move reach visible"
		)
		_hud._on_cancel()
		await get_tree().process_frame
	_input.hover_cleared.emit()
	await get_tree().process_frame
	_expect(
		not overlay.has_layer(CombatView.LAYER_PATH) and not overlay.has_layer(CombatView.LAYER_HOVER),
		"clearing hover drops path and hover layers while keeping reach"
	)
	_expect(overlay.has_layer(CombatView.LAYER_REACH), "reach stays visible after hover clears")


func _check_reachable_highlight_updates_and_clears() -> void:
	print("-- moving re-queries the reach highlight, and non-player turns clear it")
	var overlay := _view.overlay
	var after_move: Dictionary[Vector2i, int] = _combat.reachable_cells()
	_expect(
		_same_cell_set(overlay.layer_cells(CombatView.LAYER_REACH), after_move.keys()),
		"after move_current(), the overlay re-queries the smaller reachable set (%d cells)" % after_move.size()
	)
	if _combat.can_undo_move():
		_combat.undo_move()
		await get_tree().process_frame
		var after_undo: Dictionary[Vector2i, int] = _combat.reachable_cells()
		_expect(
			after_undo.size() > after_move.size()
			and _same_cell_set(overlay.layer_cells(CombatView.LAYER_REACH), after_undo.keys()),
			"undo_move() expands the reachable highlight back (%d cells)" % after_undo.size()
		)
		# Step 1 cell again so the actor still has moves left for subsequent checks.
		var step: Vector2i = after_undo.keys()[0]
		for cell: Vector2i in after_undo:
			if after_undo[cell] == 1:
				step = cell
				break
		_combat.move_current(step)
		await get_tree().process_frame

	# Auto-play party (AI turn) must clear highlights without wiping hover state, so
	# returning player control restores hover/path layers alongside reach.
	var hovered_probe: Vector2i = _combat.reachable_cells().keys()[0]
	_input.cell_hovered.emit(hovered_probe)
	await get_tree().process_frame
	_expect(overlay.has_layer(CombatView.LAYER_HOVER), "hover layer is lit before AI toggle")
	_combat.auto_play_party = true
	EventBus.combat_state_changed.emit()
	await get_tree().process_frame
	_expect(
		not overlay.has_layer(CombatView.LAYER_REACH)
		and not overlay.has_layer(CombatView.LAYER_PATH)
		and not overlay.has_layer(CombatView.LAYER_HOVER),
		"the layers the player decides with clear when auto_play_party takes control"
	)
	# Not cleared with them, on purpose: whose turn it is still has an answer when the
	# fight is playing itself, and that is when a player most wants it.
	_expect(
		overlay.has_layer(CombatView.LAYER_ACTOR),
		"while the turn mark stays lit through a turn the player is not taking"
	)
	_combat.auto_play_party = false
	EventBus.combat_state_changed.emit()
	await get_tree().process_frame
	_expect(
		overlay.has_layer(CombatView.LAYER_REACH) and overlay.has_layer(CombatView.LAYER_HOVER),
		"and return (with hover intact) when player control resumes"
	)
	_input.hover_cleared.emit()
	await get_tree().process_frame


static func _same_cell_set(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for cell: Variant in a:
		if not b.has(cell):
			return false
	return true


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


# -- zoom, follow & snap (#65) -------------------------------------------------------------

func _check_zoom_is_clamped_and_discrete() -> void:
	print("-- zoom is discrete and clamped")
	var rig := _view.rig as CameraRig
	var world_rig := _world.get_node(^"CameraRig") as CameraRig
	var cam := _view.camera()
	_expect(is_equal_approx(rig.zoom, 1.0), "fight starts at 1.0x zoom")

	rig.zoom_by(1)
	_expect(is_equal_approx(rig.zoom, 1.25), "zoom_by(1) steps up by ZOOM_STEP (1.25)")
	_expect(
		is_equal_approx(cam.size, IsoMetrics.ORTHO_WIDTH / 1.25),
		"camera ortho size tracks zoom (%.1f)" % cam.size
	)
	rig.zoom_by(100)
	_expect(is_equal_approx(rig.zoom, CameraRig.ZOOM_MAX), "zoom clamps at ZOOM_MAX (%.2f)" % rig.zoom)
	rig.zoom_by(-100)
	_expect(is_equal_approx(rig.zoom, CameraRig.ZOOM_MIN), "zoom clamps at ZOOM_MIN (%.2f)" % rig.zoom)
	_expect(
		_battlefield.model.rect.size.x >= rig.visible_tiles().x
		and _battlefield.model.rect.size.y >= rig.visible_tiles().y,
		"zooming out expands the floor to cover the wider view (%s)" % _battlefield.model.rect.size
	)
	_expect(
		_view.overlay.model == _battlefield.model,
		"and the reach overlay tracks the expanded floor model"
	)

	rig.zoom = 1.0
	var world_zoom_before: float = world_rig.zoom
	_input.camera_zoom_requested.emit(1)
	_expect(is_equal_approx(rig.zoom, 1.25), "InputController zoom_in drives the active combat rig")
	_expect(
		is_equal_approx(world_rig.zoom, world_zoom_before),
		"while the hidden world rig ignores it"
	)
	_input.camera_zoom_requested.emit(-1)
	_expect(is_equal_approx(rig.zoom, 1.0), "InputController zoom_out steps back to 1.0")
	_view.frame_cells(_view.fighter_cells())


## Turning the view during a fight (#77). The rotate intent reaches every rig the same way
## the zoom intent does, so the hidden world rig has to sit it out, and the lock the turn
## takes has to come back: a leaked one kills world input for the rest of the session and
## `pause` is the only intent that still answers.
func _check_the_view_turns_without_eating_input() -> void:
	print("-- the view turns in 90-degree steps, and gives input back")
	var rig := _view.rig as CameraRig
	var world_rig := _world.get_node(^"CameraRig") as CameraRig
	var focus_before: Vector3 = rig.focus
	var span_before := rig.visible_size()
	var world_yaw_before: int = world_rig.yaw_steps

	_input.camera_rotate_requested.emit(1)
	_expect(rig.is_rotating(), "a rotate intent turns the fight's camera")
	_expect(_input.is_locked(), "and holds world input off while it swings")
	_expect(world_rig.yaw_steps == world_yaw_before, "while the hidden world rig ignores it")
	var deadline := Time.get_ticks_msec() + 3000
	while rig.is_rotating() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_expect(not rig.is_rotating() and rig.yaw_steps == 1, "the turn lands on the next step")
	_expect(not _input.is_locked(), "and the lock comes back, so the fight is still playable")
	_expect(
		rig.visible_size().is_equal_approx(Vector2(span_before.y, span_before.x)),
		"the view swaps the live viewport extents at the new yaw"
	)
	_expect(
		_battlefield.model.rect.size.x >= rig.visible_tiles().x
		and _battlefield.model.rect.size.y >= rig.visible_tiles().y,
		"turning expands the floor to cover the rotated view (%s >= %s)"
		% [_battlefield.model.rect.size, rig.visible_tiles()]
	)
	_expect(_view_is_on_the_board(rig), "the rotated view stays completely on the board")
	_expect(
		_view.overlay.model == _battlefield.model,
		"and the reach overlay tracks the rotated floor model"
	)

	var actor: Character = _combat.turn_order()[0]
	var sprite := actor.visuals.sprite
	for yaw: int in range(4):
		rig.yaw_steps = yaw
		await get_tree().process_frame
		await get_tree().process_frame
		var foot := _project_to_screen(sprite.global_position).round()
		_expect(
			sprite.artwork.visible and sprite.artwork.texture == sprite.texture
			and sprite.artwork.position.is_equal_approx(foot),
			"combat canvas artwork tracks the fighter's feet at camera yaw %d" % yaw
		)
	actor.hide()
	_expect(not sprite.artwork.visible, "hiding a fighter immediately hides its canvas artwork")
	actor.show()

	# Back to where the rest of the contract expects it.
	rig.yaw_steps = 0
	_expect(not rig.is_rotating() and not _input.is_locked(), "assigning the step snaps and takes no lock")
	rig.focus = focus_before
	_view.frame_cells(_view.fighter_cells())


## The pan clamp (#77) against a board that moves under it: `Battlefield` grows the floor as
## the fight wanders, so the bounds the rig clamps to are not the ones it started with.
func _check_the_camera_stays_on_the_board() -> void:
	print("-- the camera stays over the board")
	var rig := _view.rig as CameraRig
	_expect(rig.bounds == _battlefield.model.rect, "the rig clamps to the board it was handed")
	rig.focus = IsoMetrics.cell_to_world(Vector2i(-200, -200))
	_expect(
		_view_is_on_the_board(rig),
		"a focus far off the board is pulled back onto it (%v)" % rig.focus
	)

	# The mutation: without the clamp the same write puts the view in the void, which is the
	# failure `_check_the_frame_is_all_floor` photographs.
	var kept: Rect2i = rig.bounds
	rig.bounds = Rect2i()
	rig.focus = IsoMetrics.cell_to_world(Vector2i(-200, -200))
	_expect(not _view_is_on_the_board(rig), "and only the clamp is what stops it")
	rig.bounds = kept
	_view.frame_cells(_view.fighter_cells())
	_expect(_view_is_on_the_board(rig), "re-framing leaves the whole view over the board")


## Whether every pixel of the view has board under it. The clamp's own promise, stated in
## cells: `Battlefield.view_rect_at` is not the measure here, because it adds an overscan
## cell the clamp deliberately does not reserve.
func _view_is_on_the_board(rig: CameraRig) -> bool:
	if _battlefield.model == null:
		return false
	var half := rig.visible_size() * 0.5
	var board := Rect2(Vector2(_battlefield.model.rect.position), Vector2(_battlefield.model.rect.size))
	var seen := Rect2(Vector2(rig.focus.x, rig.focus.z) - half, half * 2.0)
	# Grown by a thousandth of a cell: the clamp puts the view exactly on the board edge, and
	# `Rect2.encloses` on an exact edge is at the mercy of the last bit of the subtraction.
	return board.grow(0.001).encloses(seen)


func _check_wide_roster_fits_and_picks() -> void:
	print("-- wide rosters zoom to fit and keep accurate picking")
	var rig := _view.rig as CameraRig
	var cam := _view.camera()
	var wide: Array[Vector2i] = [Vector2i(0, 0), Vector2i(26, 0), Vector2i(13, 18)]
	_view.frame_cells(wide)
	_expect(rig.zoom < 1.0, "a 27x19 roster zooms out (%.2fx)" % rig.zoom)
	_expect(cam.size > IsoMetrics.ORTHO_WIDTH, "camera ortho size grew to fit (%.1f)" % cam.size)
	for cell: Vector2i in wide:
		_expect(_on_screen(cell), "wide fighter at %s is on screen" % cell)
		_expect(_battlefield.model.is_walkable(cell), "and has floor under it")
		var picked: Variant = _input._cell_at_screen(_screen_position(cell))
		_expect(picked == cell, "zoomed picking over %s resolves to %s" % [cell, picked])
	_expect(
		_battlefield.model.rect.size.x >= rig.visible_tiles().x
		and _battlefield.model.rect.size.y >= rig.visible_tiles().y,
		"floor covers the zoomed-out view (%s >= %s)"
		% [_battlefield.model.rect.size, rig.visible_tiles()]
	)
	_expect(
		_battlefield.model.occupied_cells().is_empty(),
		"battlefield stays terrain-only after zoomed framing"
	)
	var high_up := IsoMetrics.world_to_cell(rig.focus) + Vector2i(0, -8)
	_expect(_on_screen(high_up), "off-center cell %s is in zoomed view" % high_up)
	_expect(
		_input._cell_at_screen(_screen_position(high_up)) == high_up,
		"and picks accurately under zoom"
	)
	var raw := cam.unproject_position(IsoMetrics.cell_to_world(high_up))
	_expect(
		_input._cell_at_screen(raw) != high_up,
		"whereas skipping stretch correction still picks wrong (%s)" % _input._cell_at_screen(raw)
	)

	rig.zoom = CameraRig.ZOOM_MAX
	var zoomed_in_target := IsoMetrics.world_to_cell(rig.focus) + Vector2i(0, -2)
	_expect(
		_input._cell_at_screen(_screen_position(zoomed_in_target)) == zoomed_in_target,
		"cell picking also works zoomed in at %.2fx" % rig.zoom
	)
	_expect(
		not rig.zoom_to_fit(Vector2i(100, 100)) and is_equal_approx(rig.zoom, CameraRig.ZOOM_MIN),
		"an oversized 100x100 roster clamps zoom_to_fit at ZOOM_MIN"
	)

	_view.frame_cells(_view.fighter_cells())
	_expect(is_equal_approx(rig.zoom, 1.0), "re-framing normal fight restores 1.0x zoom")


## The camera leans heavily on whoever is acting, so a new turn moves the view toward them
func _check_turns_pan_to_the_actor() -> void:
	print("-- a new turn moves the view toward whoever is acting")
	var rig := _view.rig as CameraRig
	var actor := _combat.current_actor as Character
	var enemy := _other_fighter(actor)
	EventBus.turn_started.emit(enemy)
	await get_tree().process_frame
	_expect(rig.follow_target() == _view.anchor, "the camera follows the fight's anchor")
	var deadline := Time.get_ticks_msec() + roundi(PATIENCE_SEC * 1000.0)
	while rig.is_panning() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_expect(
		rig.focus.is_equal_approx(_view.anchor.global_position)
		and rig.focus.distance_to(enemy.global_position) < rig.focus.distance_to(actor.global_position),
		"and settles nearer the fighter whose turn it is"
	)
	EventBus.turn_started.emit(_combat.current_actor)
	await get_tree().process_frame


func _check_damped_follow_tracks_walking_fighter() -> void:
	print("-- damped follow keeps walking fighters in view")
	var rig := _view.rig as CameraRig
	var actor := _combat.current_actor as Character
	var enemy := _other_fighter(actor)
	if actor == null or enemy == null:
		_fail("missing fighters for follow check")
		return

	# Place Hero to the right and let one frame settle.
	var start_cell := Vector2i(8, 0)
	var dest_cell := Vector2i(11, 0)
	actor.cell = start_cell
	await get_tree().process_frame
	var focus_before: Vector3 = rig.focus

	var saved_step_sec: float = actor.seconds_per_step
	actor.seconds_per_step = 0.05
	var route: Array[Vector2i] = [Vector2i(8, 0), Vector2i(9, 0), Vector2i(10, 0), dest_cell]
	actor.walk_path(route)

	var saw_intermediate := false
	var target_x: float = IsoMetrics.cell_to_world(dest_cell).x
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if rig.focus.x > focus_before.x + 0.01 and rig.focus.x < target_x - 0.5:
			saw_intermediate = true
		if actor.cell == dest_cell and not rig.is_panning() and _on_screen(dest_cell):
			break

	actor.seconds_per_step = saved_step_sec
	_expect(saw_intermediate, "walking past edge margin damps smoothly instead of snapping")
	_expect(_on_screen(dest_cell), "followed walker at %s stays on screen" % dest_cell)
	_expect(
		_battlefield.model.rect.encloses(Battlefield.view_rect_at(rig.focus, rig.visible_tiles())),
		"floor expanded to cover the panned camera view"
	)
	_expect(
		_input._cell_at_screen(_screen_position(dest_cell)) == dest_cell,
		"cell picking stays accurate after panning (%s)" % dest_cell
	)

	# Verify CombatManager.move_current crossing the edge margin also damps rather than snaps.
	var saved_moves: int = actor.moves_left
	actor.moves_left = 12
	var move_dest := Vector2i(21, 0)
	_battlefield.ensure_covers(IsoMetrics.cell_to_world(move_dest), rig.visible_tiles())
	var animator := _combat.get_node_or_null(^"CombatAnimator") as CombatAnimator
	var saved_anim_step: float = animator.step_seconds if animator != null else 0.0
	if animator != null:
		animator.step_seconds = 0.02
	var focus_before_move: float = rig.focus.x
	var moved_ok: bool = _combat.move_current(move_dest)
	var move_target_x: float = IsoMetrics.cell_to_world(move_dest).x
	deadline = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and rig.focus.x <= focus_before_move + 0.01:
		await get_tree().process_frame
	_expect(
		moved_ok and rig.focus.x > focus_before_move + 0.01
		and rig.focus.x < move_target_x - 0.5,
		"CombatManager.move_current past safe edge damps smoothly (%.2f)" % rig.focus.x
	)
	deadline = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and ((animator != null and animator.is_playing()) or rig.is_panning() or not _on_screen(move_dest)):
		await get_tree().process_frame
	if animator != null:
		animator.step_seconds = saved_anim_step
	_expect(_on_screen(move_dest), "move_current destination %s settles on screen" % move_dest)
	actor.moves_left = saved_moves

	# Now switch turns to an out-of-view enemy and confirm turn_started damps to it.
	var far_left := Vector2i(-14, 0)
	enemy.cell = far_left
	var focus_right: float = rig.focus.x
	EventBus.turn_started.emit(enemy)
	await get_tree().process_frame
	_expect(
		rig.focus.x < focus_right - 0.01 and rig.focus.x > IsoMetrics.cell_to_world(far_left).x + 1.0,
		"turn_started toward distant fighter begins a damped pan (%.2f)" % rig.focus.x
	)
	deadline = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and (rig.is_panning() or not _on_screen(far_left)):
		await get_tree().process_frame
	_expect(_on_screen(far_left), "distant active fighter at %s is brought on screen" % far_left)


func _check_teleport_snaps_instantly() -> void:
	print("-- external cell teleport snaps camera without tweening")
	var rig := _view.rig as CameraRig
	var actor := _combat.current_actor as Character
	var enemy := _other_fighter(actor)
	if actor == null or enemy == null:
		_fail("missing fighters for teleport check")
		return

	# Ensure enemy is the active tracked actor, settled for one frame, then jump externally.
	EventBus.turn_started.emit(enemy)
	await get_tree().process_frame
	var teleport_cell := Vector2i(40, 40)
	enemy.cell = teleport_cell
	await get_tree().process_frame
	_expect(
		not rig.is_panning() and rig.focus.is_equal_approx(_view.anchor.global_position),
		"CombatView snapped in one frame to the fight's new middle (%v)" % rig.focus
	)
	_expect(_on_screen(teleport_cell), "teleported fighter is immediately on screen")
	_expect(_battlefield.model.is_walkable(teleport_cell), "with floor under it")

	# Direct CameraRig.follow(): smooth motion damps, sudden cell jump snaps.
	var probe_rig := CameraRig.new()
	var probe_cam := Camera3D.new()
	probe_cam.name = "Camera3D"
	probe_rig.add_child(probe_cam)
	var probe := Character.new()
	add_child(probe_rig)
	add_child(probe)
	probe.cell = Vector2i(2, 2)
	probe_rig.follow(probe, true)
	_expect(
		probe_rig.focus.is_equal_approx(IsoMetrics.cell_to_world(Vector2i(2, 2))),
		"CameraRig.follow(..., true) snaps on initial attach"
	)
	probe.position += Vector3(0.5, 0.0, 0.0)
	await get_tree().process_frame
	_expect(
		probe_rig.focus.x > 2.51 and probe_rig.focus.x < 2.99,
		"CameraRig.follow damps small steps (%.3f)" % probe_rig.focus.x
	)
	var jump_cell := Vector2i(-25, -25)
	probe.cell = jump_cell
	await get_tree().process_frame
	_expect(
		probe_rig.focus.is_equal_approx(IsoMetrics.cell_to_world(jump_cell)),
		"CameraRig.follow snaps immediately on teleport jump"
	)
	probe.queue_free()
	probe_rig.queue_free()

	# Restore clean starting positions before the rendered-frame check.
	actor.cell = Vector2i(0, 1)
	enemy.cell = Vector2i(0, 3)
	_view.frame_cells(_view.fighter_cells())
	EventBus.turn_started.emit(actor)
	await get_tree().process_frame


func _check_pause_and_terrain_preservation() -> void:
	print("-- pause round-trip preserves view, and ensure_covers preserves walls")
	var rig := _view.rig as CameraRig
	var actor := _combat.current_actor as Character
	var enemy := _other_fighter(actor)
	if actor == null or enemy == null:
		_fail("missing fighters for pause/terrain check")
		return

	# Non-floor terrain on the battlefield must survive board expansion, and reach must refresh.
	var wall_cell := actor.cell + Vector2i(1, 0)
	_battlefield.model.set_terrain(wall_cell, TileType.Id.WALL)
	_battlefield.ensure_covers(IsoMetrics.cell_to_world(Vector2i(30, 0)), rig.visible_tiles())
	await get_tree().process_frame
	_expect(
		_battlefield.model.terrain_at(wall_cell) == TileType.Id.WALL,
		"ensure_covers() preserves existing wall terrain at %s" % wall_cell
	)
	_expect(
		_view.overlay.model == _battlefield.model
		and not _view.overlay.layer_cells(CombatView.LAYER_REACH).has(wall_cell),
		"and the reach overlay stays synced and excludes that preserved wall"
	)

	# Restoring default framing + zoom, then pausing and resuming must not reset zoom or tracking.
	_battlefield.model.set_terrain(wall_cell, TileType.Id.FLOOR)
	_view.frame_cells(_view.fighter_cells())
	EventBus.turn_started.emit(actor)
	await get_tree().process_frame
	rig.zoom = 1.25
	# A new turn pans the camera to the fight's middle, so let it arrive first
	var settle := Time.get_ticks_msec() + roundi(PATIENCE_SEC * 1000.0)
	while rig.is_panning() and Time.get_ticks_msec() < settle:
		await get_tree().process_frame
	var focus_before_pause := rig.focus
	var hover_target: Vector2i = _combat.reachable_cells().keys()[0]
	_input.cell_hovered.emit(hover_target)
	await get_tree().process_frame
	_expect(
		_view.overlay.has_layer(CombatView.LAYER_HOVER)
		and _view.overlay.has_layer(CombatView.LAYER_PATH),
		"hover and path highlights are lit before pausing"
	)
	GameManager.request_pause()
	_input.hover_cleared.emit()
	await get_tree().process_frame
	_expect(
		not _view.overlay.has_layer(CombatView.LAYER_HOVER)
		and not _view.overlay.has_layer(CombatView.LAYER_PATH),
		"hover and path highlights clear when hover_cleared fires during PAUSE"
	)
	GameManager.resume_from_pause()
	await get_tree().process_frame
	_expect(
		not _view.overlay.has_layer(CombatView.LAYER_HOVER)
		and not _view.overlay.has_layer(CombatView.LAYER_PATH),
		"and stay cleared after PAUSE -> COMBAT resume"
	)
	_expect(
		is_equal_approx(rig.zoom, 1.25) and rig.focus.is_equal_approx(focus_before_pause),
		"PAUSE -> COMBAT keeps custom zoom and focus intact"
	)
	var saved_moves: int = actor.moves_left
	var far_step := Vector2i(15, 1)
	# Enough budget to actually reach it: `move_current` refuses a route longer than
	# `moves_left`, and a refused move would pass this check for the wrong reason.
	actor.moves_left = roundi(actor.cell.distance_to(far_step)) + 4
	_battlefield.ensure_covers(IsoMetrics.cell_to_world(far_step), rig.visible_tiles())
	var animator := _combat.get_node_or_null(^"CombatAnimator") as CombatAnimator
	var saved_anim_step: float = animator.step_seconds if animator != null else 0.0
	if animator != null:
		animator.step_seconds = 0.02
	var walked: bool = _combat.move_current(far_step)
	var deadline := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < deadline and not rig.is_panning():
		await get_tree().process_frame
	_expect(
		walked and rig.is_panning() and is_equal_approx(rig.zoom, 1.25),
		"active actor tracking and zoom still work after unpausing"
	)
	if animator != null:
		animator.step_seconds = saved_anim_step
	actor.moves_left = saved_moves
	actor.cell = Vector2i(0, 1)
	enemy.cell = Vector2i(0, 3)
	EventBus.combat_state_changed.emit()
	_view.frame_cells(_view.fighter_cells())
	EventBus.turn_started.emit(actor)
	await get_tree().process_frame


## Whose turn it is, on the board. The marker that said this used to be `UnitMover`'s, on a
## node under `World` -- which `Main` hides and process-disables for the length of a fight,
## so it said it where nobody could see it (#68). It is a layer on the battlefield overlay
## now, above the hover layer, because a mouse resting on the acting fighter's own cell must
## not paint over the answer to who is acting.
func _check_the_turn_mark_is_lit() -> void:
	print("-- the board says whose turn it is")
	var overlay := _view.overlay
	var actor := _combat.current_actor as Character
	if actor == null:
		_fail("no actor for the turn mark to be on")
		return
	await get_tree().process_frame
	_expect(overlay.has_layer(CombatView.LAYER_ACTOR), "the overlay carries a turn mark")
	var marked: Array[Vector2i] = overlay.layer_cells(CombatView.LAYER_ACTOR)
	_expect(
		marked.size() == 1 and marked[0] == actor.cell,
		"on the acting fighter's cell (%s) and on no other: %s" % [actor.cell, str(marked)]
	)
	_expect(overlay.mesh != null, "and it is drawn, not only recorded")
	_expect(
		CombatView.PRIORITY_ACTOR > CombatView.PRIORITY_HOVER,
		"over the hover layer rather than under it"
	)

	# The mutation: a mark painted once when the fight was framed would stay on the cell the
	# fighter started the turn on.
	actor.moves_left = maxi(actor.moves_left, 2)
	EventBus.combat_state_changed.emit()
	await get_tree().process_frame
	var step: Vector2i = actor.cell
	for cell: Vector2i in _combat.reachable_cells():
		step = cell
		break
	if step == actor.cell:
		_fail("the actor had nowhere to step, so the mark could not be seen following it")
		return
	var walked: bool = _combat.move_current(step)
	await get_tree().process_frame
	_expect(walked and actor.cell == step, "the actor steps to %s" % step)
	var moved: Array[Vector2i] = overlay.layer_cells(CombatView.LAYER_ACTOR)
	_expect(
		moved.size() == 1 and moved[0] == step,
		"and the mark goes with it rather than staying behind: %s" % [moved]
	)


func _other_fighter(actor: Character) -> Character:
	for fighter: Character in _combat.turn_order():
		if fighter != actor and not fighter.is_knocked_out():
			return fighter
	return null


func _check_combat_lighting_parity() -> void:
	print("-- combat lighting parity (backdrop, sunlight, environment, and IsoSprite3D)")
	var world_lighting := _world.get_node_or_null(^"WorldLighting") as WorldEnvironment
	var combat_lighting := _combat.get_node_or_null(^"CombatLighting") as WorldEnvironment
	_expect(
		combat_lighting != null and world_lighting != null
		and combat_lighting.environment != null
		and combat_lighting.environment == world_lighting.environment,
		"Combat/CombatLighting shares the active DayNightCycle Environment with WorldLighting"
	)
	if combat_lighting != null and combat_lighting.environment != null:
		_expect(
			combat_lighting.environment.fog_enabled
			and is_zero_approx(combat_lighting.environment.fog_density),
			"combat environment keeps shader depth fog enabled without distance fog"
		)

	var world_sun := _world.get_node_or_null(^"SunLight") as DirectionalLight3D
	var combat_sun := _combat.get_node_or_null(^"SunLight") as DirectionalLight3D
	_expect(
		combat_sun != null and world_sun != null
		and combat_sun.shadow_enabled and combat_sun.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL
		and combat_sun.rotation_degrees.is_equal_approx(world_sun.rotation_degrees)
		and combat_sun.light_color.is_equal_approx(world_sun.light_color)
		and is_equal_approx(combat_sun.light_energy, world_sun.light_energy),
		"Combat/SunLight matches World/SunLight orientation, color, energy, and shadow setup"
	)

	var renderer := _combat.get_node_or_null(^"GridRenderer") as GridRenderer
	var backdrop := renderer.get_node_or_null(^"DungeonBackdrop") as MeshInstance3D if renderer != null else null
	var backdrop_mat := backdrop.material_override as ShaderMaterial if backdrop != null else null
	_expect(
		backdrop != null and backdrop.visible
		and backdrop.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and backdrop.position.y < -IsoMetrics.CELL
		and backdrop_mat != null and backdrop_mat.shader != null
		and backdrop_mat.shader.resource_path.ends_with("dungeon_backdrop.gdshader"),
		"Combat/GridRenderer/DungeonBackdrop renders the skybox behind board edges without casting shadows"
	)

	var r_mat := renderer.material_override as ShaderMaterial if renderer != null else null
	var r_tex := r_mat.get_shader_parameter(&"occluder_tex") as ImageTexture if r_mat != null else null
	_expect(
		r_mat != null and r_tex != null and Vector2i(r_tex.get_size()) == _battlefield.model.rect.size
		and int(r_mat.get_shader_parameter(&"torch_count")) > 0,
		"Combat/GridRenderer receives active occluder_tex and torches"
	)

	var animator := _combat.get_node_or_null(^"CombatAnimator") as CombatAnimator
	var anim_deadline := Time.get_ticks_msec() + 2000
	while animator != null and animator.is_playing() and Time.get_ticks_msec() < anim_deadline:
		await get_tree().process_frame
	await get_tree().process_frame

	var actor := _combat.current_actor as Character
	var sprite := actor.visuals.sprite if actor != null and actor.visuals != null else null
	var sprite_mat := sprite.artwork.material as ShaderMaterial if sprite != null and sprite.artwork != null else null
	_expect(sprite_mat != null, "combatant IsoSprite3D has a ShaderMaterial")
	if sprite_mat != null:
		var expected_rect := Vector4(
			float(_battlefield.model.rect.position.x) * IsoMetrics.CELL,
			float(_battlefield.model.rect.position.y) * IsoMetrics.CELL,
			float(_battlefield.model.rect.size.x) * IsoMetrics.CELL,
			float(_battlefield.model.rect.size.y) * IsoMetrics.CELL
		)
		_expect(
			int(sprite_mat.get_shader_parameter(&"torch_count")) == ShaderLighting.get_torch_count()
			and int(sprite_mat.get_shader_parameter(&"torch_count")) > 0
			and sprite_mat.get_shader_parameter(&"occluder_tex") == ShaderLighting.get_occluder_texture()
			and (sprite_mat.get_shader_parameter(&"grid_rect") as Vector4).is_equal_approx(expected_rect),
			"IsoSprite3D material tracks active ShaderLighting torches, occluder_tex, and grid_rect"
		)
		_expect(
			(sprite_mat.get_shader_parameter(&"sprite_origin") as Vector3).is_equal_approx(sprite.global_position)
			and is_equal_approx(float(sprite_mat.get_shader_parameter(&"px_per_unit")), IsoMetrics.PX_PER_UNIT)
			and (sprite_mat.get_shader_parameter(&"body_size_px") as Vector2).is_equal_approx(Vector2(sprite.footprint_px())),
			"IsoSprite3D pushes world-space origin, px_per_unit, and body_size_px to combat_sprite.gdshader"
		)
		var saved_quality := ShaderLighting.get_march_quality()
		var test_quality := 1 if saved_quality != 1 else 2
		ShaderLighting.set_march_quality(test_quality)
		_expect(
			int(sprite_mat.get_shader_parameter(&"march_quality")) == test_quality,
			"IsoSprite3D subscribes to ShaderLighting updates (march_quality -> %d)" % test_quality
		)
		ShaderLighting.set_march_quality(saved_quality)

	if DisplayServer.get_name() == "headless":
		print("-- IsoSprite3D rendered lighting checks: skipped (headless)")
	else:
		await _check_iso_sprite_rendered_lighting()


func _check_iso_sprite_rendered_lighting() -> void:
	var day_night := _main.get_node_or_null(^"DayNightCycle") as DayNightCycle
	var saved_dn_mode := day_night.process_mode if day_night != null else Node.PROCESS_MODE_INHERIT
	if day_night != null:
		day_night.process_mode = Node.PROCESS_MODE_DISABLED

	var saved_grid := ShaderLighting.active_grid()
	var saved_quality := ShaderLighting.get_march_quality()

	var vp := SubViewport.new()
	vp.size = Vector2i(128, 128)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	var world := World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	world.environment = env
	vp.world_3d = world
	add_child(vp)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.size = 3.0
	cam.near = 0.05
	cam.far = 100.0
	cam.position = Vector3(1.5, 10.0, 11.5)
	cam.rotation = Vector3(deg_to_rad(-45.0), 0.0, 0.0)
	vp.add_child(cam)

	# 32x32 card with a 4px transparent margin so ALPHA == 0 can be verified inside the quad.
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	for y: int in range(4, 28):
		for x: int in range(4, 28):
			img.set_pixel(x, y, Color(0.6, 0.6, 0.6, 1.0))
	var sprite_tex := ImageTexture.create_from_image(img)

	var iso := IsoSprite3D.new()
	iso.position = Vector3(1.5, 0.0, 1.5)
	iso.texture = sprite_tex
	iso.hframes = 1
	iso.vframes = 1
	iso.body_px = Rect2i()
	vp.add_child(iso)

	var probe_grid := GridModel.new(Rect2i(0, 0, 4, 3), TileType.Id.FLOOR)
	probe_grid.set_terrain(Vector2i(2, 1), TileType.Id.WALL)
	ShaderLighting.set_grid(probe_grid)
	ShaderLighting.set_torches([], [])
	ShaderLighting.set_march_quality(2)

	# 1) Directional sun color & procedural normal shaping (+X sun lights +X side brighter).
	var iso_mat := iso.artwork.material as ShaderMaterial
	iso_mat.set_shader_parameter(&"shape", 1.0)
	iso_mat.set_shader_parameter(&"rim_strength", 0.0)
	RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_SUN_HEIGHT_PARAMETER, 0.5)
	RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_SUN_DIRECTION_PARAMETER, Vector3(1.0, 0.0, 0.0))
	RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_SUN_LIGHT_PARAMETER, Vector4(1.0, 1.0, 1.0, 1.0))
	RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_AMBIENT_PARAMETER, Vector3.ZERO)
	await _settle_frame()
	var side_img := vp.get_texture().get_image()
	var left_px := side_img.get_pixel(50, 44)
	var right_px := side_img.get_pixel(78, 44)
	_expect(
		right_px.r > left_px.r + 0.06,
		"IsoSprite3D procedural normal makes +X side brighter (%.3f) than -X side (%.3f)" % [right_px.r, left_px.r]
	)
	iso_mat.set_shader_parameter(&"shape", 0.55)
	iso_mat.set_shader_parameter(&"rim_strength", 0.14)

	# Blue directional sun tints the combat sprite blue.
	RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_SUN_DIRECTION_PARAMETER, Vector3(0.0, 0.34, 0.94))
	RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_SUN_LIGHT_PARAMETER, Vector4(0.2, 0.3, 1.0, 1.0))
	await _settle_frame()
	var blue_px := vp.get_texture().get_image().get_pixel(64, 44)
	_expect(
		blue_px.b > blue_px.r + 0.15,
		"IsoSprite3D responds to dungeon_sky_sun_light color (%s)" % blue_px
	)

	# 2) Warm torch lighting with wall occlusion (march_quality=2 vs 0).
	RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_SUN_LIGHT_PARAMETER, Vector4.ZERO)
	var occluded_torch := IsoMetrics.cell_to_world(Vector2i(3, 1)) + Vector3(0.0, 0.85, 0.0)
	ShaderLighting.set_torches(
		[Vector4(occluded_torch.x, occluded_torch.y, occluded_torch.z, 5.0)],
		[Vector4(1.0, 0.45, 0.1, 1.5)]
	)
	ShaderLighting.set_march_quality(2)
	await _settle_frame()
	var blocked_px := vp.get_texture().get_image().get_pixel(64, 44)

	ShaderLighting.set_march_quality(0)
	await _settle_frame()
	var unblocked_px := vp.get_texture().get_image().get_pixel(64, 44)
	_expect(
		unblocked_px.r > 0.25 and unblocked_px.r > unblocked_px.b + 0.15
		and blocked_px.r < unblocked_px.r - 0.15,
		"IsoSprite3D receives warm torch light (%.3f) and occludes behind walls (%.3f)"
		% [unblocked_px.r, blocked_px.r]
	)

	# 3) hit_flash overrides torch/sun shading cleanly while keeping ALPHA == 0 transparent.
	iso_mat.set_shader_parameter(&"flash_color", Color(0.2, 1.0, 0.3))
	iso_mat.set_shader_parameter(&"hit_flash", 1.0)
	await _settle_frame()
	var flash_img := vp.get_texture().get_image()
	var flash_px := flash_img.get_pixel(64, 44)
	var transparent_px := flash_img.get_pixel(45, 25)
	_expect(
		flash_px.g > 0.85 and flash_px.r < 0.35,
		"IsoSprite3D hit_flash overrides lighting with flash_color (%s)" % flash_px
	)
	_expect(
		transparent_px.r < 0.02 and transparent_px.g < 0.02 and transparent_px.b < 0.02,
		"IsoSprite3D transparent texels (ALPHA == 0) stay transparent during hit_flash (%s)" % transparent_px
	)

	vp.queue_free()
	await get_tree().process_frame

	ShaderLighting.set_march_quality(saved_quality)
	ShaderLighting.set_grid(saved_grid)
	if day_night != null:
		day_night.process_mode = saved_dn_mode
		day_night._apply_lighting()
	else:
		RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_SUN_HEIGHT_PARAMETER, 0.0)
		RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_SUN_DIRECTION_PARAMETER, Vector3.UP)
		RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_SUN_LIGHT_PARAMETER, Vector4.ZERO)
		RenderingServer.global_shader_parameter_set(DayNightCycle.SKY_AMBIENT_PARAMETER, Vector3.ONE)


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
	await _settle_frame()

	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		_fail("viewport returned an empty image")
		material.set_shader_parameter(&"atlas", shipped)
		return

	var reach: Dictionary[Vector2i, int] = _combat.reachable_cells()
	var probe_cell: Variant = _find_clear_floor_cell(reach)
	if probe_cell == null:
		_fail("found no clear on-screen floor cell to sample the void background colour")
	else:
		var sample_cell: Vector2i = probe_cell
		var saved_terrain := _battlefield.model.terrain_at(sample_cell)
		# Sample the true rendered background off a temporarily punched void cell instead of
		# hardcoding a clear colour: fog and tonemapping shift the sky pass away from the
		# raw Environment literal.
		_battlefield.model.set_terrain(sample_cell, TileType.Id.VOID)
		await _settle_frame()
		var probe_image: Image = get_viewport().get_texture().get_image()
		var sample_pos := _screen_position(sample_cell)
		var background := _pixel_at(probe_image, sample_pos)
		var floor_px := _pixel_at(image, sample_pos)
		_battlefield.model.set_terrain(sample_cell, saved_terrain)
		await _settle_frame()

		_expect(
			not _is_background(floor_px, background),
			"floor at %s renders distinct from sampled void background (%s vs %s)"
			% [sample_cell, floor_px, background]
		)
		var void_pixels := 0
		for y: int in image.get_height():
			for x: int in image.get_width():
				if _is_background(image.get_pixel(x, y), background):
					void_pixels += 1
		_expect(
			void_pixels == 0,
			"floor under every pixel of the view, no background showing (%d pixels)" % void_pixels
		)

	if not reach.is_empty():
		var reach_cell: Variant = null
		for candidate_reach: Vector2i in reach:
			var pos := _screen_position(candidate_reach)
			if _on_screen(candidate_reach) and pos.y > 80.0 and pos.y < 360.0:
				reach_cell = candidate_reach
				break
		if reach_cell != null:
			var chosen: Vector2i = reach_cell
			var parity := posmod(chosen.x + chosen.y, 2)
			var far_cell: Variant = _find_clear_floor_cell(reach, parity)
			if far_cell != null:
				var reach_px := _pixel_at(image, _screen_position(chosen))
				var far_px := _pixel_at(image, _screen_position(far_cell))
				_expect(
					reach_px.b > far_px.b + 0.05,
					"reachable cell %s renders tinted over the floor (blue %.2f vs far %s %.2f)"
					% [chosen, reach_px.b, far_cell, far_px.b]
				)
	image.save_png(OUT_PATH)
	print("  frame saved to ", ProjectSettings.globalize_path(OUT_PATH))
	material.set_shader_parameter(&"atlas", shipped)


func _settle_frame() -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _find_clear_floor_cell(reach: Dictionary[Vector2i, int], required_parity: int = -1) -> Variant:
	var actor := _combat.current_actor as Character
	var hover_cells := _view.overlay.layer_cells(CombatView.LAYER_HOVER)
	var path_cells := _view.overlay.layer_cells(CombatView.LAYER_PATH)
	var board_rect := _battlefield.model.rect
	for y: int in range(board_rect.position.y, board_rect.end.y):
		for x: int in range(board_rect.position.x, board_rect.end.x):
			var candidate := Vector2i(x, y)
			if reach.has(candidate) or _hud.occupant_of(candidate) != null:
				continue
			if actor != null and candidate == actor.cell:
				continue
			if _battlefield.model.terrain_at(candidate) != TileType.Id.FLOOR:
				continue
			if hover_cells.has(candidate) or path_cells.has(candidate):
				continue
			if required_parity >= 0 and posmod(candidate.x + candidate.y, 2) != required_parity:
				continue
			if _on_screen(candidate):
				var pos := _screen_position(candidate)
				if pos.y > 80.0 and pos.y < 360.0:
					return candidate
	return null


static func _is_background(color: Color, background: Color) -> bool:
	return (absf(color.r - background.r) <= BACKGROUND_TOLERANCE
			and absf(color.g - background.g) <= BACKGROUND_TOLERANCE
			and absf(color.b - background.b) <= BACKGROUND_TOLERANCE)


static func _pixel_at(image: Image, screen: Vector2) -> Color:
	var scale: float = image.get_width() / float(IsoMetrics.VIEW_PX.x)
	var px := Vector2i(
		clampi(roundi(screen.x * scale), 0, image.get_width() - 1),
		clampi(roundi(screen.y * scale), 0, image.get_height() - 1),
	)
	return image.get_pixelv(px)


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
	_expect(_view._side_labels.is_empty(), "and the fighter labels are removed")
	_expect(
		not _view.overlay.has_layer(CombatView.LAYER_REACH)
		and not _view.overlay.has_layer(CombatView.LAYER_ACTOR)
		and _view.overlay.mesh == null
		and _view.overlay.model == null,
		"and the overlay -- reach, turn mark and all -- is cleared on leaving combat"
	)
	_view._hovered_cell = Vector2i(1, 1)
	_view.overlay.show_cells(&"_hover_probe", [Vector2i(0, 0)] as Array[Vector2i], Color.WHITE)
	EventBus.cell_hover_cleared.emit()
	_expect(
		_view._hovered_cell == null and _view.overlay.mesh == null and _view.overlay._rebuild_queued,
		"cell_hover_cleared in EXPLORATION clears _hovered_cell without calling overlay.rebuild()"
	)
	_view._refresh_hover_layers()
	_expect(
		_view.overlay.mesh == null and _view.overlay._rebuild_queued,
		"_refresh_hover_layers() does no rebuild work outside combat"
	)
	_view.overlay.clear_all()
	_expect(
		not _view.overlay.has_layer(&"_hover_probe") and _view.overlay.mesh == null,
		"probe cleared cleanly after exploration hover check"
	)
	var cell := Vector2i(5, 5)
	_expect(_clicks_on(cell) == 1, "so an exploration click is resolved once, not twice")
	var cursor := _combat.get_node(^"CellCursor") as CellCursor
	_expect(
		cursor.active_state == GameManager.State.COMBAT,
		"combat CellCursor is gated to GameManager.State.COMBAT"
	)
	_battlefield.take_board([cell] as Array[Vector2i])
	_expect(
		_clicks_on(cell) == 1,
		"even with a board present in EXPLORATION, active_state gating keeps the combat cursor quiet"
	)
	# The mutation: without active_state gating, a board left standing between fights is a
	# second cursor answering for cells nobody is fighting over.
	cursor.active_state = -1
	_expect(_clicks_on(cell) == 2, "whereas an ungated cursor on a standing board would answer as well")
	cursor.active_state = GameManager.State.COMBAT
	_battlefield.clear_board()
	EventBus.grid_ready.emit(tiles.model)


func _check_in_place_combat_view() -> void:
	print("-- in-place combat view (world grid, camera, zoom restore, blocked hover preview)")
	var tiles := _world.get_node(^"TileController") as TileController
	var world_rig := _world.get_node(^"CameraRig") as CameraRig
	var world_cam := world_rig.get_node(^"Camera3D") as Camera3D
	var combat_rig := _combat.get_node(^"CameraRig") as CameraRig

	var dungeon := DungeonData.new()
	for y in range(10):
		for x in range(12):
			dungeon.walkable_cells.append(Vector2i(x, y))
	dungeon.player_spawn = Vector2i(2, 4)
	dungeon.encounter_cells = [Vector2i(9, 7)]
	GameManager.load_dungeon(dungeon)
	await get_tree().process_frame
	await get_tree().process_frame

	world_rig.zoom = 1.5
	var blocker_cell := Vector2i(3, 4)
	var hover_target := Vector2i(4, 4)
	var payload := EncounterData.with_cells(
		EncounterData.slime_default().to_dict(),
		[Vector2i(2, 4)] as Array[Vector2i],
		[Vector2i(9, 7)] as Array[Vector2i],
		[blocker_cell] as Array[Vector2i],
	)

	EventBus.encounter_started.emit(payload)
	var deadline := Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if not GameManager.is_state(GameManager.State.COMBAT):
			_fail("in-place fight ended before a player turn arrived")
			return
		var actor := _combat.current_actor as Character
		if actor != null and actor.is_player_side and _view._framed:
			break

	_expect(_combat.in_place, "CombatManager enters in_place mode")
	_expect(Pathfinder.get_grid() == tiles.model, "Pathfinder.get_grid() stays on the world grid")
	_expect(_battlefield.model == null, "Battlefield keeps no arena board in place")
	_expect(get_viewport().get_camera_3d() == world_cam, "World/CameraRig/Camera3D remains current")
	_expect(is_equal_approx(world_rig.zoom, 1.0), "framing an in-place fight resets zoom to fit (1.0)")
	_expect(_view.cursor.grid_override == tiles.model, "combat CellCursor overrides to world grid")
	_expect(_view.overlay.model == tiles.model, "combat GridOverlay binds to world grid")
	_expect(_view._hit_feedback != null and _view._hit_feedback.camera_rig == world_rig,
		"HitFeedback follows World/CameraRig during in-place fight")

	# Hover path preview must route around blocked_cells (NPC / idle-hostile cells).
	_input.cell_hovered.emit(hover_target)
	await get_tree().process_frame
	var path_cells := _view.overlay.layer_cells(CombatView.LAYER_PATH)
	var reach_cells := _view.overlay.layer_cells(CombatView.LAYER_REACH)
	_expect(
		_view.overlay.has_layer(CombatView.LAYER_PATH)
		and not path_cells.has(blocker_cell)
		and not reach_cells.has(blocker_cell),
		"hover path preview and reach avoid blocked_cells %s" % blocker_cell
	)
	_input.cell_hovered.emit(blocker_cell)
	await get_tree().process_frame
	_expect(not _view.overlay.has_layer(CombatView.LAYER_PATH),
		"hovering a blocked_cell directly produces no walk path")
	_input.hover_cleared.emit()
	await get_tree().process_frame

	# frame_cells() must still frame an in-place fight if battlefield is null.
	var saved_bf := _view.battlefield
	_view.battlefield = null
	_view.frame_cells(_view.fighter_cells())
	_expect(_view.overlay.model == tiles.model and get_viewport().get_camera_3d() == world_cam,
		"frame_cells() frames in-place fights even when battlefield is null")
	_view.battlefield = saved_bf

	# Victory exit restores exploration zoom (1.5) and cleans up combat view overrides.
	_combat._finish(true)
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.EXPLORATION), "in-place victory returns to EXPLORATION")
	_expect(is_equal_approx(world_rig.zoom, 1.5), "victory restores non-default exploration zoom (1.5)")
	_expect(Pathfinder.get_grid() == tiles.model, "world grid remains active after in-place victory")
	_expect(get_viewport().get_camera_3d() == world_cam, "world camera stays current after in-place victory")
	_expect(_view.cursor.grid_override == null and _view.overlay.model == null,
		"combat cursor override and overlay model clear after in-place victory")
	_expect(_view._hit_feedback.camera_rig == combat_rig,
		"HitFeedback reverts to Combat/CameraRig after in-place victory")

	# Defeat exit also restores exploration zoom (1.5).
	EventBus.encounter_started.emit(payload)
	deadline = Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if _view._framed and _combat.current_actor != null:
			break
	_expect(get_viewport().get_camera_3d() == world_cam and is_equal_approx(world_rig.zoom, 1.0),
		"second in-place fight keeps world camera current and frames to 1.0")
	_combat._finish(false)
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.GAME_OVER), "in-place defeat enters GAME_OVER")
	_expect(is_equal_approx(world_rig.zoom, 1.5), "defeat restores non-default exploration zoom (1.5)")
	_expect(get_viewport().get_camera_3d() == world_cam, "world camera stays current after in-place defeat")
	_expect(_view._hit_feedback.camera_rig == combat_rig,
		"HitFeedback reverts to Combat/CameraRig after in-place defeat")

	_main.request_retry()
	deadline = Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline and not _view._framed:
		await get_tree().process_frame
	_combat._finish(true)
	await get_tree().process_frame
	_expect(is_equal_approx(world_rig.zoom, 1.5), "post-retry victory keeps exploration zoom (1.5)")
