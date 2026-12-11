extends Node
## Root view: state visibility + combat/dialogue entry points for other systems/UI.

@onready var world: Node = $World
@onready var combat: Node = $Combat
@onready var dialogue_runner: Node = $DialogueRunner
@onready var input_controller: InputController = $InputController
@onready var _combat_view := combat.get_node_or_null(^"CombatView") as CombatView
@onready var _world_rig := world.get_node_or_null(^"CameraRig") as CameraRig
@onready var _world_tiles := world.get_node_or_null(^"TileController") as TileController
@onready var _world_entities: Node = world.get_node_or_null(^"WorldEntities")
@onready var _hero := world.get_node_or_null(^"Characters/Hero") as ExplorationCharacter
@onready var _party_follow := world.get_node_or_null(^"PartyFollow") as PartyFollow
@onready var _camera_anchor := world.get_node_or_null(^"PartyCameraAnchor") as PartyCameraAnchor

## Re-sent on retry so you re-fight the same enemies.
var _last_encounter: Dictionary = {}
## Whether the fight now starting stands on the dungeon grid (#185), so `_apply_state` knows
## whether to leave the world on screen. Decided before the state changes, because the state
## change is what calls `_apply_state`.
var _encounter_in_place: bool = false


func _ready() -> void:
	input_controller.day_night_preview_requested.connect($DayNightCycle.toggle_preview)
	# Main owns both the world and the input, so it is the one place that joins them.
	var cursor := world.get_node_or_null(^"CellCursor") as CellCursor
	if cursor != null:
		cursor.bind_input(input_controller)
	# The mover reads its cells off `EventBus.cell_clicked` like everything else; the
	# input controller is only so it can hold input still while a walk is tweening.
	var mover := world.get_node_or_null(^"UnitMover") as UnitMover
	if mover != null:
		mover.bind_input(input_controller)
	if _world_rig != null:
		_world_rig.bind_input(input_controller)
		if _camera_anchor != null:
			_camera_anchor.bind_input(input_controller)
		# Main connects after WorldEntities, so the hero is already on the new floor.
		EventBus.grid_ready.connect(_on_world_grid_ready)
		_snap_world_camera()
	if _party_follow != null:
		_party_follow.bind_input(input_controller)
		_party_follow.leader_changed.connect(_on_party_leader_changed)
	var dialogue_box := get_node_or_null(^"UI/DialogueBox") as DialogueBox
	if dialogue_box != null:
		dialogue_box.runner = dialogue_runner
	# The menus take pause and cancel as intents instead of reading Escape themselves, so
	# they need the controller the same way the world does. `has_method` rather than a cast
	# because `ui/menus.gd` declares no `class_name`.
	var menus := get_node_or_null(^"UI/Menus")
	if menus != null and menus.has_method(&"bind_input"):
		menus.bind_input(input_controller)
		menus.bind_dungeon_loader(world.get_node_or_null(^"DungeonLoader") as DungeonLoader)
	# The level-up picker follows the same rule as the menus: a focus ring only for the keyboard and pad
	var picker := get_node_or_null(^"UI/LevelUpPicker") as LevelUpPicker
	if picker != null:
		picker.bind_input(input_controller)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.encounter_started.connect(_on_encounter_started)
	EventBus.combat_ended.connect(_on_combat_ended)
	if combat != null and combat.has_signal(&"turn_finished"):
		combat.turn_finished.connect(_on_combat_turn_finished)
	_apply_state(GameManager.current_state)
	print(
		"[Main] boot OK | state=%s | party=%s"
		% [
			String(GameManager.State.keys()[GameManager.current_state]),
			PartyManager.members[0].display_name if PartyManager.members.size() else "empty",
		]
	)


func _on_encounter_started(encounter_data: Dictionary) -> void:
	# `change_state` emits, so `_apply_state` runs inside it and has to know already.
	var was_in_place := _encounter_in_place
	_encounter_in_place = EncounterData.payload_in_place(encounter_data)
	if _combat_view != null:
		_combat_view.prepare_world_camera(_world_rig if _encounter_in_place else null)
	if not GameManager.change_state(GameManager.State.COMBAT):
		if _combat_view != null:
			_combat_view.prepare_world_camera(null)
		_encounter_in_place = was_in_place
		return
	_last_encounter = encounter_data
	if _encounter_in_place and _world_entities != null:
		_world_entities.begin_in_place_combat()
	if combat.has_method("start_battle"):
		combat.start_battle(encounter_data)


## Checked after every turn of an in-place fight, so an ally walking into view pulls the enemy in
func _on_combat_turn_finished() -> void:
	if not _encounter_in_place or _world_entities == null or combat == null or not combat.in_place:
		return
	var join_entries: Array = _world_entities.pull_joiners(
		combat.fighter_cells(), combat.fighter_cells(true), combat.party_cells(),
	)
	if not join_entries.is_empty():
		combat.join(join_entries)


func _on_combat_ended(won: bool) -> void:
	if _encounter_in_place and _world_entities != null:
		var final_hero_cell: Variant = null
		if won:
			for child in combat.get_children():
				if child is Character and child.is_player_side and not child.is_queued_for_deletion() \
						and child.data.id == PartyManager.HERO.id:
					final_hero_cell = child.cell
					break
		_world_entities.end_in_place_combat(final_hero_cell)
	if not won:
		print("[Main] GAME OVER — UI should call Main.request_retry()")


## Public API for Game Over UI / tests.
func request_retry() -> void:
	if not GameManager.is_state(GameManager.State.GAME_OVER):
		return
	if not PartyManager.has_snapshot():
		push_error("Main: cannot retry — no party snapshot")
		return
	PartyManager.restore_snapshot()
	print("[Main] retry — snapshot restored | %s" % _party_hp_summary())
	EventBus.encounter_started.emit(_last_encounter)


func _party_hp_summary() -> String:
	var parts: PackedStringArray = []
	for member in PartyManager.members:
		parts.append("%s %d/%d" % [member.display_name, member.hp, member.max_hp])
	return ", ".join(parts)


func _on_state_changed(new_state: int) -> void:
	if new_state != GameManager.State.COMBAT and new_state != GameManager.State.PAUSE \
			and _world_entities != null:
		_world_entities.end_in_place_combat(null)
	_apply_state(new_state)
	if new_state == GameManager.State.EXPLORATION:
		_snap_world_camera()


func _on_world_grid_ready(grid: GridModel) -> void:
	if _world_tiles != null and grid == _world_tiles.model:
		_snap_world_camera()


func _snap_world_camera() -> void:
	if _world_rig == null or _world_tiles == null or _world_tiles.model == null:
		return
	_world_rig.bounds = _world_tiles.model.rect
	_world_rig.follow(_camera_target(), true)


## Pans across to whoever the player picked. A change made during a fight or a floor load
## is left to the snap on the way back, since the fight is using this camera.
func _on_party_leader_changed(_leader: Node3D) -> void:
	if _world_rig != null and GameManager.is_state(GameManager.State.EXPLORATION):
		_world_rig.follow(_camera_target())


func _apply_state(state: int) -> void:
	if state == GameManager.State.PAUSE:
		return  # keep the current view under the pause menu
	var in_combat := state == GameManager.State.COMBAT
	# A fight standing on the dungeon grid keeps the dungeon on screen and processing: it is
	# the floor the fight is on. Everything under `World` that acts does so only in
	# EXPLORATION, so nothing there moves while the fight runs. An arena fight hides the
	# world as it always did.
	var world_active := state != GameManager.State.MAIN_MENU and (not in_combat or _encounter_in_place)
	$DayNightCycle.set_in_place_combat(in_combat and _encounter_in_place)
	_set_branch_active(world, world_active)
	# Active either way. In place it contributes only its overlays, HUD, cursor, animator and
	# dice -- what it draws there is `CombatView`'s to decide, not this branch's to switch off.
	_set_branch_active(combat, in_combat)


func _set_branch_active(node: Node, active: bool) -> void:
	if node is Node3D:
		(node as Node3D).visible = active
	elif node is CanvasItem:
		(node as CanvasItem).visible = active
	node.process_mode = (
		Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	)

## The party's weighted middle, or just the leader in a scene without the anchor
func _camera_target() -> Node3D:
	if _camera_anchor != null:
		_camera_anchor.refresh()
		return _camera_anchor
	return _party_follow.leader if _party_follow != null else _hero
