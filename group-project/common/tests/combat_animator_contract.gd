## Checks the CombatAnimator contract (board item #62):
## 1) `combat.tscn` mounts `CombatAnimator` wired to `Combat` (`fighters`).
## 2) `fighter_moved` replays step-by-step along `path`, faces each step, plays `walk`
##    during movement and `idle` after completion, while keeping `actor.cell == path[-1]`.
## 3) Same-frame events (`fighter_moved` then `ability_used`, `ability_used` then `fighter_moved`,
##    and multi-actor events) play sequentially in FIFO order without premature teleports.
## 4) `ability_used` plays no animation at all for a heal, picks `bigattack` on
##    `hero_visuals.tscn` for bonus-action and AoE damage,
##    falls back cleanly to `attack` on `archer_visuals.tscn` without missing-anim warnings,
##    fires `hit_landed` on `emit_hit` before `animation_finished` when present, fires on
##    completion when absent, handles `visuals == null` without hanging, and recovers cleanly
##    if `hurt` or `death` interrupts an in-flight ability or playback stalls.
## 5) A fighter that joins a fight under way (a boss's adds) walks and swings like the rest;
##    `Character.setup()` has already mounted its visual, so the animator mounts nothing.
## 6) `combat_ended` / leaving `COMBAT` aborts queued events and active tweens cleanly on
##    freed actors; `PAUSE` preserves playback; `actor.queue_free()` mid-walk doesn't hang;
##    `undo_move()` cancels an active or queued move cleanly.
## 7) Player dice show the command's actual roll before impact and release input on pause or exit.
## 8) A status an ability applies is on the target at once in the rules, but its name floats when the
##    ability lands, one line above the damage number, including for an ability that moves no HP.
##
## Run from group-project root:
##     godot --headless --path . common/tests/combat_animator_contract.tscn
extends Node

const COMBAT_SCENE := preload("res://combat/combat.tscn")
const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const FIGHTER_STATS := preload("res://entities/stats/fighter.tres")
const ARCHER_STATS := preload("res://entities/stats/archer.tres")
const HERO_VISUAL := preload("res://entities/visuals/hero_visuals.tscn")
const ARCHER_VISUAL := preload("res://entities/visuals/archer_visuals.tscn")
const SWORD := preload("res://combat/abilities/sword.tres")
const FIREBALL := preload("res://combat/abilities/fireball.tres")
const POTION := preload("res://combat/abilities/health_potion.tres")
const SLIME_BASH := preload("res://combat/abilities/slime_bash.tres")
const AbilityCommandScript := preload("res://combat/commands/ability_command.gd")

var _failures: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_check_combat_scene_wiring()
	await _check_move_replay_and_facing()
	await _check_fifo_move_then_ability()
	await _check_attack_then_move_and_chained_move_undo()
	await _check_ability_anim_selection_and_hit_timing()
	await _check_command_feedback_at_impact()
	await _check_feat_side_damage_lands_with_the_hit()
	await _check_status_pops_when_the_hit_lands()
	await _check_player_roll_before_impact()
	await _check_ability_interrupted_by_hurt_and_death()
	await _check_stalled_attack()
	await _check_fighters_joined()
	await _check_boss_form_art()
	await _check_abort_on_end_leave_pause_and_undo()
	await _check_actor_freed_mid_walk()
	_finish()


func _finish() -> void:
	get_tree().paused = false
	if _failures == 0:
		print("combat animator contract: all checks passed")
	else:
		printerr("combat animator contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _make_actor(
	root: Node,
	actor_id: StringName,
	display_name: String,
	stats: CharacterStats,
	visual: PackedScene,
	cell: Vector2i,
	player_side: bool = true
) -> Character:
	var actor := CHARACTER_SCENE.instantiate() as Character
	root.add_child(actor)
	var member := PartyMemberData.new(actor_id, display_name, stats)
	member.visual = visual
	actor.setup(member, cell, player_side)
	return actor


func _make_harness(step_sec: float = 0.08) -> Dictionary:
	var fighters_root := Node3D.new()
	add_child(fighters_root)
	var animator := CombatAnimator.new()
	animator.fighters = fighters_root
	animator.step_seconds = step_sec
	add_child(animator)
	return {"root": fighters_root, "animator": animator}


func _teardown_harness(harness: Dictionary) -> void:
	var animator := harness["animator"] as Node
	var fighters_root := harness["root"] as Node
	if is_instance_valid(animator):
		animator.queue_free()
	if is_instance_valid(fighters_root):
		fighters_root.queue_free()
	await get_tree().process_frame


## Every piece of text a visible Label or RichTextLabel under node is showing, joined, so a test can say a pop-up has none
func _visible_text_of(node: Node) -> String:
	var found := ""
	if node is Label and (node as Label).is_visible_in_tree():
		found += (node as Label).text
	elif node is RichTextLabel and (node as RichTextLabel).is_visible_in_tree():
		found += (node as RichTextLabel).text
	for child in node.get_children():
		found += _visible_text_of(child)
	return found


func _wait_until(predicate: Callable, timeout_ms: int = 2500) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if bool(predicate.call()):
			return true
		await get_tree().process_frame
	return bool(predicate.call())


func _check_combat_scene_wiring() -> void:
	print("-- combat.tscn CombatAnimator wiring")
	var combat := COMBAT_SCENE.instantiate()
	_expect(combat != null, "combat.tscn instantiates cleanly")
	if combat == null:
		return
	var animator := combat.get_node_or_null(^"CombatAnimator") as CombatAnimator
	_expect(animator != null, "combat.tscn has a CombatAnimator node")
	if animator != null:
		_expect(animator.fighters == combat, "CombatAnimator.fighters points to Combat root")
		_expect(animator.dice_overlay != null and animator.dice_overlay == combat.get_node_or_null("DiceLayer/DiceOverlay"),
			"CombatAnimator owns the combat scene's dice overlay")
		_expect(
			is_equal_approx(animator.step_seconds, CellStep.SECONDS_PER_STEP),
			"CombatAnimator.step_seconds defaults to CellStep.SECONDS_PER_STEP (%.2f)" % animator.step_seconds
		)
	combat.free()


func _check_move_replay_and_facing() -> void:
	print("-- fighter_moved step-by-step replay, facing, walk/idle, and authoritative cell")
	var harness := _make_harness(0.12)
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var hero := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 0))
	await get_tree().process_frame

	var drained := [false]
	animator.queue_drained.connect(func() -> void: drained[0] = true)

	# Path turns right (0,0)->(1,0) then down (1,0)->(1,1).
	var path: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)]
	hero.cell = path[path.size() - 1]
	EventBus.fighter_moved.emit(hero, path)

	_expect(
		hero.position.is_equal_approx(IsoMetrics.cell_to_world(path[0])),
		"actor snaps back to path[0] immediately when fighter_moved arrives"
	)
	_expect(hero.cell == path[path.size() - 1], "actor.cell remains path[-1] immediately")
	_expect(animator.is_playing(), "animator reports is_playing() during walk")
	_expect(hero.visuals.state == &"walk", "visuals switch to walk on step 1")
	_expect(hero.visuals.facing == &"right", "step 1 faces right (got '%s')" % hero.visuals.facing)

	# Mid-way through step 1: poll within deadline instead of relying on a single fixed timer.
	var saw_mid_step := await _wait_until(func() -> bool:
		return hero.position.x > IsoMetrics.cell_to_world(path[0]).x + 0.01 \
			and hero.position.x < IsoMetrics.cell_to_world(path[1]).x - 0.01
	, 500)
	_expect(
		saw_mid_step,
		"mid-step-1 position interpolates toward path[1] (x=%.2f)" % hero.position.x
	)
	_expect(hero.cell == path[path.size() - 1], "actor.cell stays path[-1] mid-walk")

	# During step 2: wait until facing flips to down.
	var turned_down := await _wait_until(func() -> bool:
		return hero.visuals.facing == &"down"
	, 1000)
	_expect(turned_down, "step 2 turns to face down (got '%s')" % hero.visuals.facing)
	_expect(
		hero.visuals.state == &"walk" or bool(drained[0]),
		"visuals stay in walk during step 2"
	)

	var did_drain := await _wait_until(func() -> bool: return bool(drained[0]), 1500)
	_expect(did_drain, "queue_drained emitted after walk completes")
	_expect(not animator.is_playing(), "is_playing() is false after queue drains")
	_expect(
		hero.position.is_equal_approx(IsoMetrics.cell_to_world(path[path.size() - 1])),
		"actor ends at path[-1] world position"
	)
	_expect(hero.visuals.state == &"idle", "visuals return to idle after walk completes")

	await _teardown_harness(harness)


func _check_fifo_move_then_ability() -> void:
	print("-- FIFO queue ordering for same-frame move + ability and multi-actor turns")
	var harness := _make_harness(0.10)
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var hero := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 0), true)
	var enemy := _make_actor(root, &"archer", "Archer", ARCHER_STATS, ARCHER_VISUAL, Vector2i(3, 0), false)
	await get_tree().process_frame

	var timeline: Array[StringName] = []
	var hits: Array[Dictionary] = []
	hero.visuals.animation_finished.connect(func(_anim: StringName) -> void:
		timeline.append(&"hero_anim_finished")
	)
	enemy.visuals.animation_finished.connect(func(_anim: StringName) -> void:
		timeline.append(&"enemy_anim_finished")
	)
	animator.hit_landed.connect(func(a: Node, t: Node, ab: AbilityData, amt: int) -> void:
		hits.append({"actor": a, "target": t, "ability": ab, "amount": amt, "time": Time.get_ticks_msec()})
		timeline.append(&"hit_%s" % String(a.name))
	)

	var path: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)]
	hero.cell = Vector2i(2, 0)
	EventBus.fighter_moved.emit(hero, path)
	EventBus.ability_used.emit(hero, enemy, SWORD, 7)
	# Both follow-ups must be damage: a heal plays no animation, so it would not exercise the
	# "second swing waits for the first" ordering this check is about.
	EventBus.ability_used.emit(enemy, hero, SLIME_BASH, 4)

	_expect(animator.is_playing(), "animator starts playing immediately")
	_expect(animator.pending_count() == 2, "two subsequent same-frame events remain queued (got %d)" % animator.pending_count())
	_expect(hero.visuals.state == &"walk", "walk runs first before queued ability")
	_expect(hits.is_empty(), "hit_landed has not fired while walk is in progress")

	# Halfway through the 0.20s walk, ability must still not have started.
	await get_tree().create_timer(0.10).timeout
	_expect(hero.visuals.state == &"walk", "still walking before attack starts")
	_expect(hits.is_empty(), "still zero hit_landed before walk finishes")

	var finished := await _wait_until(func() -> bool: return not animator.is_playing(), 3500)
	_expect(finished and animator.pending_count() == 0, "FIFO queue drains completely")
	_expect(hits.size() == 2, "both queued abilities fired hit_landed (got %d)" % hits.size())
	if hits.size() == 2:
		_expect(
			hits[0]["actor"] == hero and hits[0]["ability"] == SWORD and hits[0]["amount"] == 7,
			"first hit_landed matches hero Sword"
		)
		_expect(
			hits[1]["actor"] == enemy and hits[1]["ability"] == SLIME_BASH and hits[1]["amount"] == 4,
			"second hit_landed matches enemy follow-up ability in FIFO order"
		)
		_expect(
			int(hits[1]["time"]) > int(hits[0]["time"])
			and timeline == [&"hit_Hero", &"hero_anim_finished", &"hit_Archer", &"enemy_anim_finished"],
			"second ability runs strictly after first ability finishes (timeline=%s)" % [timeline]
		)

	await _teardown_harness(harness)


func _check_attack_then_move_and_chained_move_undo() -> void:
	print("-- attack->move keeps actor at path[0] during swing; move->move handles undo of move 2")
	var harness := _make_harness(0.10)
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var hero := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 0), true)
	var enemy := _make_actor(root, &"enemy", "Enemy", FIGHTER_STATS, HERO_VISUAL, Vector2i(1, 0), false)
	await get_tree().process_frame

	# 1) ability_used followed immediately by fighter_moved on the SAME actor:
	#    hero must snap back to path[0] so it doesn't swing from path[-1].
	var path: Array[Vector2i] = [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)]
	EventBus.ability_used.emit(hero, enemy, SWORD, 6)
	hero.cell = Vector2i(0, 2)
	EventBus.fighter_moved.emit(hero, path)

	_expect(
		hero.position.is_equal_approx(IsoMetrics.cell_to_world(path[0])),
		"ability->move same frame snaps actor back to path[0] before swinging"
	)
	_expect(hero.visuals.state == &"attack", "hero swings before starting queued walk")
	await get_tree().create_timer(0.15).timeout
	_expect(
		hero.position.is_equal_approx(IsoMetrics.cell_to_world(path[0])),
		"hero stays at path[0] while attack animation plays"
	)

	var done := await _wait_until(func() -> bool: return not animator.is_playing(), 3000)
	_expect(
		done and hero.position.is_equal_approx(IsoMetrics.cell_to_world(Vector2i(0, 2))),
		"hero walks to path[-1] after swing finishes"
	)

	# 2) move->move queued, then undo cancels move 2 back to move 1's destination.
	hero.cell = Vector2i(0, 0)
	await get_tree().process_frame
	var path1: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)]
	var path2: Array[Vector2i] = [Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0)]
	hero.cell = Vector2i(2, 0)
	EventBus.fighter_moved.emit(hero, path1)
	hero.cell = Vector2i(4, 0)
	EventBus.fighter_moved.emit(hero, path2)
	_expect(animator.pending_count() == 1, "second move is queued behind first move")

	# Undo move 2 back to (2, 0) while move 1 is walking.
	await get_tree().create_timer(0.05).timeout
	hero.cell = Vector2i(2, 0)
	EventBus.combat_state_changed.emit()

	done = await _wait_until(func() -> bool: return not animator.is_playing(), 2000)
	_expect(
		done and hero.position.is_equal_approx(IsoMetrics.cell_to_world(Vector2i(2, 0))),
		"move->move undo cancels move 2 and finishes at move 1 destination (2, 0)"
	)
	_expect(hero.visuals.state == &"idle", "hero returns to idle after move 1 completes and move 2 aborts")

	await _teardown_harness(harness)


func _check_ability_anim_selection_and_hit_timing() -> void:
	print("-- bigattack selection, archer fallback, emit_hit vs fallback timing, and null visuals")
	var harness := _make_harness(0.06)
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var hero := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 0), true)
	var archer := _make_actor(root, &"rook", "Rook", ARCHER_STATS, ARCHER_VISUAL, Vector2i(2, 1), true)
	var slime := _make_actor(root, &"slime", "Slime", FIGHTER_STATS, null, Vector2i(2, 0), false)
	await get_tree().process_frame

	# 1) Hero uses Fireball (bonus action + AoE) -> selects bigattack, faces right (dx=2 >= dy=0),
	#    and emits hit_landed BEFORE animation_finished.
	var timeline: Array[StringName] = []
	var hero_finished := func(_anim: StringName) -> void:
		timeline.append(&"anim_finished")
	var on_hit := func(_a: Node, _t: Node, _ab: AbilityData, _amt: int) -> void:
		timeline.append(&"hit_landed")
	hero.visuals.animation_finished.connect(hero_finished)
	animator.hit_landed.connect(on_hit)

	EventBus.ability_used.emit(hero, slime, FIREBALL, 12)
	_expect(hero.visuals.facing == &"right", "hero faces cardinal direction toward target (dx=2,dy=0 -> right)")
	_expect(hero.visuals.state == &"bigattack", "hero selects bigattack for bonus-action/AoE ability (got '%s')" % hero.visuals.state)

	await _wait_until(func() -> bool: return not animator.is_playing(), 2000)

	_expect(
		timeline == [&"hit_landed", &"anim_finished"],
		"hero emit_hit fires hit_landed BEFORE animation_finished (got %s)" % [timeline]
	)
	_expect(hero.visuals.state == &"idle", "hero returns to idle after bigattack completes")
	hero.visuals.animation_finished.disconnect(hero_finished)

	# 2) Health Potion is a heal, so it gets no swing at all and lands hit_landed at once;
	#    a normal ACTION attack still picks `attack`.
	timeline.clear()
	EventBus.ability_used.emit(hero, hero, POTION, 5)
	_expect(timeline == [&"hit_landed"], "Health Potion lands hit_landed with no animation (got %s)" % [timeline])
	_expect(hero.visuals.state == &"idle", "Health Potion leaves the drinker in idle, not mid-swing (got '%s')" % hero.visuals.state)
	_expect(not animator.is_playing(), "a heal does not occupy the animator")
	timeline.clear()

	EventBus.ability_used.emit(hero, slime, SWORD, 6)
	_expect(hero.visuals.state == &"attack", "hero selects attack for normal ACTION Sword")
	await _wait_until(func() -> bool: return not animator.is_playing(), 2000)

	# 3) Archer falls back to attack, faces up, and lands the hit at the release frame.
	timeline.clear()
	var archer_finished := func(_anim: StringName) -> void:
		timeline.append(&"anim_finished")
	archer.visuals.animation_finished.connect(archer_finished)

	EventBus.ability_used.emit(archer, slime, FIREBALL, 9)
	_expect(archer.visuals.facing == &"up", "archer faces up toward target (0, -1)")
	_expect(archer.visuals.state == &"attack", "archer falls back cleanly to attack when bigattack is absent")

	await _wait_until(func() -> bool: return not animator.is_playing(), 2500)
	_expect(
		timeline == [&"hit_landed", &"anim_finished"],
		"archer emits the hit before animation completion (got %s)" % [timeline]
	)

	# Disable the authored cue for one swing to exercise the completion fallback.
	var archer_attack := archer.visuals.player.get_animation(archer.visuals.find(&"attack", &"up"))
	var method_track := archer_attack.find_track(NodePath("."), Animation.TYPE_METHOD)
	_expect(method_track >= 0, "archer attack has a method track")
	if method_track >= 0:
		archer_attack.track_set_enabled(method_track, false)
	timeline.clear()
	EventBus.ability_used.emit(archer, slime, FIREBALL, 9)
	await _wait_until(func() -> bool: return not animator.is_playing(), 2500)
	if method_track >= 0:
		archer_attack.track_set_enabled(method_track, true)

	_expect(
		timeline == [&"anim_finished", &"hit_landed"],
		"archer lands the hit on completion with the cue disabled (got %s)" % [timeline]
	)
	_expect(archer.visuals.state == &"idle", "archer returns to idle after attack")
	archer.visuals.animation_finished.disconnect(archer_finished)

	# 4) Null visuals (slime) emits hit_landed immediately without hanging.
	timeline.clear()
	EventBus.ability_used.emit(slime, hero, SLIME_BASH, 3)
	_expect(timeline == [&"hit_landed"], "actor with visuals == null emits hit_landed cleanly without hanging")
	_expect(not animator.is_playing(), "animator does not hang on null-visual actor")

	animator.hit_landed.disconnect(on_hit)
	await _teardown_harness(harness)


func _check_command_feedback_at_impact() -> void:
	print("-- command HP resolves immediately and visible reactions wait for impact")
	var harness := _make_harness()
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var attacker := _make_actor(root, &"rook", "Rook", ARCHER_STATS, ARCHER_VISUAL, Vector2i.ZERO)
	var target := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i.RIGHT, false)
	var feedback := HitFeedback.new()
	feedback.fighters = root
	feedback.hitstop_enabled = false
	root.add_child(feedback)
	attacker.start_turn()
	var hp_before := target.data.hp

	EventBus.ability_resolving.emit(attacker, target)
	target.data.hp -= 1
	EventBus.ability_resolving.emit(attacker, target)
	_expect(target.ability_impact_hp_before == hp_before - 1, "nested resolution saves its own HP")
	EventBus.ability_resolved.emit(attacker, target)
	_expect(target.ability_impact_hp_before == hp_before, "closing nested resolution restores outer HP")
	EventBus.ability_resolved.emit(attacker, target)
	_expect(target.ability_impact_hp_before == -1, "closing outer resolution clears its snapshot")
	target.data.hp = hp_before

	AbilityCommandScript.new(attacker, target, SWORD).execute()
	var damage := hp_before - target.data.hp
	_expect(target.ability_impact_hp_before == -1, "the command closes its presentation snapshot")
	_expect(damage > 0 and not target.is_knocked_out(), "damage resolves during command execution")
	_expect(attacker.visuals.state == &"attack", "archer starts the swing")
	_expect(target.visuals.state == &"idle", "target waits for impact before playing hurt")
	_expect(feedback.floating_labels().is_empty(), "no damage number before impact")

	await _wait_until(func() -> bool: return not animator.is_playing())
	_expect(target.visuals.state == &"hurt", "target plays hurt at impact")
	var labels := feedback.floating_labels()
	_expect(labels.size() == 1 and labels[0].text == "-%d" % damage, "impact shows one actual damage number")

	feedback.clear_floating_labels()
	target.apply_damage(target.data.hp - 1)
	feedback.clear_floating_labels()
	await _wait_until(func() -> bool: return target.visuals.state == &"idle")
	attacker.start_turn()
	AbilityCommandScript.new(attacker, target, SWORD).execute()
	_expect(target.is_knocked_out(), "the final blow knocks out the target immediately in the rules")
	_expect(target.visuals.state == &"idle", "death animation waits for the final blow")
	_expect(feedback.floating_labels().is_empty(), "lethal damage also waits for impact")
	await _wait_until(func() -> bool: return not animator.is_playing())
	_expect(target.visuals.state == &"death", "death plays at the final blow's impact")
	labels = feedback.floating_labels()
	_expect(labels.size() == 1 and labels[0].text == "-1", "overkill number reports only HP removed")
	await _teardown_harness(harness)


## A feat's own damage (Splinter's splash) resolves with the shot in the rules, but its number and its hurt
## reaction wait for the shot to land, alongside the main target's
func _check_feat_side_damage_lands_with_the_hit() -> void:
	print("-- a feat's side damage shows when the ability lands, not before")
	var harness := _make_harness()
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var attacker := _make_actor(root, &"rook", "Rook", ARCHER_STATS, ARCHER_VISUAL, Vector2i.ZERO)
	var target := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i(3, 0), false)
	var beside := _make_actor(root, &"beside", "Beside", FIGHTER_STATS, HERO_VISUAL, Vector2i(3, 1), false)
	var feedback := HitFeedback.new()
	feedback.fighters = root
	feedback.hitstop_enabled = false
	root.add_child(feedback)
	attacker.data.feats.append(load("res://combat/feats/splinter.tres"))
	attacker.start_turn()
	var everyone: Array[Character] = [attacker, target, beside]
	var target_before := target.data.hp
	var beside_before := beside.data.hp

	AbilityCommandScript.new(attacker, target, load("res://combat/abilities/bow.tres"), null, everyone).execute()
	var shot := target_before - target.data.hp
	var splash := beside_before - beside.data.hp
	_expect(shot > 0 and splash > 0, "the shot and its splash both resolve in the rules at once (%d and %d)" % [shot, splash])
	_expect(target.ability_impact_hp_before == -1 and beside.ability_impact_hp_before == -1,
		"and both presentation snapshots are closed afterwards")
	_expect(feedback.floating_labels().is_empty(), "no number shows before the shot lands, the splash's included")
	_expect(target.visuals.state == &"idle" and beside.visuals.state == &"idle", "and neither reacts before it lands")

	await _wait_until(func() -> bool: return not animator.is_playing())
	var texts: Array[String] = []
	for label in feedback.floating_labels():
		texts.append(label.text)
	texts.sort()
	var expected: Array[String] = ["-%d" % shot, "-%d" % splash]
	expected.sort()
	_expect(texts == expected, "at impact both numbers show, each its own actual damage (%s)" % [texts])
	_expect(target.visuals.state == &"hurt" and beside.visuals.state == &"hurt", "and both play their hurt reaction")
	await _teardown_harness(harness)


## A status resolves with the ability in the rules, but its name waits for the swing to land like a number does.
## That holds for an ability that deals no damage at all (Hunter's Mark), which presents no HP change
func _check_status_pops_when_the_hit_lands() -> void:
	print("-- a status's name shows when the ability lands, not before")
	var harness := _make_harness()
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var attacker := _make_actor(root, &"rook", "Rook", ARCHER_STATS, ARCHER_VISUAL, Vector2i.ZERO)
	var target := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i(3, 0), false)
	var feedback := HitFeedback.new()
	feedback.fighters = root
	feedback.hitstop_enabled = false
	root.add_child(feedback)
	var everyone: Array[Character] = [attacker, target]

	# No damage: the status is the whole ability
	var mark := load("res://combat/abilities/hunters_mark.tres") as AbilityData
	var marked := mark.status
	attacker.start_turn()
	AbilityCommandScript.new(attacker, target, mark, null, everyone).execute()
	_expect(target.has_status(marked.id), "the status is on the target at once in the rules")
	_expect(feedback.floating_labels().is_empty(), "but no name floats before the cast lands")
	await _wait_until(func() -> bool: return not animator.is_playing())
	var labels := feedback.floating_labels()
	_expect(labels.size() == 1 and labels[0].text == marked.shown_name(),
		"when it lands the name floats, though no HP moved (%d labels)" % labels.size())
	if labels.size() == 1:
		_expect(_rgb_approx(labels[0].self_modulate, marked.popup_color()), "in the status's colour")
	feedback.clear_floating_labels()

	# With damage: the name sits one line above the number
	var slow := load("res://combat/status_effects/slow.tres") as StatusEffectData
	var strike := load("res://combat/abilities/bow.tres").duplicate() as AbilityData
	strike.status = slow
	strike.status_chance = 100
	attacker.start_turn()
	var hp_before := target.data.hp
	AbilityCommandScript.new(attacker, target, strike, null, everyone).execute()
	var dealt := hp_before - target.data.hp
	_expect(dealt > 0 and target.has_status(slow.id), "the shot hurts and slows in the rules (%d damage)" % dealt)
	_expect(feedback.floating_labels().is_empty(), "and neither the number nor the name shows before it lands")
	await _wait_until(func() -> bool: return not animator.is_playing())
	labels = feedback.floating_labels()
	_expect(labels.size() == 2, "at impact the number and the name both show (%d labels)" % labels.size())
	if labels.size() == 2:
		var number := labels[0] if labels[0].text.begins_with("-") else labels[1]
		var name_label := labels[1] if number == labels[0] else labels[0]
		_expect(number.text == "-%d" % dealt and name_label.text == slow.shown_name(), "one is the damage and one is the status")
		_expect(name_label.position.y < number.position.y, "and the status sits above the damage")
	await _teardown_harness(harness)


func _rgb_approx(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.01 and absf(a.g - b.g) < 0.01 and absf(a.b - b.b) < 0.01


func _check_player_roll_before_impact() -> void:
	print("-- player dice precede impact and release input on pause or combat end")
	var harness := _make_harness()
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var attacker := _make_actor(root, &"rook", "Rook", ARCHER_STATS, ARCHER_VISUAL, Vector2i.ZERO)
	var target := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i.RIGHT, false)
	var overlay := DiceOverlay.new()
	overlay.focus_mode = Control.FOCUS_ALL
	overlay.reduced_motion = true
	overlay.time_scale = 0.25
	animator.add_child(overlay)
	var input := InputController.new()
	input.name = "DiceInput"
	animator.add_child(input)
	animator.input_path = ^"DiceInput"
	animator.dice_overlay = overlay
	animator.show_rolls = true
	var hud_button := Button.new()
	root.add_child(hud_button)

	var events: Array[String] = []
	overlay.finished.connect(func(total: int) -> void: events.append("roll %d" % total))
	animator.hit_landed.connect(func(_a: Node, _t: Node, _ab: AbilityData, _amt: int) -> void:
		events.append("impact")
	)
	attacker.start_turn()
	var command := AbilityCommandScript.new(attacker, target, SWORD)
	command.execute()
	_expect(overlay.visible and input.is_locked() and events.is_empty(), "the player roll opens before any impact")
	_expect(overlay.get_node_or_null("RollCaption") == null and _visible_text_of(overlay) == "",
		"the roll pop-up shows only the dice, with no caption text over them")
	# The HUD can refocus the ability bar after the command spends the action.
	hud_button.grab_focus()
	await get_tree().process_frame
	_expect(overlay.get_viewport().gui_get_focus_owner() == overlay, "the overlay owns focus during the roll")

	get_tree().paused = true
	EventBus.state_changed.emit(GameManager.State.PAUSE)
	await get_tree().create_timer(0.35).timeout
	_expect(not overlay.visible and not input.is_locked(), "pause leaves the pause menu visible and usable")
	_expect(animator.is_playing() and events.is_empty(), "pause freezes dice and impact playback")
	get_tree().paused = false
	EventBus.state_changed.emit(GameManager.State.COMBAT)
	_expect(overlay.visible and input.is_locked(), "resume restores the same roll")
	var finished := await _wait_until(func() -> bool: return not animator.is_playing())
	_expect(finished and events == ["roll %d" % command.roll.total, "impact"],
		"the actual command roll completes exactly once before the impact")
	_expect(not overlay.visible and not input.is_locked(), "completed roll hides its art and releases input")
	_expect(hud_button.has_focus(), "roll completion restores focus to the ability bar")
	EventBus.ability_rolled.emit(target, SWORD, command.roll)
	_expect(not animator.is_playing(), "enemy rolls skip the dice cut-in")

	EventBus.ability_rolled.emit(attacker, SWORD, command.roll)
	_expect(overlay.get_node_or_null("RollCaption") == null and _visible_text_of(overlay) == "",
		"later rolls carry no caption either")
	EventBus.ability_used.emit(attacker, target, SWORD, 1)
	EventBus.combat_ended.emit(false)
	_expect(not animator.is_playing() and not overlay.visible and not input.is_locked(),
		"combat end clears the roll, pending impact and input lock")
	EventBus.ability_rolled.emit(attacker, SWORD, command.roll)
	finished = await _wait_until(func() -> bool: return not animator.is_playing())
	_expect(finished and events.size() == 3, "the next battle can present a roll after an abort")
	await _teardown_harness(harness)


func _check_ability_interrupted_by_hurt_and_death() -> void:
	print("-- ability interrupted by hurt / death does not deadlock and preserves hurt/death state")
	var harness := _make_harness(0.06)
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var hero := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 0), true)
	var hero_ko := _make_actor(root, &"hero_ko", "HeroKO", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 2), true)
	var enemy := _make_actor(root, &"enemy", "Enemy", FIGHTER_STATS, ARCHER_VISUAL, Vector2i(1, 0), false)
	await get_tree().process_frame

	var hit_actors: Array[Node] = []
	animator.hit_landed.connect(func(a: Node, _t: Node, _ab: AbilityData, _amt: int) -> void:
		hit_actors.append(a)
	)

	# 1) Non-fatal hurt mid-ability: must wake gate cleanly and let follow-up queued event run.
	EventBus.ability_used.emit(hero, enemy, SWORD, 6)
	EventBus.ability_used.emit(enemy, hero, POTION, 4)
	_expect(hero.visuals.state == &"attack", "hero starts attack before hurt interruption")
	await get_tree().process_frame
	hero.take_hit(8)
	_expect(hero.visuals.state == &"hurt", "hero switches to hurt mid-attack")

	var drained_hurt := await _wait_until(func() -> bool: return not animator.is_playing(), 2500)
	_expect(drained_hurt, "animator does not deadlock when hurt interrupts ability")
	_expect(hit_actors.has(enemy), "follow-up queued ability still runs after hurt interruption")

	# 2) Fatal KO (death) mid-ability: must wake gate cleanly, skip hit_landed for dead actor,
	#    keep visuals in death, and let follow-up queued event run.
	hit_actors.clear()
	EventBus.ability_used.emit(hero_ko, enemy, FIREBALL, 12)
	EventBus.ability_used.emit(enemy, hero, POTION, 3)
	_expect(hero_ko.visuals.state == &"bigattack", "hero_ko starts bigattack before KO interruption")
	await get_tree().process_frame
	hero_ko.take_hit(99)
	_expect(hero_ko.is_knocked_out() and hero_ko.visuals.state == &"death", "hero_ko switches to death mid-bigattack")

	var drained_death := await _wait_until(func() -> bool: return not animator.is_playing(), 2500)
	_expect(drained_death, "animator does not deadlock when death interrupts ability")
	_expect(not hit_actors.has(hero_ko), "knocked-out actor does not emit hit_landed after death interruption")
	_expect(hit_actors.has(enemy), "follow-up queued ability still runs after death interruption")
	_expect(hero_ko.visuals.state == &"death", "hero_ko visuals stay in death without clobbering to idle")

	await _teardown_harness(harness)


func _check_stalled_attack() -> void:
	print("-- stalled attack times out and releases the next event")
	var harness := _make_harness(0.06)
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var archer := _make_actor(root, &"archer", "Archer", ARCHER_STATS, ARCHER_VISUAL, Vector2i(0, 0), true)
	var enemy := _make_actor(root, &"enemy", "Enemy", FIGHTER_STATS, null, Vector2i(1, 0), false)
	await get_tree().process_frame

	var hits: Array[Node] = []
	animator.hit_landed.connect(func(actor: Node, _target: Node, _ability: AbilityData, _amount: int) -> void:
		hits.append(actor)
	)
	# A zero-speed player keeps the attack current without emitting its completion signal.
	var player := archer.visuals.player
	player.speed_scale = 0.0
	EventBus.ability_used.emit(archer, enemy, SWORD, 6)
	_expect(
		player.is_playing() and player.get_playing_speed() == 0.0
		and player.current_animation == String(archer.visuals.find(&"attack", &"right")),
		"the selected attack is active with zero playback speed"
	)
	# Allow three nominal clip lengths (minimum one second), plus scheduling headroom.
	var clip_seconds := player.current_animation_length if player.is_playing() else 0.0
	var deadline_ms := ceili((maxf(1.0, clip_seconds * 3.0) + 1.0) * 1000.0)
	EventBus.ability_used.emit(enemy, enemy, POTION, 3)
	await get_tree().process_frame
	_expect(animator.pending_count() == 1 and hits.is_empty(), "the next event waits behind the stalled attack")

	var drained := await _wait_until(func() -> bool: return not animator.is_playing(), deadline_ms)
	_expect(drained and animator.pending_count() == 0, "watchdog releases the stalled attack and drains the queue")
	_expect(hits == [archer, enemy], "watchdog delivers the attack's fallback hit once, then the next event")
	_expect(archer.visuals.state == &"idle", "the watchdog returns the stalled attacker to idle")

	await _teardown_harness(harness)


func _check_fighters_joined() -> void:
	print("-- a fighter that joins a fight under way animates like any other")
	var harness := _make_harness(0.06)
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	await get_tree().process_frame

	# CombatManager._spawn_enemy() calls Character.setup(), which mounts the visual, so an add
	# already draws by the time `fighters_joined` is emitted. The animator needs no mounting
	# step of its own; what matters is that a fighter born mid-fight animates like the rest.
	var add := _make_actor(root, &"add", "Add", FIGHTER_STATS, HERO_VISUAL, Vector2i(1, 1), false)
	var target := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i(1, 0), true)
	await get_tree().process_frame
	_expect(add.visuals != null, "a late joiner carries its visual out of setup()")

	EventBus.fighters_joined.emit([add, null])
	_expect(add.visuals != null, "fighters_joined leaves the mounted visual alone")

	var hits: Array[Node] = []
	animator.hit_landed.connect(func(a: Node, _t: Node, _ab: AbilityData, _amt: int) -> void:
		hits.append(a)
	)

	var path: Array[Vector2i] = [Vector2i(1, 1), Vector2i(1, 2)]
	add.cell = Vector2i(1, 2)
	EventBus.fighter_moved.emit(add, path)
	_expect(add.visuals.state == &"walk", "a late joiner walks when it moves")
	var walked := await _wait_until(func() -> bool: return not animator.is_playing(), 2000)
	_expect(
		walked and add.position.is_equal_approx(IsoMetrics.cell_to_world(Vector2i(1, 2))),
		"a late joiner's walk finishes on its cell"
	)

	add.cell = Vector2i(1, 1)
	EventBus.ability_used.emit(add, target, SWORD, 5)
	_expect(add.visuals.state == &"attack", "a late joiner swings when it attacks")
	var swung := await _wait_until(func() -> bool: return not animator.is_playing(), 2000)
	_expect(swung and hits.has(add), "a late joiner's attack lands hit_landed")

	await _teardown_harness(harness)


func _check_boss_form_art() -> void:
	print("-- boss forms change clips on the same artwork")
	var harness := _make_harness()
	var root := harness["root"] as Node3D
	var def: CharacterDefinition = EncounterData.boss_stub().enemies[0]["character"]
	var boss := _make_actor(root, def.id, def.display_name, def.stats, def.visual, Vector2i(1, 3), false)
	var data := boss.data
	boss.face(Vector2i.LEFT)
	var art := boss.visuals
	_expect(art.scene_file_path.ends_with("/boss_visuals.tscn") and art.form == &"hero",
		"the boss starts in its own art, wearing the fighter form")
	var played := []
	# The player also reports "" each time a clip ends, before the next one starts
	var record := func(clip: String) -> void:
		if not clip.is_empty():
			played.append(clip.get_file())
	art.player.current_animation_changed.connect(record)
	art.reveal()
	_expect(art.state == &"transform" and art.form == &"hero", "the fight opens with the boss revealing its fighter form")
	await art.animation_finished
	_expect(played.slice(0, 2) == ["boss_laugh", "boss_to_hero"] and art.state == &"idle"
		and String(art.player.current_animation).contains("hero_idle"),
		"the reveal laughs, transforms, then idles as the fighter (played %s)" % [played])
	for phase: Dictionary in EncounterData.boss_stub().enemies[0]["phases"]:
		var form: CharacterStats = phase["stats"]
		boss.data.hp = floori(boss.data.max_hp * 0.5)
		var expected_hp := ceili(float(boss.data.hp) / boss.data.max_hp * form.max_hp())
		var previous_form := art.form
		played.clear()
		boss.take_form(form)
		_expect(art.state == &"transform", "%s starts with a transformation" % form.display_name)
		await art.animation_finished
		var expected_clips := ["boss_reset_%s" % previous_form, "boss_laugh", "boss_to_%s" % form.form_anim_prefix]
		_expect(played.slice(0, 3) == expected_clips,
			"%s drops the old form, laughs, then transforms (played %s)" % [form.display_name, played])
		_expect(boss.visuals == art and art.form == form.form_anim_prefix,
			"%s changes clips on the same artwork" % form.display_name)
		var wanted := String(art.find(&"idle", art.shown_facing()))
		_expect(art.state == &"idle" and art.facing == &"left" and art.player.current_animation == wanted
			and wanted.contains(String(form.form_anim_prefix)), "the new form idles while preserving facing")
		_expect(boss.data == data and boss.data.hp == expected_hp and boss.cell == Vector2i(1, 3)
			and not boss.is_player_side, "the boss keeps its identity, cell, side and HP share")
	art.player.current_animation_changed.disconnect(record)
	await _teardown_harness(harness)



func _check_abort_on_end_leave_pause_and_undo() -> void:
	print("-- combat_ended, state_changed, PAUSE, and undo_move abort behavior")
	var harness := _make_harness(0.15)
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var hero := _make_actor(root, &"hero", "Hero", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 0), true)
	var enemy := _make_actor(root, &"enemy", "Enemy", FIGHTER_STATS, HERO_VISUAL, Vector2i(5, 0), false)
	await get_tree().process_frame

	var hits: Array = []
	animator.hit_landed.connect(func(_a: Node, _t: Node, _ab: AbilityData, _amt: int) -> void:
		hits.append(true)
	)

	# PAUSE should NOT abort playback; leaving COMBAT or combat_ended SHOULD.
	var long_path: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)]
	hero.cell = Vector2i(3, 0)
	EventBus.fighter_moved.emit(hero, long_path)
	EventBus.ability_used.emit(hero, enemy, SWORD, 8)
	_expect(animator.is_playing() and animator.pending_count() == 1, "walk + queued ability active before PAUSE")

	EventBus.state_changed.emit(GameManager.State.PAUSE)
	_expect(animator.is_playing() and animator.pending_count() == 1, "state_changed(PAUSE) preserves in-flight animation and queue")

	# Now combat_ended fires and actors are freed mid-walk: must clear cleanly with zero errors.
	EventBus.combat_ended.emit(true)
	hero.queue_free()
	enemy.queue_free()
	_expect(not animator.is_playing(), "combat_ended resets is_playing() to false immediately")
	_expect(animator.pending_count() == 0, "combat_ended clears queued events immediately")
	await get_tree().process_frame
	await get_tree().create_timer(0.25).timeout
	_expect(hits.is_empty(), "aborted queued ability never fires hit_landed on freed actors")

	# Test state_changed leaving COMBAT (EXPLORATION) also aborts cleanly.
	var hero2 := _make_actor(root, &"hero2", "Hero2", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 0), true)
	var enemy2 := _make_actor(root, &"enemy2", "Enemy2", FIGHTER_STATS, HERO_VISUAL, Vector2i(2, 0), false)
	await get_tree().process_frame
	hero2.cell = Vector2i(2, 0)
	EventBus.fighter_moved.emit(hero2, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)] as Array[Vector2i])
	EventBus.ability_used.emit(hero2, enemy2, FIREBALL, 10)
	EventBus.state_changed.emit(GameManager.State.EXPLORATION)
	_expect(not animator.is_playing() and animator.pending_count() == 0, "state_changed(EXPLORATION) aborts and clears queue")
	await get_tree().create_timer(0.20).timeout
	_expect(hits.is_empty(), "aborted fireball never fires hit_landed")

	# Test undo_move() cell snap mid-walk cancels active walk cleanly and restores position/idle.
	var undo_start := Vector2i(0, 2)
	var undo_dest := Vector2i(3, 2)
	hero2.cell = undo_start
	await get_tree().process_frame
	hero2.cell = undo_dest
	EventBus.fighter_moved.emit(
		hero2,
		[Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2), undo_dest] as Array[Vector2i]
	)
	await get_tree().create_timer(0.05).timeout
	_expect(animator.is_playing() and hero2.visuals.state == &"walk", "walk is active before undo")

	# Simulate CombatManager.undo_move(): snap cell back and emit combat_state_changed.
	hero2.cell = undo_start
	EventBus.combat_state_changed.emit()
	await _wait_until(func() -> bool: return not animator.is_playing(), 1000)
	_expect(
		hero2.cell == undo_start
		and hero2.position.is_equal_approx(IsoMetrics.cell_to_world(undo_start)),
		"undo_move() cancels active walk and keeps actor at undo_start position"
	)
	_expect(
		hero2.visuals.state == &"idle",
		"undo_move() returns visuals to idle (got '%s')" % hero2.visuals.state
	)
	_expect(not animator.is_playing(), "animator finishes cleanly after undone walk")

	await _teardown_harness(harness)


func _check_actor_freed_mid_walk() -> void:
	print("-- actor.queue_free() mid-walk drains cleanly without hanging")
	var harness := _make_harness(0.15)
	var root := harness["root"] as Node3D
	var animator := harness["animator"] as CombatAnimator
	var walker := _make_actor(root, &"walker", "Walker", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 0), true)
	var follower := _make_actor(root, &"follower", "Follower", FIGHTER_STATS, null, Vector2i(2, 0), false)
	var queued_walker := _make_actor(root, &"queued", "Queued Walker", FIGHTER_STATS, HERO_VISUAL, Vector2i(0, 1), true)
	await get_tree().process_frame

	var follower_hits := [0]
	animator.hit_landed.connect(func(a: Node, _t: Node, _ab: AbilityData, _amt: int) -> void:
		if a == follower:
			follower_hits[0] += 1
	)

	walker.cell = Vector2i(3, 0)
	EventBus.fighter_moved.emit(walker, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)] as Array[Vector2i])
	queued_walker.cell = Vector2i(1, 1)
	EventBus.fighter_moved.emit(queued_walker, [Vector2i(0, 1), Vector2i(1, 1)] as Array[Vector2i])
	EventBus.ability_used.emit(follower, walker, SLIME_BASH, 2)

	queued_walker.queue_free()
	await get_tree().process_frame
	_expect(not is_instance_valid(queued_walker) and animator.pending_count() == 2, "next walking actor is freed while both events are queued")
	walker.queue_free()

	var drained := await _wait_until(func() -> bool: return not animator.is_playing(), 1500)
	_expect(drained and animator.pending_count() == 0, "animator drains cleanly when walking actor is freed")
	_expect(follower_hits[0] == 1, "subsequent queued event runs after walking actor is freed")

	await _teardown_harness(harness)
