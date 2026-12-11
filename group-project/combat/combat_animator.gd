## Drives fighter movement tweens and CharacterVisuals animations from EventBus combat events (#62).
## Plays queued events sequentially in FIFO order without mutating authoritative `Character.cell`.
class_name CombatAnimator
extends Node

signal hit_landed(actor: Node, target: Node, ability: AbilityData, amount: int)
## An ability's animation starts (or it lands at once, for a heal or buff with no swing of its own)
signal ability_started(actor: Node, ability: AbilityData)
## An ability's impact frame, once per cast even when an area catches nobody
signal ability_landed(actor: Node, ability: AbilityData)
## A fighter starts walking one cell of a move
signal step_started(actor: Node)
signal queue_drained()
signal _aborted()

@export var step_seconds: float = CellStep.SECONDS_PER_STEP
@export var fighters: Node
@export var dice_overlay: DiceOverlay
@export var input_path: NodePath = ^"../../InputController"

## Rules-only runs without a display don't need to wait for a dice cut-in.
var show_rolls: bool = DisplayServer.get_name() != "headless"

var _queue: Array[Dictionary] = []
var _playing: bool = false
## Monotonic generation counter for async cancellation across `await` boundaries when combat ends or state changes.
var _epoch: int = 0
var _active_tween: Tween = null
var _active_actor: Node = null
var _active_move_dest: Vector2i = Vector2i.ZERO
var _has_active_move_dest: bool = false
var _ability_hp_snapshots: Dictionary[Character, Array] = {}
## The impacts of the ability queued last and whose it was, for a feat's side impacts to join
var _last_ability_actor: Node = null
var _last_ability_impacts: Array[Dictionary] = []
var _dice_input: InputController
var _dice_focus_gate: _WaitGate
var _dice_previous_focus: Control


class _WaitGate extends RefCounted:
	signal stepped

	func emit_step() -> void:
		stepped.emit()


func _enter_tree() -> void:
	_connect_bus()


func _exit_tree() -> void:
	_disconnect_bus()
	for target in _ability_hp_snapshots:
		if is_instance_valid(target):
			target.ability_impact_hp_before = _ability_hp_snapshots[target].front()
	_ability_hp_snapshots.clear()
	_abort_playback()


func is_playing() -> bool:
	return _playing


func pending_count() -> int:
	return _queue.size()


func _connect_bus() -> void:
	if not EventBus.fighter_moved.is_connected(_on_fighter_moved):
		EventBus.fighter_moved.connect(_on_fighter_moved)
	if not EventBus.fighter_teleported.is_connected(_on_fighter_teleported):
		EventBus.fighter_teleported.connect(_on_fighter_teleported)
	if not EventBus.ability_resolving.is_connected(_on_ability_resolving):
		EventBus.ability_resolving.connect(_on_ability_resolving)
	if not EventBus.ability_rolled.is_connected(_on_ability_rolled):
		EventBus.ability_rolled.connect(_on_ability_rolled)
	if not EventBus.ability_used.is_connected(_on_ability_used):
		EventBus.ability_used.connect(_on_ability_used)
	if not EventBus.ability_area_used.is_connected(_on_ability_area_used):
		EventBus.ability_area_used.connect(_on_ability_area_used)
	if not EventBus.ability_side_impacts.is_connected(_on_ability_side_impacts):
		EventBus.ability_side_impacts.connect(_on_ability_side_impacts)
	if not EventBus.ability_resolved.is_connected(_on_ability_resolved):
		EventBus.ability_resolved.connect(_on_ability_resolved)
	if not EventBus.combat_ended.is_connected(_on_combat_ended):
		EventBus.combat_ended.connect(_on_combat_ended)
	if not EventBus.state_changed.is_connected(_on_state_changed):
		EventBus.state_changed.connect(_on_state_changed)
	if not EventBus.combat_state_changed.is_connected(_on_combat_state_changed):
		EventBus.combat_state_changed.connect(_on_combat_state_changed)


func _disconnect_bus() -> void:
	if EventBus.fighter_moved.is_connected(_on_fighter_moved):
		EventBus.fighter_moved.disconnect(_on_fighter_moved)
	if EventBus.fighter_teleported.is_connected(_on_fighter_teleported):
		EventBus.fighter_teleported.disconnect(_on_fighter_teleported)
	if EventBus.ability_resolving.is_connected(_on_ability_resolving):
		EventBus.ability_resolving.disconnect(_on_ability_resolving)
	if EventBus.ability_rolled.is_connected(_on_ability_rolled):
		EventBus.ability_rolled.disconnect(_on_ability_rolled)
	if EventBus.ability_used.is_connected(_on_ability_used):
		EventBus.ability_used.disconnect(_on_ability_used)
	if EventBus.ability_area_used.is_connected(_on_ability_area_used):
		EventBus.ability_area_used.disconnect(_on_ability_area_used)
	if EventBus.ability_side_impacts.is_connected(_on_ability_side_impacts):
		EventBus.ability_side_impacts.disconnect(_on_ability_side_impacts)
	if EventBus.ability_resolved.is_connected(_on_ability_resolved):
		EventBus.ability_resolved.disconnect(_on_ability_resolved)
	if EventBus.combat_ended.is_connected(_on_combat_ended):
		EventBus.combat_ended.disconnect(_on_combat_ended)
	if EventBus.state_changed.is_connected(_on_state_changed):
		EventBus.state_changed.disconnect(_on_state_changed)
	if EventBus.combat_state_changed.is_connected(_on_combat_state_changed):
		EventBus.combat_state_changed.disconnect(_on_combat_state_changed)


func _on_fighter_moved(actor: Node, path: Array[Vector2i]) -> void:
	if not is_inside_tree():
		return
	if not _is_valid_actor(actor):
		return
	if path.size() < 2:
		return
	if actor is Character and (actor as Character).is_knocked_out():
		return

	# Snap back to path[0] immediately unless a move for this actor is already active or queued,
	# so an actor doesn't jump to path[-1] while idle or swinging before its walk starts.
	if not _has_move_in_flight(actor) and actor is Node3D:
		(actor as Node3D).position = IsoMetrics.cell_to_world(path[0])

	_enqueue({
		"kind": &"move",
		"actor": actor,
		"path": path.duplicate(),
	})


## A warp such as Misty Step: the actor's cell already holds the destination, so hold it on the cell it left
## until the cast's own animation has played, then put it down at the destination
func _on_fighter_teleported(actor: Node, from: Vector2i, to: Vector2i) -> void:
	if not is_inside_tree() or not _is_valid_actor(actor):
		return
	if not _has_move_in_flight(actor) and actor is Node3D:
		(actor as Node3D).position = IsoMetrics.cell_to_world(from)
	_enqueue({"kind": &"teleport", "actor": actor, "from": from, "to": to})


func _on_ability_rolled(actor: Node, ability: Resource, roll: Roll) -> void:
	if not show_rolls or not is_instance_valid(dice_overlay) or roll == null or roll.faces.is_empty():
		return
	if not _is_valid_actor(actor) or not actor is Character or not actor.is_player_side:
		return
	_enqueue({"kind": &"roll", "actor": actor, "roll": roll})


func _on_ability_resolving(actor: Node, target: Node) -> void:
	if fighters == null or not _is_valid_actor(actor) or not _is_valid_actor(target):
		return
	var character := target as Character
	if character != null and character.data != null:
		var snapshots: Array = _ability_hp_snapshots.get_or_add(character, [])
		snapshots.push_back(character.ability_impact_hp_before)
		character.ability_impact_hp_before = character.data.hp


func _on_ability_resolved(actor: Node, target: Node) -> void:
	# An ability_used listener may already have queued its actor for removal.
	if not is_instance_valid(fighters) or not is_instance_valid(actor) or not fighters.is_ancestor_of(actor):
		return
	var character := target as Character
	if not _ability_hp_snapshots.has(character):
		return
	var snapshots: Array = _ability_hp_snapshots[character]
	character.ability_impact_hp_before = snapshots.pop_back()
	if snapshots.is_empty():
		_ability_hp_snapshots.erase(character)


func _on_ability_used(actor: Node, target: Node, ability: Resource, amount: int) -> void:
	_last_ability_actor = null
	if not is_inside_tree() or not _is_valid_actor(actor):
		return
	var impact := _capture_impact(target, amount)
	if impact["delta"] == 0 and actor is Character and (actor as Character).is_knocked_out():
		return
	var aim: Variant = target.get("cell") if is_instance_valid(target) and target != actor and "cell" in target else null
	_enqueue_ability(actor, aim, ability, [impact])


func _on_ability_area_used(actor: Node, cell: Vector2i, ability: Resource, results: Array) -> void:
	_last_ability_actor = null
	if not is_inside_tree() or not _is_valid_actor(actor):
		return
	var impacts: Array[Dictionary] = []
	for result in results:
		impacts.append(_capture_impact(result["target"], result["amount"]))
	_enqueue_ability(actor, cell, ability, impacts)


func _capture_impact(target: Node, amount: int) -> Dictionary:
	var impact_delta := 0
	var lethal := false
	var character := target as Character
	if character != null and character.ability_impact_hp_before >= 0:
		var hp := character.data.hp
		impact_delta = hp - character.ability_impact_hp_before
		lethal = hp == 0
	return {"target": target, "amount": amount, "delta": impact_delta, "lethal": lethal}


## A feat's splash, riposte or heal joins the ability just queued, so it lands with that hit
## With nothing queued for actor (it was skipped), it shows straight away instead
func _on_ability_side_impacts(actor: Node, results: Array) -> void:
	if not is_inside_tree():
		return
	var impacts: Array[Dictionary] = []
	for result in results:
		if is_instance_valid(result["target"]):
			impacts.append(_capture_impact(result["target"], result["amount"]))
	if _last_ability_actor == actor and is_instance_valid(actor):
		_last_ability_impacts.append_array(impacts)
	else:
		_present_impacts(impacts)


func _enqueue_ability(actor: Node, aim: Variant, ability: Resource, impacts: Array[Dictionary]) -> void:
	# The same array the queued item holds, so side impacts added now land when it does
	_last_ability_actor = actor
	_last_ability_impacts = impacts
	_enqueue({
		"kind": &"ability",
		"actor": actor,
		"aim": aim,
		"ability": ability as AbilityData,
		"impacts": impacts,
	})


func _on_combat_ended(_won: bool) -> void:
	_abort_playback()


func _on_state_changed(new_state: int) -> void:
	if new_state == GameManager.State.COMBAT or new_state == GameManager.State.PAUSE:
		if is_instance_valid(dice_overlay) and dice_overlay.is_playing():
			dice_overlay.visible = new_state == GameManager.State.COMBAT
			_set_dice_input_locked(dice_overlay.visible)
			if dice_overlay.visible:
				_grab_dice_focus.call_deferred(dice_overlay, _dice_focus_gate)
		return
	_abort_playback()


func _on_combat_state_changed() -> void:
	if not _playing or not _has_active_move_dest:
		return
	if not is_instance_valid(_active_actor) or not _active_actor.is_inside_tree():
		return
	if _move_still_valid(_active_actor, _active_move_dest):
		return
	# Undo snapped actor.cell back; kill the in-flight step tween immediately so it doesn't drag position away.
	_kill_active_tween()
	_cancel_walk(_active_actor)
	_has_active_move_dest = false
	_aborted.emit()


func _is_valid_actor(actor: Node) -> bool:
	if actor == null or not is_instance_valid(actor) or actor.is_queued_for_deletion() or not actor.is_inside_tree():
		return false
	if fighters != null:
		if not is_instance_valid(fighters) or not fighters.is_ancestor_of(actor):
			return false
	return true


func _has_move_in_flight(actor: Node) -> bool:
	if _playing and _active_actor == actor and _has_active_move_dest:
		return true
	for entry: Dictionary in _queue:
		if entry.get("kind") in [&"move", &"teleport"] and entry.get("actor") == actor:
			return true
	return false


func _enqueue(entry: Dictionary) -> void:
	_queue.append(entry)
	if not _playing:
		_process_queue()


func _kill_active_tween() -> void:
	if _active_tween != null:
		if _active_tween.is_valid():
			_active_tween.kill()
		_active_tween = null


func _cancel_walk(actor: Node) -> void:
	_restore_actor_cell_position(actor)
	_set_idle_if_alive(actor)


func _abort_playback() -> void:
	_epoch += 1
	_kill_active_tween()
	_queue.clear()
	_playing = false
	_active_actor = null
	_active_move_dest = Vector2i.ZERO
	_has_active_move_dest = false
	_aborted.emit()


func _process_queue() -> void:
	if _playing:
		return
	_playing = true
	var my_epoch := _epoch
	while not _queue.is_empty() and my_epoch == _epoch and is_inside_tree():
		var item: Dictionary = _queue.pop_front()
		_active_actor = item["actor"] if is_instance_valid(item["actor"]) else null
		var kind: StringName = item["kind"]
		if kind == &"move":
			await _play_move(item, my_epoch)
		elif kind == &"teleport":
			_play_teleport(item, my_epoch)
		elif kind == &"roll":
			await _play_roll(item["roll"])
		elif kind == &"ability":
			await _play_ability(item, my_epoch)
		if my_epoch != _epoch:
			return
		_active_actor = null
		_has_active_move_dest = false
	if my_epoch == _epoch:
		_playing = false
		_active_actor = null
		_has_active_move_dest = false
		queue_drained.emit()


func _play_roll(roll: Roll) -> void:
	var overlay := dice_overlay
	if not _is_valid_actor(_active_actor) or not is_instance_valid(overlay) or not overlay.is_inside_tree():
		return
	var gate := _WaitGate.new()
	_dice_focus_gate = gate
	var on_finished := func(_total: int) -> void: gate.emit_step()
	overlay.finished.connect(on_finished)
	overlay.tree_exiting.connect(gate.emit_step)
	_aborted.connect(gate.emit_step)
	overlay.start(roll)
	# Ability signals can return gamepad focus to the HUD in the same call stack.
	_grab_dice_focus.call_deferred(overlay, gate)
	_set_dice_input_locked(true)
	await gate.stepped
	_dice_focus_gate = null
	var previous_focus := _dice_previous_focus
	_dice_previous_focus = null
	_aborted.disconnect(gate.emit_step)
	if is_instance_valid(overlay):
		overlay.finished.disconnect(on_finished)
		overlay.tree_exiting.disconnect(gate.emit_step)
		overlay.clear()
	_set_dice_input_locked(false)
	if is_instance_valid(previous_focus) and previous_focus.is_visible_in_tree() \
			and previous_focus.get_viewport().gui_get_focus_owner() == null:
		previous_focus.grab_focus()


func _grab_dice_focus(overlay: DiceOverlay, gate: _WaitGate) -> void:
	if gate == null or gate != _dice_focus_gate or not is_instance_valid(overlay) \
			or not overlay.is_visible_in_tree() or not overlay.is_playing():
		return
	var focused := overlay.get_viewport().gui_get_focus_owner()
	if focused != null and focused != overlay:
		_dice_previous_focus = focused
	overlay.grab_focus()


func _set_dice_input_locked(locked: bool) -> void:
	if locked:
		if not is_instance_valid(_dice_input):
			_dice_input = get_node_or_null(input_path) as InputController
			if _dice_input != null:
				_dice_input.lock(&"dice_roll")
	elif is_instance_valid(_dice_input):
		_dice_input.release(&"dice_roll")
		_dice_input = null


func _play_move(item: Dictionary, my_epoch: int) -> void:
	var actor := _active_actor
	var path: Array[Vector2i] = item["path"]
	if not _can_animate_actor(actor, my_epoch) or path.size() < 2:
		if _is_knocked_out_in_epoch(actor, my_epoch):
			_restore_actor_cell_position(actor)
		return
	var dest_cell: Vector2i = path[path.size() - 1]
	if not _move_still_valid(actor, dest_cell):
		_cancel_walk(actor)
		return

	_active_move_dest = dest_cell
	_has_active_move_dest = true

	# Tween `position` directly rather than calling Character.walk_path() / CellStep.start():
	# CellStep.start() mutates authoritative `unit.cell` per step, whereas MoveCommand already wrote
	# `actor.cell = path[-1]` and CombatManager / Pathfinder / CombatView expect it to stay authoritative.
	if actor is Node3D:
		(actor as Node3D).position = IsoMetrics.cell_to_world(path[0])

	for i: int in range(1, path.size()):
		if not _can_animate_actor(actor, my_epoch):
			if _is_knocked_out_in_epoch(actor, my_epoch):
				_restore_actor_cell_position(actor)
			return
		if not _move_still_valid(actor, dest_cell):
			_cancel_walk(actor)
			return

		var step_dir := _cardinal_dir(path[i] - path[i - 1])
		if step_dir != Vector2i.ZERO and actor.has_method(&"face"):
			actor.face(step_dir)
		_play_visual_state(actor, &"walk")
		step_started.emit(actor)

		var from_pos: Vector3 = IsoMetrics.cell_to_world(path[i - 1])
		var to_pos: Vector3 = IsoMetrics.cell_to_world(path[i])
		if actor is Node3D:
			(actor as Node3D).position = from_pos

		if step_seconds <= 0.0:
			if actor is Node3D:
				(actor as Node3D).position = to_pos
			continue

		if not (actor is Node3D):
			continue

		var tween := create_tween()
		_active_tween = tween
		tween.tween_property(actor, ^"position", to_pos, step_seconds)
		var outcome := await _await_tween(tween, actor, my_epoch)
		if _active_tween == tween:
			_active_tween = null
		if _is_knocked_out_in_epoch(actor, my_epoch):
			_restore_actor_cell_position(actor)
			return
		if outcome != &"finished" or my_epoch != _epoch:
			if _can_animate_actor(actor, my_epoch) and not _move_still_valid(actor, dest_cell):
				_cancel_walk(actor)
			return
		if _can_animate_actor(actor, my_epoch) and not _move_still_valid(actor, dest_cell):
			_cancel_walk(actor)
			return

	_has_active_move_dest = false
	if _is_knocked_out_in_epoch(actor, my_epoch):
		_restore_actor_cell_position(actor)
		return
	if _can_animate_actor(actor, my_epoch):
		_set_idle_if_alive(actor)


func _play_teleport(_item: Dictionary, my_epoch: int) -> void:
	var actor := _active_actor
	# The cell is authoritative, so wherever the warp lands is where the actor is drawn
	_restore_actor_cell_position(actor)
	if _can_animate_actor(actor, my_epoch):
		_set_idle_if_alive(actor)


func _play_ability(item: Dictionary, my_epoch: int) -> void:
	var actor := _active_actor
	var ability: AbilityData = item["ability"] as AbilityData
	if not _can_animate_actor(actor, my_epoch):
		if my_epoch == _epoch:
			_present_impacts(item["impacts"])
		return
	var land_hit := func() -> void:
		ability_landed.emit(actor, ability)
		_present_impacts(item["impacts"])
		for impact in item["impacts"]:
			var target: Node = impact["target"] if is_instance_valid(impact["target"]) else null
			hit_landed.emit(actor, target, ability, impact["amount"])

	if item["aim"] is Vector2i and "cell" in actor:
		var actor_cell: Variant = actor.get("cell")
		if actor_cell is Vector2i:
			var dir := _cardinal_dir((item["aim"] as Vector2i) - (actor_cell as Vector2i))
			if dir != Vector2i.ZERO and actor.has_method(&"face"):
				actor.face(dir)

	ability_started.emit(actor, ability)
	# A heal is not a swing, and nothing in the shipped visuals has a cast animation. Playing
	# `attack` or `bigattack` at an ally reads as hitting them, so a heal lands with no animation
	# of its own and HitFeedback's green number is the feedback. A status-only ability that isn't
	# aimed at an enemy (Bless, Shield of Faith, Brace) is a cast too, so it lands the same way.
	if ability != null and not ability.teleports and (ability.effect == AbilityData.Effect.HEAL or (
			ability.effect == AbilityData.Effect.NONE and ability.target != AbilityData.Target.ENEMY)):
		land_hit.call()
		return

	var character := actor as Character
	var visuals: CharacterVisuals = character.visuals if character != null else null
	if visuals == null or not is_instance_valid(visuals) or not visuals.is_inside_tree() or visuals.player == null:
		land_hit.call()
		return

	var anim_state := _pick_ability_anim(visuals, ability)
	var full_anim_name := visuals.find(anim_state, visuals.facing)
	if full_anim_name.is_empty():
		full_anim_name = CharacterVisuals.anim_name(anim_state, visuals.facing)
	var has_emit_hit := _has_emit_hit_track(visuals, full_anim_name)

	await _play_visual_ability(
		actor, visuals, anim_state, full_anim_name, has_emit_hit,
		land_hit, my_epoch
	)
	# A departed or interrupted attacker can no longer swing, but its resolved hit still took HP.
	if my_epoch == _epoch:
		_present_impacts(item["impacts"])


func _present_impacts(impacts: Array[Dictionary]) -> void:
	for impact in impacts:
		# A flag rather than zeroing delta, so an impact that changed no HP (Hunter's Mark,
		# Hold Person, a heal at full HP) is still presented once and its held statuses show
		if impact.get("presented", false):
			continue
		impact["presented"] = true
		if not is_instance_valid(impact["target"]):
			continue
		var target := impact["target"] as Character
		if _is_valid_actor(target):
			target.ability_impact_presented.emit(impact["delta"], impact["lethal"])


func _play_visual_ability(
	actor: Node,
	visuals: CharacterVisuals,
	anim_state: StringName,
	full_anim_name: StringName,
	has_emit_hit: bool,
	land_hit: Callable,
	my_epoch: int
) -> void:
	var state := {
		"hit_seen": false,
		"anim_done": false,
		"aborted": false,
	}
	var gate := _WaitGate.new()
	var anim_player := visuals.player

	var on_hit := func() -> void:
		state["hit_seen"] = true
		gate.emit_step()
	var on_finished := func(anim: StringName) -> void:
		if anim == full_anim_name:
			state["anim_done"] = true
			gate.emit_step()
	var on_anim_changed := func(next_anim: String) -> void:
		if next_anim != String(full_anim_name):
			state["anim_done"] = true
			# Wake on the next idle frame rather than here. CharacterVisuals._on_player_finished()
			# switches a one-shot back to `idle` *before* it emits `animation_finished`, so waking
			# inline would resume this coroutine mid-call and fire `hit_landed` ahead of the
			# animation's own completion signal. A genuine interruption (hurt, death) never emits
			# `animation_finished` for this animation, and the deferred wake is what unblocks it.
			gate.emit_step.call_deferred()
	var on_abort := func() -> void:
		state["aborted"] = true
		gate.emit_step()

	if has_emit_hit:
		visuals.hit.connect(on_hit)
	visuals.animation_finished.connect(on_finished)
	_aborted.connect(on_abort)
	actor.tree_exiting.connect(on_abort)
	if visuals != actor:
		visuals.tree_exiting.connect(on_abort)

	visuals.play(anim_state)

	# Connect after `visuals.play(anim_state)` so switching into `full_anim_name` doesn't trip
	# `on_anim_changed`, while any later `hurt` / `death` interruption wakes the waiter cleanly.
	if is_instance_valid(anim_player):
		anim_player.current_animation_changed.connect(on_anim_changed)

	# Guard against missing non-one-shot animations where `CharacterVisuals.play()` neither starts
	# playback nor schedules a deferred `animation_finished`.
	if (
		not bool(state["anim_done"])
		and is_instance_valid(anim_player)
		and (not anim_player.is_playing() or anim_player.current_animation != String(full_anim_name))
		and anim_state not in CharacterVisuals.ONE_SHOTS
		and anim_state != &"death"
	):
		state["anim_done"] = true

	# Allow time for slow playback, but release the queue if the player never completes.
	var timeout_seconds := 1.0
	if is_instance_valid(anim_player) and anim_player.has_animation(full_anim_name):
		var animation := anim_player.get_animation(full_anim_name)
		var speed := absf(anim_player.get_playing_speed())
		var duration := animation.length / speed if speed > 0.0 else animation.length
		timeout_seconds = maxf(timeout_seconds, duration * 3.0)
	var watchdog := get_tree().create_timer(timeout_seconds, false)
	var on_timeout := func() -> void:
		if not bool(state["anim_done"]) and not bool(state["aborted"]):
			push_warning("Combat animation '%s' timed out" % full_anim_name)
			state["anim_done"] = true
			gate.emit_step()
	watchdog.timeout.connect(on_timeout)

	while not bool(state["hit_seen"]) and not bool(state["anim_done"]) and not bool(state["aborted"]):
		await gate.stepped
	if not bool(state["aborted"]) and _can_animate_actor(actor, my_epoch):
		land_hit.call()
	while not bool(state["anim_done"]) and not bool(state["aborted"]):
		await gate.stepped

	watchdog.timeout.disconnect(on_timeout)
	if is_instance_valid(visuals):
		if has_emit_hit and visuals.hit.is_connected(on_hit):
			visuals.hit.disconnect(on_hit)
		if visuals.animation_finished.is_connected(on_finished):
			visuals.animation_finished.disconnect(on_finished)
		if is_instance_valid(anim_player) and anim_player.current_animation_changed.is_connected(on_anim_changed):
			anim_player.current_animation_changed.disconnect(on_anim_changed)
		if visuals != actor and visuals.tree_exiting.is_connected(on_abort):
			visuals.tree_exiting.disconnect(on_abort)
	elif is_instance_valid(anim_player) and anim_player.current_animation_changed.is_connected(on_anim_changed):
		anim_player.current_animation_changed.disconnect(on_anim_changed)
	if _aborted.is_connected(on_abort):
		_aborted.disconnect(on_abort)
	if is_instance_valid(actor) and actor.tree_exiting.is_connected(on_abort):
		actor.tree_exiting.disconnect(on_abort)

	if (
		not bool(state["aborted"])
		and my_epoch == _epoch
		and is_instance_valid(actor)
		and actor.is_inside_tree()
		and is_instance_valid(visuals)
	):
		if not (actor is Character) or not (actor as Character).is_knocked_out():
			# `attack` and `hurt` fall back to idle in CharacterVisuals._on_player_finished(),
			# but `bigattack` is not in its ONE_SHOTS, so nothing else takes the actor out of
			# the swing it just finished.
			if visuals.state == anim_state:
				visuals.play(&"idle")


func _await_tween(tween: Tween, actor: Node, my_epoch: int) -> StringName:
	var state := {"outcome": &""}
	var gate := _WaitGate.new()

	var on_done := func() -> void:
		if state["outcome"] == &"":
			state["outcome"] = &"finished"
			gate.emit_step()
	var on_abort := func() -> void:
		if state["outcome"] == &"":
			state["outcome"] = &"aborted"
			gate.emit_step()
	var on_exit := func() -> void:
		if state["outcome"] == &"":
			state["outcome"] = &"exited"
			gate.emit_step()

	tween.finished.connect(on_done)
	_aborted.connect(on_abort)
	actor.tree_exiting.connect(on_exit)

	while state["outcome"] == &"" and my_epoch == _epoch:
		await gate.stepped

	if is_instance_valid(tween) and tween.finished.is_connected(on_done):
		tween.finished.disconnect(on_done)
	if _aborted.is_connected(on_abort):
		_aborted.disconnect(on_abort)
	if is_instance_valid(actor) and actor.tree_exiting.is_connected(on_exit):
		actor.tree_exiting.disconnect(on_exit)

	if state["outcome"] != &"finished" and is_instance_valid(tween) and tween.is_valid():
		tween.kill()

	return state["outcome"] if state["outcome"] != &"" else &"aborted"


func _can_animate_actor(actor: Node, my_epoch: int) -> bool:
	if my_epoch != _epoch or not is_inside_tree():
		return false
	if actor == null or not is_instance_valid(actor) or actor.is_queued_for_deletion() or not actor.is_inside_tree():
		return false
	if actor is Character and (actor as Character).is_knocked_out():
		return false
	return true


func _is_knocked_out_in_epoch(actor: Node, my_epoch: int) -> bool:
	if my_epoch != _epoch or not is_inside_tree():
		return false
	if actor == null or not is_instance_valid(actor) or actor.is_queued_for_deletion() or not actor.is_inside_tree():
		return false
	return actor is Character and (actor as Character).is_knocked_out()


func _move_still_valid(actor: Node, dest_cell: Vector2i) -> bool:
	if not ("cell" in actor):
		return true
	var actual_val: Variant = actor.get("cell")
	if not (actual_val is Vector2i):
		return true
	var actual_cell := actual_val as Vector2i
	if actual_cell == dest_cell:
		return true
	for entry: Dictionary in _queue:
		if entry.get("kind") == &"move" and entry.get("actor") == actor:
			var queued_path: Array[Vector2i] = entry["path"]
			if not queued_path.is_empty() and queued_path[queued_path.size() - 1] == actual_cell:
				return true
	return false


func _restore_actor_cell_position(actor: Node) -> void:
	if actor is Node3D and "cell" in actor and is_instance_valid(actor):
		var cell_val: Variant = actor.get("cell")
		if cell_val is Vector2i:
			(actor as Node3D).position = IsoMetrics.cell_to_world(cell_val as Vector2i)


func _play_visual_state(actor: Node, anim_state: StringName) -> void:
	var character := actor as Character
	if character != null and character.visuals != null and is_instance_valid(character.visuals):
		character.visuals.play(anim_state)


func _set_idle_if_alive(actor: Node) -> void:
	var character := actor as Character
	if character != null and character.visuals != null and is_instance_valid(character.visuals):
		if not character.is_knocked_out():
			character.visuals.play(&"idle")


## Damage reaches here, plus status-only abilities aimed at an enemy (Hunter's Mark, Hold Person),
## so "big" is an area or non-action attack: Fireball, Charge, Cleave, Volley, Hunter's Mark.
func _pick_ability_anim(visuals: CharacterVisuals, ability: AbilityData) -> StringName:
	if ability != null and (ability.cost != AbilityData.Cost.ACTION or ability.area_radius > 0):
		if not visuals.find(&"bigattack", visuals.facing).is_empty():
			return &"bigattack"
		if not visuals.find(&"big_attack", visuals.facing).is_empty():
			return &"big_attack"
	return &"attack"


func _has_emit_hit_track(visuals: CharacterVisuals, full_anim_name: StringName) -> bool:
	if visuals == null or visuals.player == null or full_anim_name.is_empty():
		return false
	if not visuals.player.has_animation(full_anim_name):
		return false
	var anim: Animation = visuals.player.get_animation(full_anim_name)
	if anim == null:
		return false
	for track_idx: int in anim.get_track_count():
		if anim.track_get_type(track_idx) != Animation.TYPE_METHOD:
			continue
		if not anim.track_is_enabled(track_idx):
			continue
		for key_idx: int in anim.track_get_key_count(track_idx):
			if anim.method_track_get_name(track_idx, key_idx) == &"emit_hit":
				return true
	return false


static func _cardinal_dir(delta: Vector2i) -> Vector2i:
	if delta == Vector2i.ZERO:
		return Vector2i.ZERO
	if absi(delta.x) >= absi(delta.y):
		return Vector2i(signi(delta.x), 0)
	return Vector2i(0, signi(delta.y))
