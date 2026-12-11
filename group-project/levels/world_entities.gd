extends Node
## Installs dungeon actors and listens for world interactions on the existing input and movement paths.

const ENCOUNTER_GUIDANCE := preload("res://levels/encounter_guidance.gd")
const FLOOR_CHANGE_LOCK := &"floor_change"
const TUTORIAL_ALLIES := [&"rook", &"mira", &"vella"]
const TAG_GAP := 3.0
const ALERT_DURATION_SEC := 1.0
const ALERT_TEXT := "!"
const ALERT_COLOR := Color("#f6cf79")
const AGGRO_OVERLAY_LAYER := &"aggro_range"
const JOIN_OVERLAY_LAYER := &"join_range"
const AGGRO_OVERLAY_COLOR := Color(0.95, 0.72, 0.25, 0.26)
const JOIN_OVERLAY_COLOR := Color(0.92, 0.34, 0.30, 0.32)


@export var tiles: TileController
@export var hero: ExplorationCharacter
@export var placeholder_follower: ExplorationCharacter
@export var placeholder_enemy: ExplorationCharacter
@export var mover: UnitMover
@export var party_follow: PartyFollow
## How far the hero's own line of sight reaches before an idle hostile notices them (#182).
## Followers never trigger aggro in this milestone.
@export var aggro_range: int = 5
## How far a hostile already pulled sees far enough to drag its neighbours into the same fight.
@export var join_range: int = 6
## Mid-fight reach. A party member or any living fighter pulls an idle hostile it can see within
## this many cells after each turn, and each hostile pulled chains to its own neighbours at the same reach.
@export var combat_join_range: int = 8
## Coyote time: once a hostile spots the leader, the fight waits this many more leader steps, so a party
## standing in a doorway can walk into the room first. 0 starts the fight on the spotting step.
@export var aggro_grace_steps: int = 2
## How far past monsters and NPCs a pack's extra fighter may start when nothing it can walk to from
## its marker is free. One with no cell even then sits the fight out.
@export var spawn_reach: int = 4

var _dialogue: Node
var _world_grid: GridModel
var _npcs: Dictionary[Vector2i, ExplorationCharacter] = {}
var _encounters: Dictionary[Vector2i, ExplorationCharacter] = {}
## The hostile roster aggro reads (#183), each record `{body, cell, spec, is_boss}` and
## nothing else. One record per installed pack today; one per enemy body once spawning
## places them individually, at which point aggro needs no change.
var _hostiles: Array[Dictionary] = []
var _encounter_rng := RandomNumberGenerator.new()
var _intro_fight_started := false
## Whether this floor's install has already handed the run's opening fight to a pack.
var _intro_assigned := false
var _needs_enemy_variety := false
var _boss: ExplorationCharacter
## Endless floors' boss markers after the first, which stays in _boss
var _extra_bosses: Array[ExplorationCharacter] = []
var _exit_cell := Vector2i(-1, -1)
var _loader: DungeonLoader
var _input: InputController
var _floor_change_pending := false
var _talking_to: ExplorationCharacter
## The bodies the current fight was pulled from. A win removes all of them; a loss keeps
## them, so Retry re-fights the same group.
var _pending_group: Array[ExplorationCharacter] = []
## Hostile records that spotted the leader while the grace countdown runs. Empty means nothing is pending.
var _grace_group: Array = []
var _grace_steps_left := 0
## Idle hostiles pulled into an in-place fight on round 2+. Cleared back onto the world on
## defeat so Retry re-fights only the initial encounter, and removed on victory.
var _joined_group: Array[ExplorationCharacter] = []
var _used_enemy_ids: Dictionary[StringName, bool] = {}
var _combat_bodies: Array[ExplorationCharacter] = []
var _combat_bystanders: Array[ExplorationCharacter] = []
var _labels: Dictionary[ExplorationCharacter, Label] = {}
var _alert_timers: Dictionary[ExplorationCharacter, float] = {}
var _alert_originals: Dictionary[ExplorationCharacter, Dictionary] = {}
var _aggro_overlay: GridOverlay
var aggro_overlay_enabled: bool = false
var _guidance := ENCOUNTER_GUIDANCE.new()
var _guidance_dirty := true
var _last_ally_availability: Dictionary[Vector2i, bool] = {}
var _tutorial_walked := false
var _tutorial_available := false
var _tutorial_rotated := false
var _tutorial_zoomed := false


func _ready() -> void:
	# Read the artwork after it projects, and before the HUD avoids the resulting tags.
	process_priority = 10
	_guidance.name = &"EncounterGuidance"
	add_child(_guidance)
	_dialogue = get_parent().get_node_or_null(^"../DialogueRunner")
	if _dialogue != null and "encounter_placer" in _dialogue:
		_dialogue.encounter_placer = _place_dialogue_fight
	_loader = get_parent().get_node_or_null(^"DungeonLoader") as DungeonLoader
	_input = get_parent().get_node_or_null(^"../InputController") as InputController
	if _input != null:
		_input.exploration_pointer_picker = _body_cell_at_pointer
	_aggro_overlay = get_parent().get_node_or_null(^"GridOverlay") as GridOverlay
	if _input != null and _input.has_signal(&"aggro_overlay_toggle_requested"):
		_input.aggro_overlay_toggle_requested.connect(toggle_aggro_overlay)
	_world_grid = tiles.model
	for child in tiles.characters.get_children():
		if child is ExplorationCharacter:
			child.add_child(ActorShadow.new())
	_label_body(hero, "%s (You)" % PartyManager.HERO.display_name, TurnOrderBar.ALLY_COLOR)
	EventBus.grid_ready.connect(_on_grid_ready)
	EventBus.cell_clicked.connect(_on_cell_clicked)
	EventBus.dialogue_finished.connect(_on_dialogue_finished)
	EventBus.combat_ended.connect(_on_combat_ended)
	EventBus.state_changed.connect(_on_state_changed)
	mover.selection_changed.connect(_on_selection_changed)
	var rig := get_parent().get_node_or_null(^"CameraRig") as CameraRig
	if rig != null:
		rig.yaw_landed.connect(_on_tutorial_rotation)
		rig.zoom_changed.connect(_on_tutorial_zoom)
	# Placement runs before PartyFollow resets on a new grid. For a walking step,
	# let it begin the followers' same-step movement before an encounter takes over.
	_connect_step_listener.call_deferred()
	var dungeon := GameManager.current_dungeon as DungeonData
	if dungeon != null:
		_install(dungeon)
	elif _dialogue != null:
		_install_preview()


## Whoever is at the head of the party line. Exits, aggro and the trail follow them.
func leader() -> ExplorationCharacter:
	return party_follow.leader as ExplorationCharacter


func _connect_step_listener() -> void:
	mover.step_taken.connect(_on_step_taken)
	mover.move_finished.connect(_on_move_finished)


func _on_move_finished(unit: Node, _cell: Vector2i) -> void:
	_tutorial_walked = true
	_guidance_dirty = true
	# A walk that stops before the countdown ends would otherwise leave the pack pending until the next step.
	# move_finished also fires for a walk cut short by a state change, and for any unit, hence the guards
	if unit == leader() and not _grace_group.is_empty() and not _floor_change_pending \
			and GameManager.is_state(GameManager.State.EXPLORATION):
		_start_grace_encounter()


## A new leader moves the trail and the sight overlay to their cell
func _on_selection_changed(unit: Node) -> void:
	_guidance_dirty = true
	if unit != null:
		_refresh_aggro_overlay()


func _on_tutorial_rotation(_yaw: int) -> void:
	if GameManager.is_state(GameManager.State.EXPLORATION) and not _tutorial_rotated:
		_tutorial_rotated = true
		_guidance_dirty = true


func _on_tutorial_zoom(_zoom: float) -> void:
	if GameManager.is_state(GameManager.State.EXPLORATION) and not _tutorial_zoomed:
		_tutorial_zoomed = true
		_guidance_dirty = true


func _tutorial_checklist() -> Array[bool]:
	if not _tutorial_available or _intro_fight_started or _tutorial_checklist_complete():
		return []
	return [_tutorial_walked, _tutorial_rotated, _tutorial_zoomed]


func _tutorial_checklist_complete() -> bool:
	return _tutorial_walked and _tutorial_rotated and _tutorial_zoomed


func _check_tutorial_availability() -> void:
	# The full opening roster identifies the tutorial layout.
	var available := _npcs.values().map(func(body: Node) -> StringName:
		return body.get_meta(&"npc_id"))
	_tutorial_available = TUTORIAL_ALLIES.all(func(id: StringName) -> bool:
		return _party_has(id) or available.has(id))
	_guidance_dirty = true


func _process(delta: float) -> void:
	var in_exploration := GameManager.is_state(GameManager.State.EXPLORATION)
	var in_place_combat := GameManager.is_state(GameManager.State.COMBAT) and not _combat_bodies.is_empty()
	if not in_exploration and not in_place_combat:
		return
	if not _alert_timers.is_empty():
		_tick_alert_marks(delta, in_place_combat)
	if not in_exploration:
		return
	if Pathfinder.get_grid() == _world_grid:
		var ally_availability := _ally_availability()
		if _guidance_dirty or ally_availability != _last_ally_availability:
			_guidance_dirty = false
			_last_ally_availability = ally_availability
			_refresh_guidance(ally_availability)
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d()
	if camera == null:
		return
	_place_tags(viewport.get_visible_rect())


func _place_tags(viewport_rect: Rect2) -> void:
	var bodies: Dictionary[ExplorationCharacter, Rect2] = {}
	for body: ExplorationCharacter in _labels:
		var artwork := body.get_node_or_null(^"Artwork") as AnimatedSprite2D
		var label := _labels[body]
		if artwork == null or not artwork.is_visible_in_tree():
			label.hide()
			continue
		var size := Vector2(32.0, 32.0) * artwork.scale
		var bounds := Rect2(artwork.position - Vector2(size.x * 0.5, size.y), size)
		label.visible = viewport_rect.intersects(bounds)
		if label.visible:
			bodies[body] = bounds

	var occupied: Array[Rect2] = []
	occupied.assign(bodies.values())
	for body in bodies:
		var label := _labels[body]
		# Measure even on the first visible frame, before Godot fits the Label.
		var size := label.get_combined_minimum_size()
		label.size = size
		label.position = _tag_position(viewport_rect, bodies[body], size, occupied)
		occupied.append(Rect2(label.position, size).grow(TAG_GAP))


static func _tag_position(viewport: Rect2, bounds: Rect2, size: Vector2, occupied: Array[Rect2]) -> Vector2:
	var center := bounds.get_center()
	var candidates: Array[Vector2] = [
		Vector2(center.x - size.x * 0.5, bounds.position.y - size.y - TAG_GAP),
		Vector2(bounds.end.x + TAG_GAP, center.y - size.y * 0.5),
		Vector2(bounds.position.x - size.x - TAG_GAP, center.y - size.y * 0.5),
		Vector2(center.x - size.x * 0.5, bounds.end.y + TAG_GAP),
	]
	var limits := (viewport.end - size).max(viewport.position)
	var best := viewport.position
	var best_overlap := INF
	for candidate in candidates:
		var position := candidate.round().clamp(viewport.position, limits)
		var rect := Rect2(position, size)
		var overlap := 0.0
		for obstacle in occupied:
			overlap += rect.intersection(obstacle).get_area()
		if overlap < best_overlap:
			best = position
			best_overlap = overlap
		if is_zero_approx(overlap):
			break
	return best


func _on_state_changed(state: int) -> void:
	_guidance_dirty = true
	# Dialogue, combat and menus end the countdown. A pause keeps it, since the walk resumes afterwards
	if state != GameManager.State.EXPLORATION and state != GameManager.State.PAUSE:
		_clear_grace()
	if state != GameManager.State.EXPLORATION:
		_guidance.hide()
		for label: Label in _labels.values():
			label.hide()
	if state != GameManager.State.COMBAT and state != GameManager.State.PAUSE:
		_clear_alert_marks()
	if state != GameManager.State.COMBAT and state != GameManager.State.PAUSE and state != GameManager.State.GAME_OVER:
		_joined_group.clear()
		_used_enemy_ids.clear()
	_refresh_aggro_overlay()


func _on_grid_ready(grid: GridModel) -> void:
	var dungeon := GameManager.current_dungeon as DungeonData
	# Battlefield also announces the world grid when combat returns it to Pathfinder.
	if grid == tiles.model and grid != _world_grid and dungeon != null:
		_world_grid = grid
		_install(dungeon)
	_guidance_dirty = true
	_refresh_aggro_overlay()


func _ally_availability() -> Dictionary[Vector2i, bool]:
	var availability: Dictionary[Vector2i, bool] = {}
	for ally in party_follow.followers:
		if is_instance_valid(ally):
			availability[ally.cell] = not mover.is_stepping(ally)
	return availability


func _refresh_guidance(ally_availability: Dictionary[Vector2i, bool]) -> void:
	if _intro_fight_started:
		_guidance.update_route([], "", _exit_cell, _floor_change_pending, "", [],
			_tutorial_checklist_complete())
		return
	var checklist := _tutorial_checklist()
	var hint := ""
	if not checklist.is_empty() and not _npcs.is_empty():
		hint = "Talk to nearby adventurers if you want allies. Anyone you don't recruit sides with the boss."
	var passable_allies: Dictionary[Vector2i, bool] = {}
	for cell in ally_availability:
		if ally_availability[cell]:
			passable_allies[cell] = true
	var best_route: Array[Vector2i] = []
	var best_name := ""
	for record in _hostiles:
		var body: ExplorationCharacter = record["body"]
		if not is_instance_valid(body):
			continue
		var target: Vector2i = body.cell
		# A hostile stands on its own cell now (#184), so only somebody else's occupant
		# rules the trail out. Other hostiles block the route as ordinary occupants.
		var occupant := _world_grid.occupant_at(target)
		if occupant != null and occupant != body and target != leader().cell:
			continue
		var route := Pathfinder.find_path(leader().cell, target)
		if route.is_empty():
			route = Pathfinder.find_path(leader().cell, target, {}, passable_allies)
		if route.is_empty():
			continue
		var is_boss: bool = record["is_boss"]
		# Prefer a regular fight while one is reachable.
		if not best_route.is_empty() and (is_boss or route.size() >= best_route.size()):
			continue
		best_route = route
		best_name = "Boss" if is_boss else "Fight"
	if best_route.is_empty() and _exit_cell.x >= 0 and not _world_grid.is_occupied(_exit_cell):
		best_route = Pathfinder.find_path(leader().cell, _exit_cell)
		if best_route.is_empty():
			best_route = Pathfinder.find_path(leader().cell, _exit_cell, {}, passable_allies)
		best_name = "Exit to Floor 2"
	_guidance.update_route(best_route, best_name, _exit_cell, _floor_change_pending,
		hint, checklist, _tutorial_checklist_complete())


func _install_preview() -> void:
	# Keep the authored floor playable when WFC cannot provide a layout.
	_label_body(placeholder_follower, &"Ally", TurnOrderBar.ALLY_COLOR)
	_spawn_npc(&"rook", Vector2i(11, 6))
	_spawn_npc(&"mira", Vector2i(13, 6))
	_spawn_npc(&"vella", Vector2i(14, 8))
	var encounter_cell := placeholder_enemy.cell
	tiles.model.remove_occupant(placeholder_enemy)
	placeholder_enemy.grid = null
	_encounters[encounter_cell] = placeholder_enemy
	_label_body(placeholder_enemy, &"Fight", TurnOrderBar.ENEMY_COLOR)
	var second_cell := Vector2i(16, 8)
	if _can_spawn(second_cell):
		_encounters[second_cell] = _spawn_body(&"Encounter", second_cell, ExplorationCharacter.Art.MELEE_ENEMY)
	_boss = _spawn_body(&"Boss", Vector2i(18, 9), ExplorationCharacter.Art.MELEE_ENEMY)
	_install_hostiles(0)
	_check_tutorial_availability()
	_refresh_aggro_overlay()


func _install(data: DungeonData) -> void:
	_clear_grace()
	_clear_triggers()
	# The hero leads onto every new floor, and the parking below is built around that
	party_follow.set_leader(hero)
	if is_instance_valid(placeholder_follower):
		party_follow.remove_follower(placeholder_follower)
		_remove_body(placeholder_follower)
		placeholder_follower = null
	if is_instance_valid(placeholder_enemy):
		_remove_body(placeholder_enemy)
		placeholder_enemy = null
	if data.walkable_cells.is_empty():
		_check_tutorial_availability()
		_refresh_aggro_overlay()
		return
	_exit_cell = data.exit_cell

	var spawn := data.player_spawn
	if not tiles.model.is_walkable(spawn):
		spawn = data.walkable_cells[0]
	hero.cell = spawn
	for follower in party_follow.followers:
		if is_instance_valid(follower):
			tiles.model.remove_occupant(follower)

	var npc_spawns := data.npc_spawns
	var encounter_cells := data.encounter_cells
	var boss_cell := data.boss_cell
	# At the default coordinate, a boss payload distinguishes an authored boss from an unset field.
	var has_boss := boss_cell != Vector2i.ZERO or not data.boss_encounter.is_empty()
	# The first WFC loader only supplies terrain. Keep that layout playable while allowing
	# generators that supply any encounter metadata to control their own placements.
	if _dialogue != null and npc_spawns.is_empty() and encounter_cells.is_empty() \
			and not has_boss and _exit_cell.x < 0:
		var cells: Array[Vector2i] = []
		cells.assign(PathGrid.new(data.walkable_cells).steps_from([spawn], {}).keys())
		if cells.size() >= 6:
			npc_spawns = [
				{"id": &"rook", "cell": cells[1]},
				{"id": &"mira", "cell": cells[2]},
				{"id": &"vella", "cell": cells[3]},
			]
			var first_encounter := maxi(4, cells.size() >> 1)
			encounter_cells = [cells[first_encounter]]
			if cells.size() >= 7:
				var second_encounter := clampi((cells.size() * 3) >> 2,
						first_encounter + 1, cells.size() - 2)
				encounter_cells.append(cells[second_encounter])
			boss_cell = cells[-1]
			has_boss = true

	for entry in npc_spawns:
		var cell: Variant = entry.get("cell")
		if cell is Vector2i:
			_spawn_npc(StringName(entry.get("id", entry.get("npc_id", &""))), cell)
	for cell: Vector2i in encounter_cells:
		if _can_spawn(cell):
			_encounters[cell] = _spawn_body(&"Encounter", cell, ExplorationCharacter.Art.MELEE_ENEMY)
	if has_boss and _can_spawn(boss_cell):
		_boss = _spawn_body(&"Boss", boss_cell, ExplorationCharacter.Art.MELEE_ENEMY)
	for cell: Vector2i in data.extra_boss_cells:
		if _can_spawn(cell):
			_extra_bosses.append(_spawn_body(&"Boss", cell, ExplorationCharacter.Art.MELEE_ENEMY))
	_install_hostiles(data.seed_value)
	_check_tutorial_availability()

	var blocked: Dictionary[Vector2i, bool] = {}
	for cell in _encounters:
		blocked[cell] = true
	if is_instance_valid(_boss):
		blocked[_boss.cell] = true
	for body in _extra_bosses:
		blocked[body.cell] = true
	if _exit_cell.x >= 0:
		blocked[_exit_cell] = true
	var parking := PathGrid.new(data.walkable_cells).steps_from([spawn], blocked)
	parking.erase(spawn)
	for cell in _npcs:
		parking.erase(cell)
	# Park the party as a line rather than on whatever cells the flood returned first, so a
	# walk that ends straight in combat doesn't start it with followers strung across the room.
	var ahead := spawn
	var taken: Dictionary[Vector2i, bool] = {}
	for follower in party_follow.followers:
		if not is_instance_valid(follower):
			continue
		var spot := _parking_behind(ahead, spawn, parking, taken)
		follower.cell = spot
		taken[spot] = true
		ahead = spot
	_refresh_aggro_overlay()


## Where the next unit in the line parks: a free cell next to `ahead`, preferring the one
## furthest from the spawn so the line trails away from the hero rather than boxing them in.
## Falls back to the nearest cell still open, then to the spawn, as the old placement did.
func _parking_behind(
	ahead: Vector2i, spawn: Vector2i,
	parking: Dictionary[Vector2i, int], taken: Dictionary[Vector2i, bool]
) -> Vector2i:
	var best := spawn
	var best_steps := -1
	for dir: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
		var cell := ahead + dir
		if taken.has(cell) or not parking.has(cell):
			continue
		if parking[cell] > best_steps:
			best = cell
			best_steps = parking[cell]
	if best_steps >= 0:
		return best
	for cell: Vector2i in parking:
		if taken.has(cell):
			continue
		if best_steps < 0 or parking[cell] < best_steps:
			best = cell
			best_steps = parking[cell]
	return best


func _can_spawn(cell: Vector2i) -> bool:
	return tiles.model.is_walkable(cell) and not tiles.model.is_occupied(cell) \
			and not _npcs.has(cell) and not _encounters.has(cell)


func _party_has(id: StringName) -> bool:
	for member in PartyManager.members:
		if member.id == id:
			return true
	return false


func _spawn_npc(id: StringName, cell: Vector2i) -> void:
	if id.is_empty() or not _can_spawn(cell) or _party_has(id):
		return
	var art := ExplorationCharacter.Art.ARCHER
	match id:
		&"mira":
			art = ExplorationCharacter.Art.HEALER
		&"vella":
			art = ExplorationCharacter.Art.MAGE
	var body := _spawn_body(id, cell, art)
	body.set_meta(&"npc_id", id)
	# Dialogue targets are tracked by cell here. Only mobile units occupy the pathfinding grid.
	_npcs[cell] = body


func _spawn_body(label: StringName, cell: Vector2i,
		art: ExplorationCharacter.Art) -> ExplorationCharacter:
	var body := ExplorationCharacter.new()
	body.name = label
	body.art = art
	if label == &"Boss":
		body.artwork_scale = 1.25
	body.cell = cell
	tiles.characters.add_child(body)
	body.add_child(ActorShadow.new())
	if label == &"Encounter" or label == &"Boss":
		_label_body(body, &"Fight" if label == &"Encounter" else label, TurnOrderBar.ENEMY_COLOR)
	else:
		_label_body(body, String(label).capitalize())
	return body


func _label_body(body: ExplorationCharacter, label: String, color: Color = Color.WHITE) -> void:
	var title := Label.new()
	title.text = label
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.theme_type_variation = &"WorldLabel"
	title.add_theme_color_override(&"font_color", color)
	title.hide()
	add_child(title)
	_labels[body] = title


func _clear_triggers() -> void:
	_clear_alert_marks()
	for body in _npcs.values():
		_remove_body(body)
	for body in _encounters.values():
		_remove_body(body)
	if is_instance_valid(_boss):
		_remove_body(_boss)
	for body in _extra_bosses:
		if is_instance_valid(body):
			_remove_body(body)
	_extra_bosses.clear()
	_npcs.clear()
	_encounters.clear()
	_hostiles.clear()
	_boss = null
	_exit_cell = Vector2i(-1, -1)
	_talking_to = null
	_pending_group = []
	_joined_group = []
	_used_enemy_ids.clear()


func _remove_body(body: ExplorationCharacter) -> void:
	_alert_timers.erase(body)
	_alert_originals.erase(body)
	if _labels.has(body):
		_labels[body].hide()
		_labels[body].queue_free()
		_labels.erase(body)
	if body.grid != null:
		body.grid.remove_occupant(body)
		body.grid = null
	body.hide()
	body.queue_free()


func _on_cell_clicked(cell: Vector2i, info: Dictionary) -> void:
	if _dialogue == null or not GameManager.is_state(GameManager.State.EXPLORATION):
		return
	if cell == _exit_cell and leader().cell == cell:
		_request_next_floor()
		return
	for unit in info.get("occupants", []):
		if mover.is_controllable(unit):
			return
	if _npcs.has(cell):
		_talking_to = _npcs[cell]
		var npc_id: StringName = _talking_to.get_meta(&"npc_id")
		_dialogue.request_talk(npc_id)
		if GameManager.is_state(GameManager.State.EXPLORATION):
			_talking_to = null


## The cell of the frontmost character whose body is under the pointer, null for none, so a click
## on a head picks that character rather than the floor behind them. The selected character is
## clicked straight through: they're already picked, and the tile behind their head is a move.
func _body_cell_at_pointer(screen: Vector2) -> Variant:
	var picked: Variant = null
	var best_order := -INF
	var best_distance := INF
	for child in tiles.characters.get_children():
		var body := child as ExplorationCharacter
		if body == null or body == mover.selected() or not body.is_visible_in_tree():
			continue
		var rect := body.screen_body_rect()
		if not rect.has_point(screen):
			continue
		var order := body.draw_order()
		var distance := screen.distance_squared_to(rect.get_center())
		if order > best_order or (order == best_order and distance < best_distance):
			picked = body.cell
			best_order = order
			best_distance = distance
	return picked


func _exit_tree() -> void:
	if is_instance_valid(_input) and _input.exploration_pointer_picker == _body_cell_at_pointer:
		_input.exploration_pointer_picker = Callable()
	if is_instance_valid(_dialogue) and "encounter_placer" in _dialogue \
			and _dialogue.encounter_placer == _place_dialogue_fight:
		_dialogue.encounter_placer = Callable()


func _on_step_taken(unit: Node, cell: Vector2i) -> void:
	_guidance_dirty = true
	if unit != leader() or _floor_change_pending or not GameManager.is_state(GameManager.State.EXPLORATION):
		return
	if cell == _exit_cell:
		_clear_grace()
		_request_next_floor()
		return
	# Line of sight rather than the exact cell (#182). The old exact-cell check is the
	# distance-0 case of the same rule. Aggro deliberately does not re-run when a fight or a
	# conversation ends: it needs another leader step, which keeps a win from chaining into the
	# next room's fight unprompted (#193).
	var group := AggroQuery.find_group(cell, _hostiles, _sight_grid(), aggro_range, join_range)
	if aggro_grace_steps > 0 and (not group.is_empty() or not _grace_group.is_empty()):
		_tick_grace(group)
		return
	if group.is_empty():
		_refresh_aggro_overlay()
		return
	_start_encounter(group)


## One leader step while a pack is watching. The first sighting arms the countdown and raises the marks.
func _tick_grace(seen: Array) -> void:
	if _grace_group.is_empty():
		_grace_steps_left = aggro_grace_steps
		for record in seen:
			_show_alert_mark(record["body"])
	else:
		_grace_steps_left -= 1
	# Whoever spotted the leader stays in, even after the leader steps out of their sight
	for record in seen:
		if not _grace_group.has(record):
			_grace_group.append(record)
	if _grace_steps_left <= 0:
		_start_grace_encounter()


## Re-asks from where the leader stands now, so a room that opened up pulls its other packs, then adds
## the packs that spotted the leader earlier. Hostiles that have since left the roster are dropped
func _start_grace_encounter() -> void:
	var group := AggroQuery.find_group(leader().cell, _hostiles, _sight_grid(), aggro_range, join_range)
	for record in _grace_group:
		if not group.has(record) and _hostiles.has(record) and is_instance_valid(record["body"]):
			group.append(record)
	_clear_grace()
	if not group.is_empty():
		_start_encounter(group)


func _clear_grace() -> void:
	_grace_group.clear()
	_grace_steps_left = 0


## Stands a fight picked in conversation where the NPC is, like any other encounter.
## A talk with nobody on the grid (a debug key) keeps its arena payload.
func _place_dialogue_fight(payload: Dictionary) -> Dictionary:
	if not is_instance_valid(_talking_to):
		return payload
	var npc_id: StringName = _talking_to.get_meta(&"npc_id")
	return _group_payload([{
		"body": _talking_to,
		"cell": _talking_to.cell,
		"spec": EncounterData.new(npc_id, payload.get("enemies", []), false),
		"is_boss": false,
	}])


## `intro` false keeps the guide arrows pointing at the floor's first fight, for a fight picked in conversation
func _start_encounter(group: Array, intro := true) -> void:
	_pending_group = []
	var has_boss := false
	for record in group:
		_pending_group.append(record["body"])
		has_boss = has_boss or record["is_boss"]
	# Emitting is enough to stop the walk: `UnitMover._on_state_changed` cancels it on COMBAT.
	if has_boss:
		GameManager.start_boss_encounter(_group_payload(group))
	else:
		if intro:
			_intro_fight_started = true
		EventBus.encounter_started.emit(_group_payload(group))
	if GameManager.is_state(GameManager.State.COMBAT) and not _combat_bodies.is_empty():
		for body in _pending_group:
			_show_alert_mark(body)


func toggle_aggro_overlay() -> void:
	set_aggro_overlay_enabled(not aggro_overlay_enabled)


func set_aggro_overlay_enabled(enabled: bool) -> void:
	aggro_overlay_enabled = enabled
	_refresh_aggro_overlay()


func _refresh_aggro_overlay() -> void:
	if _aggro_overlay == null:
		return
	if not aggro_overlay_enabled or not GameManager.is_state(GameManager.State.EXPLORATION) or _world_grid == null:
		_aggro_overlay.clear_all()
		return
	_aggro_overlay.model = _world_grid
	var paths := _sight_grid()
	var aggro_set: Dictionary[Vector2i, bool] = {}
	if is_instance_valid(leader()):
		_collect_sight_cells(leader().cell, aggro_range, paths, aggro_set)
	var aggro_cells: Array[Vector2i] = []
	aggro_cells.assign(aggro_set.keys())

	var join_set: Dictionary[Vector2i, bool] = {}
	for record in _hostiles:
		var body := record.get("body") as ExplorationCharacter
		if not is_instance_valid(body):
			continue
		var origin: Vector2i = record.get("cell", body.cell)
		_collect_sight_cells(origin, join_range, paths, join_set)
	var join_cells: Array[Vector2i] = []
	join_cells.assign(join_set.keys())

	_aggro_overlay.show_cells(AGGRO_OVERLAY_LAYER, aggro_cells, AGGRO_OVERLAY_COLOR, 0)
	_aggro_overlay.show_cells(JOIN_OVERLAY_LAYER, join_cells, JOIN_OVERLAY_COLOR, 1)


func _collect_sight_cells(origin: Vector2i, radius: int, paths: PathGrid,
		into: Dictionary[Vector2i, bool]) -> void:
	if radius < 0 or _world_grid == null:
		return
	var min_x := maxi(_world_grid.rect.position.x, origin.x - radius)
	var max_x := mini(_world_grid.rect.end.x - 1, origin.x + radius)
	var min_y := maxi(_world_grid.rect.position.y, origin.y - radius)
	var max_y := mini(_world_grid.rect.end.y - 1, origin.y + radius)
	for y in range(min_y, max_y + 1):
		var remain := radius - absi(y - origin.y)
		var row_min_x := maxi(min_x, origin.x - remain)
		var row_max_x := mini(max_x, origin.x + remain)
		for x in range(row_min_x, row_max_x + 1):
			var cell := Vector2i(x, y)
			if into.has(cell) or not _world_grid.is_walkable(cell):
				continue
			if paths == null or paths.has_clear_line(origin, cell):
				into[cell] = true


func _show_alert_mark(body: ExplorationCharacter) -> void:
	if not is_instance_valid(body) or not _labels.has(body):
		return
	var label := _labels[body]
	if not _alert_originals.has(body):
		_alert_originals[body] = {
			"text": label.text,
			"color": label.get_theme_color(&"font_color"),
		}
	label.text = ALERT_TEXT
	label.add_theme_color_override(&"font_color", ALERT_COLOR)
	_alert_timers[body] = ALERT_DURATION_SEC
	if GameManager.is_state(GameManager.State.COMBAT) and not _combat_bodies.is_empty():
		_place_alert_marks()


func _tick_alert_marks(delta: float, place_in_combat: bool) -> void:
	var needs_place := false
	for body: ExplorationCharacter in _alert_timers.keys():
		if not is_instance_valid(body) or not _labels.has(body):
			_alert_timers.erase(body)
			_alert_originals.erase(body)
			continue
		_alert_timers[body] -= delta
		if _alert_timers[body] <= 0.0:
			_restore_alert_mark(body, place_in_combat)
		elif place_in_combat or not body.is_visible_in_tree():
			needs_place = true
	if needs_place:
		_place_alert_marks()


func _restore_alert_mark(body: ExplorationCharacter, hide_label: bool = false) -> void:
	_alert_timers.erase(body)
	var original: Dictionary = _alert_originals.get(body, {})
	_alert_originals.erase(body)
	if not is_instance_valid(body) or not _labels.has(body):
		return
	var label := _labels[body]
	if not original.is_empty():
		label.text = original["text"]
		label.add_theme_color_override(&"font_color", original["color"])
	if hide_label:
		label.hide()


func _clear_alert_marks() -> void:
	for body: ExplorationCharacter in _alert_timers.keys():
		_restore_alert_mark(body, true)
	_alert_timers.clear()
	_alert_originals.clear()


func _place_alert_marks() -> void:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d() if viewport != null else null
	var viewport_rect := viewport.get_visible_rect() if viewport != null else Rect2()
	var active: Dictionary[ExplorationCharacter, Rect2] = {}
	for body: ExplorationCharacter in _alert_timers:
		if not is_instance_valid(body) or not _labels.has(body):
			continue
		var label := _labels[body]
		var bounds: Variant = _alert_body_bounds(body, camera, viewport_rect)
		if bounds == null:
			label.hide()
			continue
		active[body] = bounds
	var occupied: Array[Rect2] = []
	occupied.assign(active.values())
	for body: ExplorationCharacter in active:
		_place_alert_label(body, viewport_rect, active[body], occupied)


func _alert_body_bounds(body: ExplorationCharacter, camera: Camera3D,
		viewport_rect: Rect2) -> Variant:
	if camera == null:
		return null
	var world_pos := IsoMetrics.cell_to_world(body.cell)
	if camera.is_position_behind(world_pos):
		return null
	var projected := camera.unproject_position(world_pos)
	var foot := IsoMetrics.camera_to_screen(projected, viewport_rect.size)
	var pixel_scale := viewport_rect.size.x / (camera.size * IsoMetrics.PX_PER_UNIT) \
			if camera.projection == Camera3D.PROJECTION_ORTHOGONAL else 1.0
	var sprite_size := Vector2(32.0, 32.0) * pixel_scale * body.artwork_scale
	var bounds := Rect2(foot - Vector2(sprite_size.x * 0.5, sprite_size.y), sprite_size)
	return bounds if viewport_rect.intersects(bounds) else null


func _place_alert_label(body: ExplorationCharacter, viewport_rect: Rect2, bounds: Rect2,
		occupied: Array[Rect2]) -> void:
	var label := _labels[body]
	var label_size := label.get_combined_minimum_size()
	label.size = label_size
	label.position = _tag_position(viewport_rect, bounds, label_size, occupied)
	label.show()
	occupied.append(Rect2(label.position, label_size).grow(TAG_GAP))


func _request_next_floor() -> void:
	if _loader == null or _floor_change_pending or not _loader.generate_next_floor():
		return
	_clear_grace()
	_floor_change_pending = true
	_guidance_dirty = true
	if _input != null:
		_input.lock(FLOOR_CHANGE_LOCK)
	_loader.generation_finished.connect(_on_floor_generation_finished, CONNECT_ONE_SHOT)


func _on_floor_generation_finished() -> void:
	_floor_change_pending = false
	_guidance_dirty = true
	if _input != null:
		_input.release(FLOOR_CHANGE_LOCK)


## Rolls every pack on the floor and puts its marker on the roster, which is also what puts
## it on the occupancy model (#184). Rolling moved here from the moment the hero arrived
## (#183): aggro has to know what it is pulling before the fight starts.
func _install_hostiles(seed_value: int) -> void:
	_encounter_rng.seed = seed_value
	_needs_enemy_variety = _encounters.size() > 1
	_intro_assigned = false
	var cells: Array[Vector2i] = []
	cells.assign(_encounters.keys())
	for index in cells.size():
		var cell := cells[index]
		var pack := _next_regular_encounter(cells.size() - index)
		_stamp_enemy_level(pack)
		register_hostile(_encounters[cell], cell, pack, false)
	var bosses: Array[ExplorationCharacter] = []
	if is_instance_valid(_boss):
		bosses.append(_boss)
	bosses.append_array(_extra_bosses)
	for body in bosses:
		var boss_spec := _boss_spec()
		_stamp_enemy_level(boss_spec)
		register_hostile(body, body.cell, boss_spec, true)


## A fresh spec for one boss marker: the floor's authored boss when it has one, else the story stub. Its entries are
## copies, so stamping one marker's level never writes into another's or into the DungeonData
func _boss_spec() -> EncounterData:
	var dungeon := GameManager.current_dungeon as DungeonData
	if dungeon != null and not dungeon.boss_encounter.is_empty():
		var authored: Dictionary = dungeon.boss_encounter
		var enemies: Array = authored.get("enemies", EncounterData.slime_default().enemies)
		return EncounterData.new(StringName(authored.get("id", &"boss")), enemies.duplicate(true), true)
	return EncounterData.boss_stub()



## The fight an NPC picks in conversation, at the level its floor's packs have reached in endless mode
func _npc_fight_spec(npc_id: StringName) -> EncounterData:
	var spec := EncounterData.character_stub(npc_id)
	if spec != null:
		_stamp_enemy_level(spec)
	return spec


## In endless mode, marks every enemy of a pack with the level its floor has reached. CombatManager teaches
## them the abilities that level unlocks from their sheet's pool when the fight spawns them
func _stamp_enemy_level(spec: EncounterData) -> void:
	if not GameManager.is_endless():
		return
	var level: int = GameManager.endless.config.enemy_level(GameManager.endless_depth())
	if level <= 1:
		return
	for enemy in spec.enemies:
		enemy["level"] = level


## The pack the next marker on the floor carries, `remaining` counting it and the markers
## after it. The variety rule saves the mixed fallback for the last marker, which is where
## the fight-time version read `_encounters.size() == 1`.
func _next_regular_encounter(remaining: int) -> EncounterData:
	# The opening fight is run-wide, so each install hands it to its first pack until the
	# player has actually fought one. Retry reuses Main's saved encounter payload.
	if not _intro_fight_started and not _intro_assigned:
		_intro_assigned = true
		return EncounterData.slime_default()
	var encounter: EncounterData
	if GameManager.is_endless():
		# Deeper floors add fighters to the pack, on top of the one the party's size picks
		encounter = EncounterData.endless_regular(_encounter_rng, PartyManager.members.size(),
				GameManager.endless_depth(), GameManager.endless.config)
	else:
		encounter = EncounterData.random_regular(_encounter_rng, PartyManager.members.size())
	if not _needs_enemy_variety:
		return encounter
	for enemy in encounter.enemies:
		if enemy.get("character") != EncounterData.SLIME_CHARACTER:
			_needs_enemy_variety = false
			return encounter
	if remaining == 1:
		return EncounterData.spitter_pack()
	return encounter


## Every hostile on the floor, newest last. Aggro reads `cell` and nothing else.
func hostiles() -> Array[Dictionary]:
	return _hostiles.duplicate()


## Puts `body` on the roster and on the world's occupancy model, so `Pathfinder` routes the
## party around it like any other occupant rather than through it (#184).
func register_hostile(body: ExplorationCharacter, cell: Vector2i, spec: EncounterData,
		is_boss: bool) -> void:
	if not is_instance_valid(body):
		return
	unregister_hostile(body)
	_hostiles.append({"body": body, "cell": cell, "spec": spec, "is_boss": is_boss})
	body.grid = _world_grid if _world_grid != null else tiles.model
	if body.grid != null:
		body.grid.move_occupant(body, cell)
	_guidance_dirty = true


## Drops `body` from the roster. `_remove_body` is what frees its cell again.
func unregister_hostile(body: ExplorationCharacter) -> void:
	for index in range(_hostiles.size() - 1, -1, -1):
		if _hostiles[index]["body"] == body:
			_hostiles.remove_at(index)
	_guidance_dirty = true


## The grid sight is measured over. `Pathfinder` already caches a `PathGrid` for the world
## and drops it on any terrain change, so borrow that rather than keep a second copy in step
## with it. Null means no grid, where every line is clear -- the same fallback the
## `Pathfinder.has_clear_line` wrapper makes.
func _sight_grid() -> PathGrid:
	var grid := Pathfinder.get_grid()
	if grid == null or not grid.rect.has_area():
		return null
	return Pathfinder._path_grid()


## Reserves each marker's cell for its first fighter. A multi-enemy pack uses the
## nearest available floor cells for its other fighters.
func _group_payload(group: Array) -> Dictionary:
	var enemies: Array[Dictionary] = []
	var anchors: Array[Vector2i] = []
	var encounter_id: StringName = &""
	var is_boss := false
	var used: Dictionary[StringName, bool] = {}
	for record in group:
		var spec := record["spec"] as EncounterData
		if spec == null:
			continue
		if encounter_id == &"" or record["is_boss"]:
			encounter_id = spec.id
		is_boss = is_boss or record["is_boss"]
		for enemy in spec.enemies:
			var entry := _unique_enemy_entry(enemy, used)
			enemies.append(entry)
			anchors.append(record["cell"])
	var payload := EncounterData.new(encounter_id, enemies, is_boss).to_dict()
	var dungeon := GameManager.current_dungeon as DungeonData
	if is_boss and dungeon != null and not dungeon.boss_encounter.is_empty():
		var authored: Dictionary = dungeon.boss_encounter.duplicate(true)
		authored.merge(payload, true)
		payload = authored
	var path_grid := _sight_grid()
	if path_grid == null:
		return payload

	var blocked: Array[Vector2i] = []
	var fighting: Array = group.map(func(record: Dictionary) -> Variant: return record["body"])
	for npc_cell: Vector2i in _npcs:
		if not fighting.has(_npcs[npc_cell]):
			blocked.append(npc_cell)
	for hostile in _hostiles:
		if not group.has(hostile):
			blocked.append(hostile["cell"])
	# The pack's extra fighters claim their cells first, so a spread-out ally can't stand on the only
	# cell next to a marker and seal it in. Party-first is the fallback for a cramped hallway or room:
	# it pushes whoever has no room further along the floor, and leaves out an extra fighter that
	# still has nowhere to stand, rather than moving the whole fight off the dungeon.
	var placed := _place_fight(path_grid, blocked, anchors, true)
	if placed.is_empty():
		placed = _place_fight(path_grid, blocked, anchors, false)
	# Only a roster without matching exploration bodies, or a floor with fewer free cells
	# than the party, still plays the encounter in the arena.
	if placed.is_empty():
		return payload
	var spawns: Array = placed[1]
	var kept: Array[Dictionary] = []
	var enemy_cells: Array[Vector2i] = []
	for index in spawns.size():
		if spawns[index] != null:
			kept.append(payload["enemies"][index])
			enemy_cells.append(spawns[index])
	payload["enemies"] = kept
	return EncounterData.with_cells(payload, placed[0], enemy_cells, blocked)


## `[party_cells, spawns]` for one placement order, or empty when the party can't all stand.
## `spawns` lines up with `anchors`, null for an extra fighter left out of the fight. The
## enemies-first order is strict: it gives up rather than push or leave out anybody.
func _place_fight(paths: PathGrid, blocked: Array[Vector2i], anchors: Array[Vector2i], enemies_first: bool) -> Array:
	var taken: Dictionary[Vector2i, bool] = {}
	for cell in blocked + anchors:
		taken[cell] = true
	# Each marker's first fighter stands on the marker itself
	var spawns: Array = []
	for anchor in anchors:
		spawns.append(null if spawns.has(anchor) else anchor)
	if enemies_first:
		var hero_cell := leader().cell
		taken[hero_cell] = true
		_spill_extras(paths, anchors, spawns, taken, -1)
		taken.erase(hero_cell)
		if spawns.has(null):
			return []
	var enemy_side: Dictionary[Vector2i, bool] = {}
	for cell in spawns:
		if cell != null:
			enemy_side[cell] = true
	var threats: Array[Vector2i] = []
	threats.assign(enemy_side.keys())
	var party_cells := _party_combat_cells(paths, taken, threats)
	if party_cells.size() != PartyManager.members.size():
		return []
	if not _settle_party(paths, party_cells, taken, enemy_side, not enemies_first):
		return []
	if not enemies_first:
		var party_side: Dictionary[Vector2i, bool] = {}
		for cell in party_cells:
			party_side[cell] = true
		_spill_extras(paths, anchors, spawns, taken, spawn_reach, party_side)
	return [party_cells, spawns]


## Gives each extra fighter still without a cell the nearest free cell it can walk to from its marker.
## With `reach` >= 0 it then looks past monsters and NPCs in the way, up to `reach` steps out, but
## never past `party_side`, so nobody starts behind the party. Claims what it hands out in `taken`.
func _spill_extras(
	paths: PathGrid, anchors: Array[Vector2i], spawns: Array, taken: Dictionary[Vector2i, bool],
	reach: int, party_side: Dictionary[Vector2i, bool] = {},
) -> void:
	for index in anchors.size():
		if spawns[index] != null:
			continue
		var anchor := anchors[index]
		var nearby := paths.steps_from([anchor], taken)
		nearby.erase(anchor)
		var cell: Variant = null
		if not nearby.is_empty():
			cell = nearby.keys()[0]
		elif reach >= 0:
			cell = _nearest_free_cell(paths, anchor, taken, party_side, reach)
		if cell != null:
			taken[cell] = true
			spawns[index] = cell


## Claims a cell in `taken` for each party member, the leader's first. With `may_move`, a member whose
## cell is taken, doubled up or not floor moves to the nearest free cell from the leader: first without
## passing the enemies, then past them as a last resort. False when someone is left without a cell.
func _settle_party(
	paths: PathGrid, cells: Array[Vector2i], taken: Dictionary[Vector2i, bool],
	enemy_side: Dictionary[Vector2i, bool], may_move: bool,
) -> bool:
	var order: Array[int] = []
	for index in cells.size():
		if _party_body(PartyManager.members[index].id) == leader():
			order.push_front(index)
		else:
			order.append(index)
	var anywhere: Dictionary[Vector2i, bool] = {}
	for index in order:
		var cell := cells[index]
		if taken.has(cell) or not tiles.model.is_walkable(cell):
			if not may_move:
				return false
			var free: Variant = _nearest_free_cell(paths, leader().cell, taken, enemy_side)
			if free == null:
				free = _nearest_free_cell(paths, leader().cell, taken, anywhere)
			if free == null:
				return false
			cell = free
			cells[index] = cell
		taken[cell] = true
	return true


## The free floor cell nearest `from`, walking past anyone in the way except `walls`, never through
## a real wall. Null when there is none within `reach` steps (any distance when negative).
func _nearest_free_cell(
	paths: PathGrid, from: Vector2i, taken: Dictionary[Vector2i, bool],
	walls: Dictionary[Vector2i, bool], reach: int = -1,
) -> Variant:
	var steps := paths.steps_from([from], walls)
	# The flood fills nearest first
	for cell: Vector2i in steps:
		if reach >= 0 and steps[cell] > reach:
			break
		if not taken.has(cell):
			return cell
	return null


## A cell for each party member, in `PartyManager` order, which is how the fight reads them.
## The line spreads out around the leader, whoever that is, since their step started the fight.
## Shorter than the roster when a member has no exploration body. `threats`, the enemies' cells,
## keep followers from opening the fight between the leader and the enemies.
func _party_combat_cells(
	paths: PathGrid, blocked: Dictionary[Vector2i, bool], threats: Array[Vector2i] = [],
) -> Array[Vector2i]:
	var bodies: Array[ExplorationCharacter] = []
	for member in PartyManager.members:
		var body := _party_body(member.id)
		if body != null:
			bodies.append(body)
	var result: Array[Vector2i] = []
	for body in bodies:
		result.append(body.cell)
	if bodies.size() != PartyManager.members.size() or not bodies.has(leader()):
		return result
	var others: Array[ExplorationCharacter] = bodies.duplicate()
	others.erase(leader())
	var other_cells: Array[Vector2i] = []
	for body in others:
		other_cells.append(body.cell)
	var closed := PartyFollow.spread_cells(leader().cell, other_cells, paths, blocked, 2, 4, threats)
	for index in bodies.size():
		# spread_cells answers with the leader first, then the others as they were given
		result[index] = closed[others.find(bodies[index]) + 1]
	return result


## The exploration body of a party member, null when they have none on this floor
func _party_body(id: StringName) -> ExplorationCharacter:
	if id == PartyManager.HERO.id:
		return hero
	for unit in [leader()] + party_follow.followers:
		if is_instance_valid(unit) and unit.get_meta(&"npc_id", &"") == id:
			return unit as ExplorationCharacter
	return null


func _on_dialogue_finished(outcome: StringName) -> void:
	if not is_instance_valid(_talking_to):
		return
	var body := _talking_to
	_talking_to = null
	_guidance_dirty = true
	match outcome:
		&"recruit":
			_npcs.erase(body.cell)
			body.grid = tiles.model
			body.grid.move_occupant(body, body.cell)
			party_follow.add_follower(body)
			var label := _labels[body]
			label.text += " (Ally)"
			label.add_theme_color_override(&"font_color", TurnOrderBar.ALLY_COLOR)
		&"combat":
			var spec := _npc_fight_spec(body.get_meta(&"npc_id"))
			_start_encounter([{"body": body, "cell": _npcs.find_key(body), "spec": spec, "is_boss": false}], false)
			#_pending_group = [body]


## Replace exploration sprites with the combat fighters on the same terrain.
## Idle enemies already occupy their cells. Give nonblocking dialogue NPCs
## temporary occupancy so combat AI and area movement also route around them.
func begin_in_place_combat() -> void:
	if not _combat_bodies.is_empty():
		return
	_joined_group.clear()
	_used_enemy_ids.clear()
	for body in _pending_group:
		var record := _hostile_record(body)
		var spec := record.get("spec") as EncounterData
		if spec == null:
			continue
		for enemy in spec.enemies:
			_unique_enemy_entry(enemy, _used_enemy_ids)
	_combat_bodies.assign([leader()] + party_follow.followers + _pending_group)
	for body in _combat_bodies:
		if not is_instance_valid(body):
			continue
		mover.finish_step(body)
		body.hide()
		tiles.model.remove_occupant(body)
	for npc: ExplorationCharacter in _npcs.values():
		if _pending_group.has(npc):
			continue
		if not tiles.model.has_occupant(npc):
			tiles.model.move_occupant(npc, npc.cell)
			_combat_bystanders.append(npc)


## Pulls idle hostiles into an in-place fight, checked between turns
## A party member or any living fighter pulls what it can see within `combat_join_range`.
## Both living and knocked-out fighters reserve space for spawns.
func pull_joiners(
	living_cells: Array[Vector2i], occupied_cells: Array[Vector2i], party_cells: Array[Vector2i] = [],
) -> Array[Dictionary]:
	if _combat_bodies.is_empty() or living_cells.is_empty():
		return []
	var idle_hostiles: Array[Dictionary] = []
	for record in _hostiles:
		var body := record.get("body") as ExplorationCharacter
		if not is_instance_valid(body):
			continue
		if _pending_group.has(body) or _joined_group.has(body):
			continue
		idle_hostiles.append(record)
	if idle_hostiles.is_empty():
		return []
	var path_grid := _sight_grid()
	var pulled := AggroQuery.find_joiners(living_cells, idle_hostiles, path_grid, combat_join_range, party_cells, combat_join_range)
	if pulled.is_empty():
		return []

	var base_taken: Dictionary[Vector2i, bool] = {}
	for cell in occupied_cells:
		base_taken[cell] = true
	for cell in _npcs:
		base_taken[cell] = true
	var pulled_bodies: Dictionary[ExplorationCharacter, bool] = {}
	for record in pulled:
		pulled_bodies[record["body"]] = true
	for record in idle_hostiles:
		if not pulled_bodies.has(record["body"]):
			base_taken[record["cell"]] = true

	var reserved: Dictionary[Vector2i, bool] = base_taken.duplicate()
	for record in pulled:
		reserved[record["cell"]] = true

	var join_entries: Array[Dictionary] = []
	for record in pulled:
		var body := record["body"] as ExplorationCharacter
		var spec := record.get("spec") as EncounterData
		if spec == null or spec.enemies.is_empty():
			continue
		var anchor: Vector2i = record["cell"]
		var pack_entries: Array[Dictionary] = []
		var pack_taken: Dictionary[Vector2i, bool] = reserved.duplicate()
		var pack_used: Dictionary[StringName, bool] = _used_enemy_ids.duplicate()
		var anchor_used := base_taken.has(anchor) \
				or (tiles != null and tiles.model != null and not tiles.model.is_walkable(anchor))
		var is_boss := bool(record.get("is_boss", false))
		var fits := true
		for enemy in spec.enemies:
			var cell: Vector2i = anchor
			if anchor_used:
				if path_grid == null:
					fits = false
					break
				var nearby := path_grid.steps_from([anchor], pack_taken)
				nearby.erase(anchor)
				if nearby.is_empty():
					fits = false
					break
				cell = nearby.keys()[0]
			anchor_used = true
			pack_taken[cell] = true
			var entry := _unique_enemy_entry(enemy, pack_used)
			var join_entry := {"spec": entry, "cell": cell}
			if is_boss:
				join_entry["is_boss"] = true
			pack_entries.append(join_entry)
		if not fits:
			continue
		for item in pack_entries:
			var cell: Vector2i = item["cell"]
			base_taken[cell] = true
			reserved[cell] = true
		_used_enemy_ids = pack_used
		mover.finish_step(body)
		body.hide()
		tiles.model.remove_occupant(body)
		_joined_group.append(body)
		_combat_bodies.append(body)
		_show_alert_mark(body)
		join_entries.append_array(pack_entries)
	return join_entries


static func _unique_enemy_entry(enemy: Dictionary, used: Dictionary[StringName, bool]) -> Dictionary:
	var entry := enemy.duplicate()
	var base_id := StringName(entry.get("id", &"enemy"))
	var unique_id := base_id
	var suffix := 2
	while used.has(unique_id):
		unique_id = StringName("%s_%d" % [base_id, suffix])
		suffix += 1
	used[unique_id] = true
	entry["id"] = unique_id
	return entry


func _hostile_record(body: ExplorationCharacter) -> Dictionary:
	for record in _hostiles:
		if record.get("body") == body:
			return record
	return {}


## A defeat restores the exploration bodies at their original cells for Retry.
## On victory the party resumes marching from the fighter's final hero cell.
func end_in_place_combat(final_hero_cell: Variant) -> void:
	if _combat_bodies.is_empty():
		return
	for npc in _combat_bystanders:
		if is_instance_valid(npc):
			tiles.model.remove_occupant(npc)
	_combat_bystanders.clear()
	if final_hero_cell is Vector2i:
		_regroup_after_combat(final_hero_cell)
	for body in _combat_bodies:
		if is_instance_valid(body) and not body.is_queued_for_deletion():
			if body.grid == tiles.model:
				tiles.model.move_occupant(body, body.cell)
			body.show()
	_combat_bodies.clear()
	party_follow.reset_after_combat()


func _regroup_after_combat(destination: Vector2i) -> void:
	var paths := _sight_grid()
	if paths == null or not tiles.model.is_walkable(destination) or tiles.model.is_occupied(destination) \
			or _npcs.has(destination):
		return
	var blocked: Dictionary[Vector2i, bool] = {}
	for cell in tiles.model.occupied_cells():
		blocked[cell] = true
	for cell in _npcs:
		blocked[cell] = true
	if _exit_cell.x >= 0 and _exit_cell != destination:
		blocked[_exit_cell] = true
	var parking := paths.steps_from([destination], blocked)
	parking.erase(destination)
	var followers: Array[Node3D] = party_follow.followers.filter(is_instance_valid)
	if parking.size() < followers.size():
		return
	hero.cell = destination
	var ahead := destination
	var taken: Dictionary[Vector2i, bool] = {}
	for follower in followers:
		var spot := _parking_behind(ahead, destination, parking, taken)
		follower.cell = spot
		taken[spot] = true
		ahead = spot


func _on_combat_ended(won: bool) -> void:
	# On defeat the initial group stays in _pending_group across Retry, while mid-fight
	# joiners return to idle hostiles on the map.
	if not won:
		_joined_group.clear()
		return
	# The hero leads again after a win. Runs before Main regroups the party on their fighter.
	party_follow.set_leader(hero)
	var group: Array[ExplorationCharacter] = []
	group.append_array(_pending_group)
	group.append_array(_joined_group)
	_pending_group.clear()
	_joined_group.clear()
	_used_enemy_ids.clear()
	for body in group:
		if not is_instance_valid(body):
			continue
		if body == _boss:
			_boss = null
		if body == _boss:
			_boss = null
		elif _extra_bosses.has(body):
			_extra_bosses.erase(body)
		elif _npcs.get(body.cell) == body:
			_npcs.erase(body.cell)
			# A recruit beaten in endless mode stays beaten, rather than turning up on every floor for 75 XP
			if GameManager.is_endless() and body.has_meta(&"npc_id"):
				GameManager.endless.defeated[body.get_meta(&"npc_id")] = true
		else:
			_encounters.erase(body.cell)
		unregister_hostile(body)
		_remove_body(body)
	_guidance_dirty = true
