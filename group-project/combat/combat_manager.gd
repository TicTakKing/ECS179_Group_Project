extends Node3D
## Runs battles via TurnQueue + CommandQueue (Combat Rules 11/10: initiative, action / bonus / move).
## Enemy turns come from AIPort. Player turns: combat UI calls move_current / use_ability / end_turn.

const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const TurnQueueScript := preload("res://combat/turn_queue.gd")
const AIPortScript := preload("res://combat/ai_port.gd")
const MoveCommandScript := preload("res://combat/commands/move_command.gd")
const AbilityCommandScript := preload("res://combat/commands/ability_command.gd")
const TURN_DELAY_SEC := 0.2
## Longest a turn waits on its animations, so one that never finishes can't hold the fight
const ANIMATION_WAIT_CAP_SEC := 6.0
## Steps from the calling enemy an add may land, so adds arrive beside it rather than across the field
const ADD_REACH := 3

signal _player_turn_ended
signal round_started(round_number: int)
## Between two turns while both sides still stand, once any adds are in, so a check that adds fighters lands where adds do
signal turn_finished
signal manual_turn_exhausted

## For the combat UI's initiative bar icons (Macie: done / in progress / not started).
enum TurnStatus { NOT_STARTED, IN_PROGRESS, DONE }

## Standalone combat can run both sides. The live HUD starts each battle in manual mode.
@export var auto_play_party: bool = true
## Plays out each turn's walks and swings before the next turn starts, off for checks that only want the outcome
@export var pace_to_animations: bool = true
## Shows the moves and abilities, null leaves turns unpaced
@export var animator: CombatAnimator

## Whose turn it is (null between turns). UI reads this.
var current_actor: Character
## True while this fight stands on the dungeon grid at the fighters' own cells (#186), false
## for an arena fight on the fixed rows. Read off the payload at the top of `start_battle`;
## `CombatView` reads it to decide whether to take a board.
var in_place: bool = false
## Cells no fighter may be placed on or called onto: the NPCs and the idle hostiles standing
## around an in-place fight. Empty for the arena.
var blocked_cells: Dictionary[Vector2i, bool] = {}
var _party: Array[Character] = []
var _enemies: Array[Character] = []
var _queue = TurnQueueScript.new()
var _running: bool = false
var _manual_turn_waiting := false
var _manual_turn_used_all_budgets := false
var _manual_mode_requested := false
## Bumped per battle so a stale loop from an aborted battle can't keep running.
var _battle_id: int = 0
## Which round the fight is on, starting at 1.
var round_number: int = 0
var _done_this_round: Dictionary[Character, bool] = {}
var _last_position: int = -1
## Where the current fighter stood before each move this turn, for undo. Cleared once they act.
var _move_history: Array[Dictionary] = []
## Adds waiting on an enemy's HP, by that enemy: at (fraction of its max HP) and enemies (entries to spawn)
var _pending_adds: Dictionary[Character, Dictionary] = {}
## Forms waiting on an enemy's HP, by that enemy: each a below (fraction of max HP) and stats to take, highest first
var _pending_forms: Dictionary[Character, Array] = {}
## XP an enemy is worth when its spec sets "xp" (an NPC turned hostile), in place of its sheet's xp_value
var _xp_rewards: Dictionary[Character, int] = {}
## Extra XP for landing killing blows this fight, by the id of whoever landed them (endless mode)
var _kill_bonus: Dictionary[StringName, int] = {}
## The party's own cells for an in-place fight, aligned with `PartyManager.members`. Empty otherwise.
var _party_cells: Array[Vector2i] = []
## Whether this fight includes the floor boss (promoted if a boss joins mid-fight).
var _is_boss: bool = false
## Standing fighters' cells and HP as the round began, so a round where nothing changed stands out
var _round_snapshot: Dictionary = {}
## Whether anyone used an ability on the other side this round, since armor can cut a real attack to no damage
var _engaged_this_round := false
## Rounds in a row with no step, no HP change and no attack on the other side
var _still_rounds := 0


func _ready() -> void:
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.ability_used.connect(func(actor, target, _ability, _amount) -> void: _note_engagement(actor, [target]))
	EventBus.ability_area_used.connect(func(actor, _cell, _ability, impacts: Array) -> void:
		_note_engagement(actor, impacts.map(func(impact: Dictionary) -> Variant: return impact.get("target"))))
	EventBus.killing_blow.connect(_on_killing_blow)


func start_battle(encounter_data: Dictionary = {}) -> void:
	if _running:
		push_warning("CombatManager: battle already running")
		return

	_is_boss = bool(encounter_data.get("is_boss", false))
	_adopt_placement(encounter_data)
	PartyManager.take_snapshot()
	_clear_fighters()
	_spawn_party()
	_spawn_enemies(encounter_data)
	for actor in _all_combatants():
		actor.initiative = randi_range(1, 20) + actor.data.dexterity
	_queue.reset(_all_combatants())
	round_number = 1
	_done_this_round.clear()
	_round_snapshot = _standing_snapshot()
	_engaged_this_round = false
	_still_rounds = 0
	_last_position = -1
	_running = true
	_manual_mode_requested = false
	_battle_id += 1
	var battle := _battle_id
	print(
		"[Combat] start | party=%d enemies=%d boss=%s"
		% [_party.size(), _enemies.size(), _is_boss]
	)
	# A shapeshifter opens the fight by laughing in its own body, then putting on its first form
	_reveal_forms(_enemies)
	await _forms_played(battle)
	if not _running or battle != _battle_id:
		return

	while _running and battle == _battle_id:
		if _living_count(_enemies) == 0:
			_finish(true, _is_boss)
			return
		if _living_count(_party) == 0:
			_finish(false, _is_boss)
			return

		var actor: Character = _queue.next_actor()
		if actor == null:
			_finish(false, _is_boss)
			return

		_track_round(actor)
		if not _running or battle != _battle_id:
			return
		if _manual_mode_requested:
			auto_play_party = false
			_manual_mode_requested = false
		current_actor = actor
		_manual_turn_used_all_budgets = false
		_move_history.clear()
		actor.start_turn()
		if not actor.is_knocked_out():
			for feat in actor.feats():
				feat.on_turn_start(actor, _all_combatants())
		if actor.is_stunned() and not actor.is_knocked_out():
			EventBus.turn_skipped.emit(actor)
		elif not actor.is_knocked_out():
			var manual_turn := actor.is_player_side and not auto_play_party
			_manual_turn_waiting = manual_turn
			EventBus.turn_started.emit(actor)
			EventBus.combat_state_changed.emit()
			if manual_turn:
				if _manual_turn_waiting:
					await _player_turn_ended
			else:
				_take_turn(actor)
				# Played out while it's still this fighter's turn, so the turn mark stays on it until it's done
				await _animations_played(battle)
		if not _running or battle != _battle_id:
			return
		# After the turn, so a 1-turn Stun skips exactly one turn and Bless 3 covers 3 attacks
		actor.tick_status_effects()
		_done_this_round[actor] = true
		current_actor = null
		# The next turn waits for this one to finish playing, or its damage would show before the swings ahead of it
		# A player's turn is closed by then, so nothing more can be clicked while the last of it plays
		await _animations_played(battle)
		if not _running or battle != _battle_id:
			return
		if _manual_turn_used_all_budgets:
			manual_turn_exhausted.emit()
		# Between turns, so adds never arrive in the middle of someone's move
		_call_adds()
		# Only while both sides stand, so the blow that ends a fight never pulls a new one into it
		if _living_count(_enemies) > 0 and _living_count(_party) > 0:
			turn_finished.emit()
		# After the adds, which judge the threshold on the HP the blow left, before a new form's rounding moves it
		_take_forms()
		await _forms_played(battle)
		if not _running or battle != _battle_id:
			return

		EventBus.combat_state_changed.emit()
		# process_always=false: the timer freezes while the game is paused.
		await get_tree().create_timer(TURN_DELAY_SEC, false).timeout

## Holds the next turn until any shapeshifting has finished playing
func _forms_played(battle: int) -> void:
	if not pace_to_animations:
		return
	var waited := 0.0
	while battle == _battle_id and waited < ANIMATION_WAIT_CAP_SEC and _enemies.any(_is_transforming):
		await get_tree().process_frame
		if not get_tree().paused:
			waited += get_process_delta_time()

## Has every shapeshifter among fighters show its first disguise going on
func _reveal_forms(fighters: Array[Character]) -> void:
	for fighter in fighters:
		if is_instance_valid(fighter.visuals) \
				and fighter.visuals.has_form(fighter.data.stats.form_anim_prefix):
			fighter.visuals.reveal()


# Untyped, since an enemy in the list may already have been freed
func _is_transforming(fighter: Variant) -> bool:
	return is_instance_valid(fighter) and is_instance_valid(fighter.visuals) \
			and fighter.visuals.state == &"transform"

## Waits until the animator has shown everything queued, the cap and leaving the battle both ending the wait early
func _animations_played(battle: int) -> void:
	if not pace_to_animations:
		return
	var waited := 0.0
	while is_instance_valid(animator) and (animator.is_playing() or animator.pending_count() > 0):
		if battle != _battle_id or waited >= ANIMATION_WAIT_CAP_SEC:
			return
		await get_tree().process_frame
		# Time paused doesn't count, since the animations hold still with the game
		if not get_tree().paused:
			waited += get_process_delta_time()


## Player turn API (combat UI). Each returns false and spends nothing if the move/ability isn't allowed.
## Other living fighters block the route and the destination, the same rule AIPort uses.
func move_current(cell: Vector2i) -> bool:
	if not has_manual_turn():
		return false
	var actor := current_actor
	var before := {"cell": actor.cell, "moves_left": actor.moves_left}
	if not _run_player_command(MoveCommandScript.new(actor, cell, _cells_of_others(actor))):
		return false
	if current_actor == actor and has_manual_turn():
		_move_history.append(before)
	return true


func use_ability(ability: AbilityData, target: Character) -> bool:
	# Everyone, so splash feats such as Splinter can find a neighbour. walk_and_use comes through here too
	var command := AbilityCommandScript.new(current_actor, target, ability, null, _all_combatants())
	command.blocked_cells = blocked_cells
	if not _run_player_command(command):
		return false
	_move_history.clear()  # moves before an action are locked in
	return true


func use_ability_at(ability: AbilityData, cell: Vector2i) -> bool:
	if not can_target_cell(ability, cell):
		return false
	# Everyone, so `affects` decides who an area catches, allies included
	var command := AbilityCommandScript.new(current_actor, null, ability, cell, _all_combatants())
	command.blocked_cells = blocked_cells
	if not _run_player_command(command):
		return false
	_move_history.clear()
	return true


func can_target_cell(ability: AbilityData, cell: Vector2i) -> bool:
	if not (has_manual_turn() and ability != null and current_actor.can_pay(ability.cost) \
			and current_actor.data.can_use(ability) and ability.can_aim_at_cell(current_actor.cell, cell, Pathfinder)):
		return false
	# A teleport needs somewhere to land: no one standing, downed or bystanding there
	return not ability.teleports or (not _cells_of_others(current_actor).has(cell) \
			and not fighter_cells(true).has(cell))


## Puts the current fighter back where they were before their last move, refunding the steps.
## Only moves since their last ability can be undone.
func undo_move() -> bool:
	if not can_undo_move():
		return false
	var before: Dictionary = _move_history.pop_back()
	current_actor.cell = before["cell"]
	current_actor.moves_left = before["moves_left"]
	EventBus.combat_state_changed.emit()
	return true


func can_undo_move() -> bool:
	return has_manual_turn() and not _move_history.is_empty()

## Where the current fighter would walk to use melee `ability` on `target`: the reachable cell
## with the fewest steps that it reaches from. Null when it reaches already, or nowhere is close enough
func approach_cell(ability: AbilityData, target: Character) -> Variant:
	if not has_manual_turn() or ability == null or not ability.is_melee():
		return null
	if not is_instance_valid(target) or target.is_knocked_out() or not _candidates(ability).has(target):
		return null
	if not current_actor.can_pay(ability.cost) or not current_actor.data.can_use(ability):
		return null
	if ability.reaches(current_actor.cell, target.cell, Pathfinder):
		return null
	var reach := reachable_cells()
	var best: Variant = null
	for cell: Vector2i in reach:
		if ability.reaches(cell, target.cell, Pathfinder) and (best == null or reach[cell] < reach[best]):
			best = cell
	return best


## Who melee `ability` can't reach yet, but could after a walk this turn
func approach_targets_for(ability: AbilityData) -> Array[Character]:
	var out: Array[Character] = []
	if current_actor == null or ability == null or not ability.is_melee():
		return out
	for target in _candidates(ability):
		if approach_cell(ability, target) != null:
			out.append(target)
	return out


## Uses `ability` on `target`, first walking into reach if it's a melee ability that can't reach yet
## All or nothing: if the ability is refused after the walk, the walk is undone
func walk_and_use(ability: AbilityData, target: Character) -> bool:
	var stand: Variant = approach_cell(ability, target)
	if stand == null:
		return use_ability(ability, target)
	if not move_current(stand):
		return false
	if use_ability(ability, target):
		return true
	undo_move()
	return false


# -- queries for the combat UI -------------------------------------------------------------

## Living fighters in turn order.
func turn_order() -> Array[Character]:
	return _queue.order()


## Cells of the living party fighters, the hero and allies
func party_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for fighter in _party:
		if is_instance_valid(fighter) and not fighter.is_knocked_out():
			cells.append(fighter.cell)
	return cells


## Fighter cells in spawn order. Include knocked-out fighters when reserving spawn space.
func fighter_cells(include_knocked_out: bool = false) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for fighter in _all_combatants():
		if is_instance_valid(fighter) and (include_knocked_out or not fighter.is_knocked_out()):
			cells.append(fighter.cell)
	return cells


## Where actor sits in the full turn order, knocked-out fighters included, or -1
func turn_position(actor: Character) -> int:
	return _queue.position_of(actor)


func turn_status(actor: Character) -> TurnStatus:
	if actor == current_actor:
		return TurnStatus.IN_PROGRESS
	return TurnStatus.DONE if _done_this_round.has(actor) else TurnStatus.NOT_STARTED


## Cells the current fighter can move to this turn, mapped to the steps each costs.
## Other fighters block the way and can't be stood on. Empty outside a turn.
func reachable_cells() -> Dictionary[Vector2i, int]:
	var cells: Dictionary[Vector2i, int] = {}
	if current_actor == null:
		return cells
	var others := _cells_of_others(current_actor)
	cells = Pathfinder.reachable(current_actor.cell, current_actor.moves_left, others)
	cells.erase(current_actor.cell)
	return cells


## Who the current fighter could use ability on right now (range, cost and uses all checked).
func targets_for(ability: AbilityData) -> Array[Character]:
	var out: Array[Character] = []
	if current_actor == null or ability == null:
		return out
	for target in _candidates(ability):
		if AbilityCommandScript.new(current_actor, target, ability).can_execute():
			out.append(target)
	return out


## Why ability can't be used right now, for greying out its button and the tooltip. "" when it can.
func why_not(ability: AbilityData) -> String:
	if current_actor == null:
		return "Not your turn"
	if not current_actor.can_pay(ability.cost):
		match ability.cost:
			AbilityData.Cost.ACTION:
				return "No action left"
			AbilityData.Cost.BONUS_ACTION:
				return "No bonus action left"
			_:
				return "Needs your action and bonus action"
	if not current_actor.data.can_use(ability):
		return "No uses left"
	if ability.target == AbilityData.Target.CELL:
		for y in range(-ability.max_range, ability.max_range + 1):
			for x in range(-ability.max_range, ability.max_range + 1):
				if ability.can_aim_at_cell(current_actor.cell, current_actor.cell + Vector2i(x, y), Pathfinder):
					return ""
		return "No cell in range"
	if targets_for(ability).is_empty() and approach_targets_for(ability).is_empty():
		return "No downed ally in range" if ability.revives else "No target in range"
	return ""


func _candidates(ability: AbilityData) -> Array[Character]:
	var own: Array[Character] = _party if current_actor.is_player_side else _enemies
	var other: Array[Character] = _enemies if current_actor.is_player_side else _party
	match ability.target:
		AbilityData.Target.SELF:
			return [current_actor] as Array[Character]
		AbilityData.Target.ALLY:
			return own
		AbilityData.Target.ENEMY, AbilityData.Target.CELL:
			return other
	return _all_combatants()


## A fighter earlier in the order than the last one means the order wrapped: a new round.
func _track_round(actor: Character) -> void:
	var position: int = _queue.position_of(actor)
	var wrapped := position <= _last_position
	_last_position = position
	if wrapped:
		round_number += 1
		_done_this_round.clear()
		_check_stalemate()
		if not _running:
			return
		round_started.emit(round_number)


## Breaks a fight where neither side can reach the other, seen as a full round with nothing changed
## The first still round frees the bystanders' cells, since an NPC or idle enemy in a corridor is the usual wall
## A second ends an ordinary fight as won, and the enemies nobody reached leave the floor without giving XP
## A story boss fight only gets the first step, because the story run can only end on the boss
func _check_stalemate() -> void:
	var snapshot := _standing_snapshot()
	if snapshot == _round_snapshot and not _engaged_this_round:
		_still_rounds += 1
	else:
		_still_rounds = 0
	_round_snapshot = snapshot
	_engaged_this_round = false
	if _still_rounds == 1 and not blocked_cells.is_empty():
		print("[Combat] stalemate | bystanders stop blocking")
		blocked_cells.clear()
	elif _still_rounds >= 2 and (not _is_boss or GameManager.is_endless()):
		print("[Combat] stalemate | the enemies nobody can reach leave")
		_finish(true)


## Each standing fighter's cell and HP, keyed by fighter
func _standing_snapshot() -> Dictionary:
	var snapshot := {}
	for fighter in _all_combatants():
		if is_instance_valid(fighter) and not fighter.is_knocked_out():
			snapshot[fighter] = [fighter.cell, fighter.data.hp]
	return snapshot


func _note_engagement(actor: Variant, targets: Array) -> void:
	if not _running or not actor is Character:
		return
	for target: Variant in targets:
		if target is Character and target.is_player_side != actor.is_player_side:
			_engaged_this_round = true


func end_turn() -> void:
	if has_manual_turn():
		_release_manual_turn()


func request_party_autoplay(enabled: bool) -> void:
	if not _running or not GameManager.is_state(GameManager.State.COMBAT):
		return
	_manual_mode_requested = not enabled and auto_play_party
	if enabled:
		auto_play_party = true
		# Finish the current manual turn. The AI starts at the next turn boundary.
		_release_manual_turn()
	EventBus.combat_state_changed.emit()


func party_autoplay_requested() -> bool:
	return auto_play_party and not _manual_mode_requested


func _release_manual_turn() -> void:
	if _manual_turn_waiting:
		_manual_turn_waiting = false
		_player_turn_ended.emit()


func has_manual_turn() -> bool:
	return _running and _manual_turn_waiting and current_actor != null and not auto_play_party


func _run_player_command(command) -> bool:
	if not has_manual_turn() or not command.can_execute():
		return false
	var actor := current_actor
	command.execute()
	EventBus.combat_state_changed.emit()
	if _living_count(_enemies) == 0:
		end_turn()
	elif current_actor == actor and has_manual_turn() and not _has_anything_left(actor):
		# Close manual input now. The turn loop still drains the command's animation.
		_manual_turn_used_all_budgets = true
		end_turn()
		EventBus.combat_state_changed.emit()
	return true


## Whether the current fighter could still do something: step to a cell, or use an ability now
## An unspent action with nothing in reach counts as nothing left, so the turn ends without End Turn
func _has_anything_left(actor: Character) -> bool:
	if not reachable_cells().is_empty():
		return true
	for ability: AbilityData in actor.data.abilities:
		if why_not(ability).is_empty():
			return true
	return false


func _cells_of_others(actor: Character) -> Dictionary[Vector2i, bool]:
	var cells := blocked_cells.duplicate()
	for fighter in _all_combatants():
		if fighter != actor and is_instance_valid(fighter) and not fighter.is_knocked_out():
			cells[fighter.cell] = true
	return cells


func _on_state_changed(new_state: int) -> void:
	# PAUSE keeps the fight alive; it resumes on unpause.
	if new_state not in [GameManager.State.COMBAT, GameManager.State.PAUSE] and _running:
		_running = false
		_is_boss = false
		_release_manual_turn()
		_clear_fighters()


func _take_turn(actor: Character) -> void:
	var foes: Array[Character] = _enemies if actor.is_player_side else _party
	var allies: Array[Character] = _party if actor.is_player_side else _enemies
	AIPortScript.build_turn(actor, foes, allies, blocked_cells).execute_all()


func _finish(won: bool, was_boss: Variant = null) -> void:
	var boss_fight := _is_boss if was_boss == null else bool(was_boss)
	_running = false
	_is_boss = false
	print("[Combat] end | won=%s boss=%s" % [won, boss_fight])
	# Before _clear_fighters empties _enemies. Adds and mid-fight joiners count. The story boss ends the run, so
	# gives none, but an endless boss is one more fight on the way down
	var endless := GameManager.is_endless()
	var kill_bonus := _kill_bonus.duplicate()
	var earned := 0
	if won and (not boss_fight or endless):
		for enemy in _enemies:
			if is_instance_valid(enemy) and enemy.is_knocked_out():
				earned += _xp_rewards.get(enemy, enemy.data.stats.xp_value)
	EventBus.combat_ended.emit(won)
	_clear_fighters()
	if won:
		PartyManager.heal_party_after_combat()
		if boss_fight and not endless:
			GameManager.declare_victory()
		else:
			GameManager.change_state(GameManager.State.EXPLORATION)
			# After the state change, so the level-up picker opens over exploration
			PartyManager.award_xp(earned, kill_bonus)
	else:
		GameManager.declare_game_over()



## Reads the fight's cells off the payload, before anything is spawned. A payload with no
## cells leaves all of this as it is at boot -- not in place, nothing blocked, no party cells
## -- which is what keeps the arena fights bit-for-bit what they were.
func _adopt_placement(encounter_data: Dictionary) -> void:
	in_place = EncounterData.payload_in_place(encounter_data)
	blocked_cells = {}
	_party_cells = []
	for cell: Vector2i in encounter_data.get("blocked_cells", []) as Array:
		blocked_cells[cell] = true
	for cell: Vector2i in encounter_data.get("party_cells", []) as Array:
		_party_cells.append(cell)


## Where party member `index` starts: its own dungeon cell in an in-place fight, the arena's
## row 0 otherwise. A member the payload has no cell for falls back on its own, so a short
## list costs one fighter its place rather than the whole fight.
func _party_cell(index: int) -> Vector2i:
	if in_place and index < _party_cells.size():
		return _party_cells[index]
	return Vector2i(index, 0)


## Where enemy `index` starts: the cell its payload entry was pinned to, a free cell by the
## party for an in-place entry that carries none, or the arena's row 3.
func _enemy_cell(spec: Dictionary, index: int) -> Vector2i:
	if in_place:
		if spec.has("cell"):
			return spec["cell"]
		var near: Variant = _free_cell_near(_party_cell(0))
		if near != null:
			return near
	return Vector2i(index, 3)


func _spawn_party() -> void:
	var col := 0
	for member in PartyManager.members:
		var actor := CHARACTER_SCENE.instantiate() as Character
		add_child(actor)
		actor.setup(member, _party_cell(col), true)
		_party.append(actor)
		col += 1


func _spawn_enemies(encounter_data: Dictionary) -> void:
	var specs: Array = encounter_data.get("enemies", EncounterData.slime_default().enemies)
	var col := 0
	for spec in specs:
		var actor := _spawn_enemy(spec, _enemy_cell(spec, col))
		_register_enemy_hooks(actor, spec)
		col += 1


func _register_enemy_hooks(actor: Character, spec: Dictionary) -> void:
	if spec.has("adds"):
		_pending_adds[actor] = {
			"at": float(spec.get("adds_at", 0.5)),
			"enemies": spec["adds"],
			"backup": spec.get("backup", []),
		}
	if spec.has("phases"):
		var forms: Array = spec["phases"].duplicate()
		forms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["below"] > b["below"])
		_pending_forms[actor] = forms


## Spawns mid-fight enemies on their cells, slots them into the turn queue, and announces them.
func join(specs_with_cells: Array) -> Array[Character]:
	var joined: Array[Character] = []
	for entry: Dictionary in specs_with_cells:
		var spec: Dictionary = entry["spec"]
		var cell: Vector2i = entry["cell"]
		if bool(entry.get("is_boss", false)) or bool(spec.get("is_boss", false)):
			_is_boss = true
		blocked_cells.erase(cell)
		var actor := _spawn_enemy(spec, cell)
		_register_enemy_hooks(actor, spec)
		actor.initiative = randi_range(1, 20) + actor.data.dexterity
		# Positions after the slot shift by one, so the round tracker's last position moves with them
		if _queue.add(actor) <= _last_position:
			_last_position += 1
		joined.append(actor)
	if not joined.is_empty():
		# Not awaited: this runs as a round starts, and the round reaches the joiner after it has played
		_reveal_forms(joined)
		EventBus.fighters_joined.emit(joined)
	return joined


func _spawn_enemy(spec: Dictionary, cell: Vector2i) -> Character:
	var actor := CHARACTER_SCENE.instantiate() as Character
	add_child(actor)
	actor.setup(_member_from_spec(spec), cell, false)
	_enemies.append(actor)
	if spec.has("xp"):
		_xp_rewards[actor] = int(spec["xp"])
	return actor


## Endless mode: whoever lands a killing blow earns a share of the victim's XP, on top of the party's split
func _on_killing_blow(killer: Node, victim: Node) -> void:
	var by := killer as Character
	var slain := victim as Character
	if not GameManager.is_endless() or by == null or slain == null or not by.is_player_side or slain.is_player_side:
		return
	var reward: int = _xp_rewards.get(slain, slain.data.stats.xp_value)
	var bonus := ceili(reward * GameManager.endless.config.kill_bonus_share)
	_kill_bonus[by.data.id] = _kill_bonus.get(by.data.id, 0) + bonus


## Spawns the adds of any enemy now at or under its threshold, once each, on the free cells nearest it
## A knocked out enemy calls nothing, so a boss dropped from full in one blow brings no adds
func _call_adds() -> void:
	for caller in _pending_adds.keys():
		var call: Dictionary = _pending_adds[caller]
		if not is_instance_valid(caller) or caller.is_knocked_out():
			_pending_adds.erase(caller)
			continue
		if caller.data.hp > caller.data.max_hp * call["at"]:
			continue
		_pending_adds.erase(caller)
		var specs: Array = []
		var left_behind := 0
		for spec: Dictionary in call["enemies"]:
			if spec.get("unless_recruited", false):
				if _recruited(spec):
					continue
				left_behind += 1
			specs.append(spec)
		# With every NPC recruited, the boss calls generic backup instead, so a full party still has a fight
		if left_behind == 0:
			specs.append_array(call["backup"])
		var entries: Array = []
		var taken := {}
		for spec: Dictionary in specs:
			var cell: Variant = _free_cell_near(caller.cell, taken)
			if cell == null:
				break
			taken[cell] = true
			entries.append({"spec": spec, "cell": cell})
		var joined := join(entries)
		if not joined.is_empty():
			print("[Combat] %s calls %d adds" % [caller.name, joined.size()])


## Moves any enemy whose HP has dropped past a phase threshold into that phase's form, once per threshold
## A blow past several thresholds at once goes straight to the deepest, so each change plays once
func _take_forms() -> void:
	for caller in _pending_forms.keys():
		if not is_instance_valid(caller) or caller.is_knocked_out():
			_pending_forms.erase(caller)
			continue
		var forms: Array = _pending_forms[caller]
		var share: float = float(caller.data.hp) / caller.data.max_hp
		var reached: Variant = null
		while not forms.is_empty() and share <= forms[0]["below"]:
			reached = forms.pop_front()
		if forms.is_empty():
			_pending_forms.erase(caller)
		if reached == null:
			continue
		caller.take_form(reached["stats"])
		print("[Combat] %s takes %s" % [caller.name, reached["stats"].display_name])
		EventBus.form_changed.emit(caller, reached["stats"])


## Whether the party already has the character an enemy entry names, for adds that only join if they weren't recruited
func _recruited(spec: Dictionary) -> bool:
	var character: CharacterDefinition = spec.get("character")
	if character == null:
		return false
	for member in PartyManager.members:
		if member.id == character.id:
			return true
	return false


## Nearest walkable cell to center that no fighter stands or lies on, within ADD_REACH steps, null if none
## `blocked_cells` counts as taken too, so an in-place fight never calls an add onto an NPC
## or onto a hostile that stayed out of it
func _free_cell_near(center: Vector2i, extra_taken: Dictionary = {}) -> Variant:
	# Every fighter's cell, knocked out or not, since a downed body still lies where it fell
	var taken := extra_taken.duplicate()
	for fighter in _all_combatants():
		if is_instance_valid(fighter):
			taken[fighter.cell] = true
	for blocked: Vector2i in blocked_cells:
		taken[blocked] = true
	for distance in range(1, ADD_REACH + 1):
		for dx in range(-distance, distance + 1):
			var dy := distance - absi(dx)
			for cell: Vector2i in [center + Vector2i(dx, dy), center + Vector2i(dx, -dy)]:
				if not taken.has(cell) and Pathfinder.is_walkable(cell):
					return cell
	return null


## An enemy entry is either {"character": CharacterDefinition} or the older {"id", "name", "stats"}.
func _member_from_spec(spec: Dictionary) -> PartyMemberData:
	var member: PartyMemberData
	var character: CharacterDefinition = spec.get("character")
	if character != null:
		# A recruit who turns hostile in endless mode fights on the same endless sheet it would join on
		member = character.create_member(GameManager.is_endless())
		member.id = spec.get("id", character.id)
	else:
		member = PartyMemberData.new(
			spec.get("id", &"enemy"),
			spec.get("name", "Enemy"),
			spec.get("stats", EncounterData.SLIME),
		)
	# Endless mode's deeper floors mark their enemies with a level, which teaches them abilities from their sheet
	var level := int(spec.get("level", 1))
	if level > 1:
		var config: EndlessConfig = GameManager.endless.config if GameManager.is_endless() else null
		EnemyLeveling.apply(member, level, EnemyLeveling.rng_for(member.id, level), config)
	return member


func _all_combatants() -> Array[Character]:
	var all: Array[Character] = []
	all.append_array(_party)
	all.append_array(_enemies)
	return all


func _living_count(side: Array[Character]) -> int:
	var n := 0
	for actor in side:
		if actor != null and is_instance_valid(actor) and not actor.is_knocked_out():
			n += 1
	return n


func _clear_fighters() -> void:
	for actor in _all_combatants():
		if is_instance_valid(actor):
			actor.queue_free()
	_party.clear()
	_enemies.clear()
	_pending_adds.clear()
	_pending_forms.clear()
	_xp_rewards.clear()
	_kill_bonus.clear()
