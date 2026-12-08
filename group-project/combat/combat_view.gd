## Points the fight's view at the fight (board item #49) and drives the floor highlight
## overlay (`GridOverlay`, #64).
##
## The camera, the floor, the overlay and the cursor are
## the scene's view nodes (`CameraRig`, `GridRenderer` + `Battlefield`, `GridOverlay`,
## `CellCursor`), and this node knows *when* to aim and refresh them: a fight's roster only
## exists once `CombatManager` has spawned it, which happens inside `start_battle()`, after
## the state change into combat. So the board is sized and the camera pointed on the first
## turn, and `CombatManager.reachable_cells()` is drawn and re-queried on every turn and
## combat state change. The mark on whoever is acting is one of those layers, which is
## where it lives now that `UnitMover`'s world marker has stopped marking combat actors it
## could not be seen marking (#68).
class_name CombatView
extends Node

const LAYER_REACH := &"reach"
const LAYER_ATTACK := &"attack"
const LAYER_PATH := &"path"
const LAYER_HOVER := &"hover"
const LAYER_ACTOR := &"actor"

const PRIORITY_REACH := 0
const PRIORITY_ATTACK := 10
const PRIORITY_PATH := 20
const PRIORITY_HOVER := 30
## Over the hover layer: a hovered cell is where the player is thinking of going, and the
## answer to "who is acting" should not be painted over by a mouse that happens to rest on
## the actor's own cell.
const PRIORITY_ACTOR := 40

## Margin from each viewport edge (in artwork pixels) inside which the active fighter stays
## without moving the camera, keeping ordinary fights calm and non-swimming.
const SAFE_EDGE_PX: float = 32.0

## Move range: cool blue so reachable cells read clearly over dark stone and warm UI accents.
const COLOR_REACH := Color(0.28, 0.58, 0.96, 0.30)
## Valid targets for the armed ability, including empty ground for area targets.
const COLOR_ATTACK := Color(0.98, 0.37, 0.33, 0.55)
const COLOR_HOVER_ATTACK := Color(1.0, 0.54, 0.46, 0.72)
## Hovered path preview along the `Pathfinder` route.
const COLOR_PATH := Color(0.37, 0.78, 0.52, 0.45)
## Hovered reachable cell: matches `UiDesign.ACCENT` so the destination stands out.
const COLOR_HOVER_REACHABLE := Color(0.88, 0.70, 0.35, 0.50)
## Hovered non-reachable cell (or while targeting an armed ability).
const COLOR_HOVER_OTHER := Color(0.80, 0.84, 0.89, 0.16)
## The cell of whoever is acting. Warm and nearly white, so it is not read as another gold
## hover and not read as reach or path.
const COLOR_ACTOR := Color(0.98, 0.94, 0.84, 0.38)

@export var rig: CameraRig
@export var battlefield: Battlefield
@export var overlay: GridOverlay
@export var cursor: CellCursor
## Parent of the spawned fighters. `CombatManager` parents each one to itself, so this is
## normally the combat root.
@export var fighters: Node
## `Main` binds the world's `CellCursor` to the input controller because it owns both. It
## knows nothing about this one, so this one is bound from here rather than by reaching into
## `Main` for a second special case.
@export var input_path: NodePath = ^"../../InputController"
@export var hud_path: NodePath = ^"../../UI/CombatHud"

## Whether this fight has been framed yet. One framing per fight: the fighters' spawn rows
## are fixed, and a view that re-centred itself every time somebody stepped would swim.
var _framed: bool = false
var _framing: bool = false

## The camera the fight took the view away from, put back when the fight ends. `Main` hides
## the world while a fight is on, but a hidden `Camera3D` goes on being the viewport's
## camera: without this handover the board renders through the world's camera, pointed at the
## hub, and every cursor ray is traced from there as well.
var _displaced_camera: Camera3D = null

var _hud: CombatHud = null
var _reach: Dictionary[Vector2i, int] = {}
var _hovered_cell: Variant = null
var _active_actor: Node3D = null
var _last_actor_pos: Vector3 = Vector3.ZERO
var _has_actor_pos: bool = false
var _last_actor_cell: Vector2i = Vector2i.ZERO
var _has_actor_cell: bool = false
var _state_driven_move: bool = false
var _panning_for_actor: bool = false
var _context_state: int = GameManager.State.EXPLORATION
var _next_world_rig: CameraRig
var _world_fight_rig: CameraRig
var _exploration_zoom: float
var _active_rig: CameraRig:
	get:
		return _world_fight_rig if _world_fight_rig != null else rig

var _side_labels: Dictionary[Character, Label] = {}
@onready var _hit_feedback := get_node_or_null(^"../HitFeedback") as HitFeedback


func _ready() -> void:
	# Run before `CameraRig._process` so pans and teleport snaps take effect on the same frame.
	process_priority = -1
	_context_state = GameManager.current_state
	var input := get_node_or_null(input_path) as InputController
	if cursor != null:
		if input != null:
			cursor.bind_input(input)
		else:
			push_warning("CombatView: no InputController at '%s', so no cells can be picked"
					% input_path)
	if rig != null:
		if input != null:
			rig.bind_input(input)
		if not rig.zoom_changed.is_connected(_on_rig_zoom_changed):
			rig.zoom_changed.connect(_on_rig_zoom_changed)
		rig.viewport_framing_changed.connect(_cover_the_view)
		if not rig.yaw_turning.is_connected(_on_rig_yaw_turning):
			rig.yaw_turning.connect(_on_rig_yaw_turning)
	_hud = get_node_or_null(hud_path) as CombatHud
	if _hud != null and _hud.has_signal(&"ability_armed_changed"):
		_hud.ability_armed_changed.connect(_on_ability_armed_changed)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.turn_started.connect(_on_turn_started)
	# A fight can reach its first turn before any turn is announced -- an actor knocked out
	# on arrival is skipped silently -- and `combat_state_changed` fires either way.
	EventBus.combat_state_changed.connect(_on_combat_state_changed)
	EventBus.combat_ended.connect(_on_combat_ended)
	EventBus.cell_hovered.connect(_on_cell_hovered)
	EventBus.cell_hover_cleared.connect(_on_cell_hover_cleared)
	EventBus.grid_ready.connect(_on_grid_ready)
	if EventBus.has_signal(&"ability_used"):
		EventBus.connect(&"ability_used", _on_ability_used)
	if GameManager.is_state(GameManager.State.COMBAT):
		if _hit_feedback != null:
			_hit_feedback.camera_rig = _active_rig
		_take_the_view()
		_frame_fight()
		refresh_highlights()
		if fighters != null and "current_actor" in fighters:
			_track_turn_actor(fighters.current_actor)


## Cells the fight currently occupies, knocked-out fighters included: they are still bodies
## on the board and the view has to cover them.
func fighter_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if fighters == null:
		return cells
	for child: Node in fighters.get_children():
		# `_clear_fighters()` frees the last fight's actors with `queue_free`, so they are
		# still children for the rest of the frame.
		if child is Character and not child.is_queued_for_deletion():
			cells.append((child as Character).cell)
	return cells


func _in_place() -> bool:
	return fighters != null and "in_place" in fighters and fighters.in_place


func _combat_grid() -> GridModel:
	if _in_place():
		return Pathfinder.get_grid()
	return battlefield.model if battlefield != null else null


## Fits `cells` on screen. Arena fights size their board around the fight.
func frame_cells(cells: Array[Vector2i], with_cover := false) -> void:
	if (not _in_place() and battlefield == null) or _active_rig == null:
		push_warning("CombatView: no battlefield or camera rig to frame the fight with")
		return
	_framing = true
	_panning_for_actor = false
	var span := Battlefield.span_of(cells)
	var fitted := _active_rig.zoom_to_fit(span.size)
	if _in_place():
		var dungeon_grid := _combat_grid()
		if cursor != null:
			cursor.grid_override = dungeon_grid
		var first_corner := IsoMetrics.cell_to_world(span.position)
		var last_corner := IsoMetrics.cell_to_world(span.end - Vector2i.ONE)
		_active_rig.focus = first_corner.lerp(last_corner, 0.5)
	else:
		battlefield.take_board(cells, _active_rig.visible_tiles(), with_cover)
		_active_rig.focus = battlefield.center()
	if overlay != null:
		overlay.model = _combat_grid()
	_framing = false
	if not fitted:
		push_warning("CombatView: %s is wider than the %s the camera frames at min zoom"
				% [span.size, _active_rig.visible_tiles()])
	var grid := _combat_grid()
	if grid != null:
		print("[Combat] view | grid %s | focus %v | zoom %.2f | fighters %d"
				% [grid.rect, _active_rig.focus, _active_rig.zoom, cells.size()])


## Re-queries `CombatManager.reachable_cells()` and updates the floor highlight layers.
## Outside an active player-controlled turn the layers the player decides with are cleared
## and the turn mark is left lit, because whose turn it is still has an answer then.
func refresh_highlights() -> void:
	if overlay == null:
		return
	if GameManager.is_state(GameManager.State.COMBAT):
		overlay.model = _combat_grid()
	_refresh_turn_mark()
	if not _is_player_turn():
		_reach = {}
		_clear_decision_layers()
		return
	_reach = fighters.reachable_cells()
	var reach_cells: Array[Vector2i] = []
	reach_cells.assign(_reach.keys())
	overlay.show_cells(LAYER_REACH, reach_cells, COLOR_REACH, PRIORITY_REACH)
	_refresh_attack_layer()
	_refresh_hover_layers()


func clear_highlights() -> void:
	_reach = {}
	_hovered_cell = null
	if overlay != null:
		overlay.clear_all()


## Clear player decisions while leaving the acting fighter's mark intact.
func _clear_decision_layers() -> void:
	if overlay == null:
		return
	overlay.clear(LAYER_REACH)
	overlay.clear(LAYER_ATTACK)
	overlay.clear(LAYER_PATH)
	overlay.clear(LAYER_HOVER)


func _refresh_attack_layer() -> void:
	if overlay == null:
		return
	var ability := _hud.armed_ability() if _hud != null else null
	if ability == null or overlay.model == null or not _is_player_turn():
		overlay.clear(LAYER_ATTACK)
		return
	var targets: Array[Vector2i] = []
	if ability.target == AbilityData.Target.CELL:
		var actor := fighters.current_actor as Character
		var radius := Vector2i.ONE * ability.max_range
		var aim_bounds := Rect2i(actor.cell - radius, radius * 2 + Vector2i.ONE)
		var bounds := overlay.model.rect.intersection(aim_bounds)
		for y in range(bounds.position.y, bounds.end.y):
			for x in range(bounds.position.x, bounds.end.x):
				var cell := Vector2i(x, y)
				if fighters.can_target_cell(ability, cell):
					targets.append(cell)
	else:
		for fighter: Character in fighters.targets_for(ability):
			targets.append(fighter.cell)
	overlay.show_cells(LAYER_ATTACK, targets, COLOR_ATTACK, PRIORITY_ATTACK)


## Tints the acting fighter's cell, so a fight says on the board whose turn it is and not
## only in the HUD's turn order bar.
##
## This used to be `UnitMover`'s selection marker, which marked the combat actor on a node
## under `World` -- hidden and process-disabled for the length of a fight, so the mark was
## never seen (#68). It is a tint layer here rather than a marker node because combat
## already speaks in tint layers and `GridOverlay` already puts a cell's highlight on that
## cell's top face, height and all.
##
## Lit on every turn, the AI's included: it is not a player affordance the way reach and
## path are, and an enemy acting is exactly when a player wants to know who is acting.
func _refresh_turn_mark() -> void:
	if overlay == null:
		return
	var actor := _acting_fighter()
	if actor == null:
		overlay.clear(LAYER_ACTOR)
		return
	overlay.show_cells(
		LAYER_ACTOR, [actor.cell] as Array[Vector2i], COLOR_ACTOR, PRIORITY_ACTOR
	)


## Whoever `CombatManager` has the turn on, or null when there is no fight to have one.
func _acting_fighter() -> Character:
	if not GameManager.is_state(GameManager.State.COMBAT):
		return null
	if fighters == null or not ("current_actor" in fighters):
		return null
	var actor := fighters.current_actor as Character
	if actor == null or not is_instance_valid(actor) or actor.is_queued_for_deletion():
		return null
	return actor


func _refresh_hover_layers() -> void:
	if overlay == null or _context_state != GameManager.State.COMBAT:
		return
	if not _is_player_turn() or _hovered_cell == null:
		overlay.clear(LAYER_PATH)
		overlay.clear(LAYER_HOVER)
		overlay.rebuild()
		return
	var hovered: Vector2i = _hovered_cell
	var armed: bool = _hud != null and _hud.armed_ability() != null
	if not armed and _reach.has(hovered):
		var actor := fighters.current_actor as Character
		var path := Pathfinder.find_path(actor.cell, hovered, _cells_of_others(actor))
		if path.size() > 1:
			path.remove_at(0)
			overlay.show_cells(LAYER_PATH, path, COLOR_PATH, PRIORITY_PATH)
		else:
			overlay.clear(LAYER_PATH)
		overlay.show_cells(
			LAYER_HOVER, [hovered] as Array[Vector2i], COLOR_HOVER_REACHABLE, PRIORITY_HOVER
		)
	else:
		overlay.clear(LAYER_PATH)
		var color := COLOR_HOVER_OTHER
		if armed and overlay.layer_cells(LAYER_ATTACK).has(hovered):
			color = COLOR_HOVER_ATTACK
		overlay.show_cells(
			LAYER_HOVER, [hovered] as Array[Vector2i], color, PRIORITY_HOVER
		)
	overlay.rebuild()


func _is_player_turn() -> bool:
	if not GameManager.is_state(GameManager.State.COMBAT):
		return false
	if fighters == null or not ("current_actor" in fighters):
		return false
	var actor := fighters.current_actor as Character
	if actor == null or not is_instance_valid(actor) or not actor.is_player_side:
		return false
	if "auto_play_party" in fighters and bool(fighters.auto_play_party):
		return false
	return true


func _cells_of_others(actor: Character) -> Dictionary[Vector2i, bool]:
	var blocked: Dictionary[Vector2i, bool] = {}
	if fighters == null:
		return blocked
	if "blocked_cells" in fighters:
		blocked = fighters.blocked_cells.duplicate()
	for child: Node in fighters.get_children():
		if child is Character and child != actor and not child.is_queued_for_deletion():
			var fighter := child as Character
			if not fighter.is_knocked_out():
				blocked[fighter.cell] = true
	return blocked


## The encounter payload is known before the COMBAT state event starts its view.
func prepare_world_camera(world_rig: CameraRig) -> void:
	_next_world_rig = world_rig


func _on_state_changed(new_state: int) -> void:
	# PAUSE leaves the fight, and the view of it, exactly as they were -- and unpausing is
	# a return to the same COMBAT context, not a new fight.
	if new_state == GameManager.State.PAUSE or new_state == _context_state:
		return
	_context_state = new_state
	_reset_camera_tracking()
	# The next fight is a different fight, wherever this one left the camera.
	_framed = false
	if new_state == GameManager.State.COMBAT:
		_world_fight_rig = _next_world_rig
		_next_world_rig = null
		if _hit_feedback != null:
			_hit_feedback.camera_rig = _active_rig
		if _world_fight_rig == null:
			_take_the_view()
		else:
			_exploration_zoom = _world_fight_rig.zoom
			_world_fight_rig.clear_follow()
	else:
		clear_highlights()
		_clear_side_labels()
		if overlay != null:
			overlay.model = null
		if cursor != null:
			cursor.grid_override = null
		if _hit_feedback != null:
			_hit_feedback.camera_rig = rig
		if _world_fight_rig != null:
			_world_fight_rig.zoom = _exploration_zoom
			_world_fight_rig = null
		else:
			_hand_the_view_back()


## The camera on the rig framing this fight.
func camera() -> Camera3D:
	return _active_rig.get_node_or_null(^"Camera3D") as Camera3D if _active_rig != null else null


func _take_the_view() -> void:
	var mine := camera()
	if mine == null:
		push_warning("CombatView: the rig has no Camera3D, so the fight cannot be seen")
		return
	var current := get_viewport().get_camera_3d()
	if current != mine:
		_displaced_camera = current
	mine.make_current()


func _hand_the_view_back() -> void:
	if _displaced_camera != null and is_instance_valid(_displaced_camera):
		_displaced_camera.make_current()
	_displaced_camera = null


func _on_turn_started(actor: Node) -> void:
	_frame_fight()
	_track_turn_actor(actor)
	refresh_highlights()


func _on_combat_state_changed() -> void:
	_frame_fight()
	if _has_active_actor_moved():
		_state_driven_move = true
	refresh_highlights()


func _has_active_actor_moved() -> bool:
	if _active_actor == null or not is_instance_valid(_active_actor) or _active_rig == null:
		return false
	if _has_actor_pos and not _active_rig.local_position_of(_active_actor).is_equal_approx(_last_actor_pos):
		return true
	if _active_actor is Character:
		var actor := _active_actor as Character
		if _has_actor_cell and actor.cell != _last_actor_cell:
			return true
		if _is_actor_tween_running(actor):
			return true
	return false


static func _is_actor_tween_running(actor: Character) -> bool:
	return actor._move_tween != null and actor._move_tween.is_valid() and actor._move_tween.is_running()


func _has_pending_actor_move() -> bool:
	if not (_active_actor is Character):
		return false
	var actor := _active_actor as Character
	if not actor.position.is_equal_approx(IsoMetrics.cell_to_world(actor.cell)):
		return true
	return _is_actor_tween_running(actor)


func _on_grid_ready(grid: GridModel) -> void:
	if GameManager.is_state(GameManager.State.COMBAT) and grid == _combat_grid():
		if cursor != null and _in_place():
			cursor.grid_override = grid
		if overlay != null:
			overlay.model = grid
		if _framed and _is_player_turn():
			refresh_highlights()


func _on_combat_ended(_won: bool) -> void:
	clear_highlights()
	_clear_side_labels()


func _on_ability_used(
	_actor: Node = null,
	_target: Node = null,
	_ability: Resource = null,
	_amount: int = 0,
) -> void:
	refresh_highlights()


func _on_ability_armed_changed(_ability: AbilityData) -> void:
	_refresh_attack_layer()
	_refresh_hover_layers()


func _on_cell_hovered(cell: Vector2i, _info: Dictionary) -> void:
	if not GameManager.is_state(GameManager.State.COMBAT):
		return
	_hovered_cell = cell
	_refresh_hover_layers()


func _on_cell_hover_cleared() -> void:
	_hovered_cell = null
	if _context_state != GameManager.State.COMBAT:
		return
	_refresh_hover_layers()


func _frame_fight() -> void:
	if _framed or not GameManager.is_state(GameManager.State.COMBAT):
		return
	var cells := fighter_cells()
	if cells.is_empty():
		return  # Spawning has not happened yet; the next turn or state change will do it.
	_framed = true
	frame_cells(cells, true)


func _process(_delta: float) -> void:
	if not _framed or not GameManager.is_state(GameManager.State.COMBAT) or _active_rig == null:
		_state_driven_move = false
		return
	_update_side_labels()
	if _active_actor == null or not is_instance_valid(_active_actor):
		_active_actor = null
		_has_actor_pos = false
		_has_actor_cell = false
		_state_driven_move = false
		_panning_for_actor = false
		return
	var pos := _active_rig.local_position_of(_active_actor)
	var jump := pos.distance_to(_last_actor_pos) if _has_actor_pos else 0.0
	_last_actor_pos = pos
	_has_actor_pos = true
	if _active_actor is Character:
		_last_actor_cell = (_active_actor as Character).cell
		_has_actor_cell = true
	else:
		_has_actor_cell = false
	var external_teleport := (not _state_driven_move) and jump >= _active_rig.teleport_distance
	if jump > 0.0:
		_state_driven_move = false
	elif _state_driven_move and not _has_pending_actor_move():
		_state_driven_move = false
	if external_teleport:
		if not _in_safe_view(pos) or _panning_for_actor or _active_rig.is_panning():
			if battlefield != null and not _in_place():
				battlefield.ensure_covers(pos, _active_rig.visible_tiles())
			_active_rig.focus = pos
			_panning_for_actor = false
		return
	if not _in_safe_view(pos) or (_panning_for_actor and _active_rig.is_panning() and jump > 0.0):
		_pan_camera_to(pos)
	elif not _active_rig.is_panning():
		_panning_for_actor = false


func _update_side_labels() -> void:
	var combat_camera := camera()
	if fighters == null or combat_camera == null or not combat_camera.is_current():
		return
	var viewport_rect := get_viewport().get_visible_rect()
	var placed: Array[Rect2] = []
	for actor in _side_labels.keys():
		if not is_instance_valid(actor) or actor.is_queued_for_deletion() or actor.is_knocked_out():
			var label := _side_labels[actor]
			label.hide()
			label.queue_free()
			_side_labels.erase(actor)
	for child in fighters.get_children():
		var actor := child as Character
		if actor == null or actor.is_queued_for_deletion() or actor.is_knocked_out():
			continue
		if not _side_labels.has(actor):
			_add_side_label(actor)
		var label := _side_labels[actor]
		var projected := combat_camera.unproject_position(actor.global_position)
		var foot := IsoMetrics.camera_to_screen(projected, viewport_rect.size)
		var area := Rect2((foot + Vector2(-label.size.x * 0.5, 3.0)).round(), label.size)
		if combat_camera.is_position_behind(actor.global_position) or not viewport_rect.encloses(area):
			label.hide()
			continue
		# Nearby bodies often share a screen row. Stack their labels with a small gap.
		while viewport_rect.encloses(area):
			var next_y := area.position.y
			for earlier: Rect2 in placed:
				if area.intersects(earlier):
					next_y = maxf(next_y, earlier.end.y + 2.0)
			if next_y == area.position.y:
				break
			area.position.y = next_y
		label.position = area.position
		label.visible = viewport_rect.encloses(area)
		if label.visible:
			placed.append(area)


func _add_side_label(actor: Character) -> void:
	var label := Label.new()
	label.text = TurnOrderBar.side_name(actor.is_player_side)
	if actor.is_player_side and actor.data.id == PartyManager.HERO.id:
		label.text = "%s (You)" % actor.data.display_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.theme_type_variation = &"CombatSideLabel"
	label.add_theme_color_override(&"font_color", TurnOrderBar.side_color(actor.is_player_side))
	label.hide()
	add_child(label)
	_side_labels[actor] = label


func _clear_side_labels() -> void:
	for label in _side_labels.values():
		label.hide()
		label.queue_free()
	_side_labels.clear()


func _on_rig_zoom_changed(_new_zoom: float) -> void:
	_cover_the_view()


## A quarter turn swaps which board axis is across the screen, so a board that was wide
## enough may not be deep enough. Same answer as a zoom step, and for the same reason the rig
## announces both before it re-clamps: grow the floor first, so the clamp reads the board the
## view is about to need rather than the one it had.
func _on_rig_yaw_turning(_to_steps: int) -> void:
	_cover_the_view()


## Grows the board to cover whatever the camera can now see from where it is.
func _cover_the_view() -> void:
	if _framing or not _framed or _in_place() or not GameManager.is_state(GameManager.State.COMBAT):
		return
	if battlefield != null and _active_rig != null:
		var span := _active_rig.swept_tiles() if _active_rig.is_rotating() else _active_rig.visible_tiles()
		battlefield.ensure_covers(_active_rig.focus, span)


func _track_turn_actor(actor: Node) -> void:
	_state_driven_move = false
	if not _framed or not GameManager.is_state(GameManager.State.COMBAT):
		return
	_active_actor = actor as Node3D
	_panning_for_actor = false
	_has_actor_pos = false
	_has_actor_cell = false
	if _active_actor == null or not is_instance_valid(_active_actor) or _active_rig == null:
		return
	var pos := _active_rig.local_position_of(_active_actor)
	_last_actor_pos = pos
	_has_actor_pos = true
	if _active_actor is Character:
		_last_actor_cell = (_active_actor as Character).cell
		_has_actor_cell = true
	if not _in_safe_view(pos):
		_pan_camera_to(pos)


func _pan_camera_to(world_pos: Vector3) -> void:
	if _active_rig == null:
		return
	if battlefield != null and not _in_place():
		battlefield.ensure_covers(world_pos, _active_rig.visible_tiles())
	_active_rig.pan_to(world_pos)
	_panning_for_actor = true


func _reset_camera_tracking() -> void:
	_active_actor = null
	_has_actor_pos = false
	_has_actor_cell = false
	_state_driven_move = false
	_panning_for_actor = false
	if _active_rig != null:
		_active_rig.clear_follow()


func _in_safe_view(world_pos: Vector3) -> bool:
	if _active_rig == null:
		return true
	var vis := _active_rig.screen_span()
	var margin_cells: float = SAFE_EDGE_PX / (float(IsoMetrics.TILE_PX) * _active_rig.zoom)
	var half_x: float = maxf(vis.x * 0.5 - margin_cells, 0.5)
	var half_z: float = maxf(vis.y * 0.5 - margin_cells, 0.5)
	var delta := (world_pos - _active_rig.focus).rotated(Vector3.UP, -_active_rig.rotation.y)
	return absf(delta.x) <= half_x and absf(delta.z) <= half_z
