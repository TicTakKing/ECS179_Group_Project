extends RefCounted
## Game-flow checks loaded by test_flow.gd after the project autoloads enter the tree.

const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const TurnQueueScript := preload("res://combat/turn_queue.gd")
const SWORD := preload("res://combat/abilities/sword.tres")
const POTION := preload("res://combat/abilities/health_potion.tres")
const DIALOGUE_FIXTURE := "res://tests/dialogue_fixture.json"

var _tree: SceneTree
var _failures := 0
var MoveCommandScript: GDScript
var AbilityCommandScript: GDScript
var AIPortScript: GDScript
var gm: Node
var pathfinder: Node
var bus: Node
var party: Node


func run(tree: SceneTree) -> int:
	_tree = tree
	seed(179)
	_tree.change_scene_to_file("res://common/scenes/main.tscn")
	await _tree.process_frame
	await _tree.process_frame
	gm = _tree.root.get_node("GameManager")
	bus = _tree.root.get_node("EventBus")
	party = _tree.root.get_node("PartyManager")
	pathfinder = _tree.root.get_node("Pathfinder")
	MoveCommandScript = load("res://combat/commands/move_command.gd")
	AbilityCommandScript = load("res://combat/commands/ability_command.gd")
	AIPortScript = load("res://combat/ai_port.gd")
	await _check_main_menu_and_start()
	_let_the_ai_play_the_party()

	_test_ability_rules()
	_test_turn_resources()
	_test_ai_paths_around_walls()
	_test_moves_blocked_by_fighters()
	_test_initiative_order()
	_test_status_ticks_and_expires()
	_test_status_effect_rules()
	_test_status_applied_signal_and_popup_colors()
	_test_area_affects_and_shapes()
	_test_xp_and_level_ups()
	_test_level_up_offers()
	_test_level_up_requirements()
	_test_stat_feats()
	_test_endless_level_up_offers()
	_test_area_blocked_by_walls()
	_test_shatter()
	_test_feat_hooks()
	_test_fighter_feats()
	_test_archer_feats()
	_test_healer_feats()
	_test_mage_feats()
	_test_any_class_feats()
	_test_brainstorm_abilities()
	_test_brainstorm_feats()
	_test_snapshot_keeps_uses()
	_test_dungeon_refills_uses()
	_test_talk_ignored_outside_exploration()
	_test_pause_party_panel()
	_test_level_up_state()
	_test_dialogue_queue()
	_test_dialogue_files()
	_test_character_definitions()
	_test_music_follows_state()
	_test_sfx_cover_every_ability()
	await _test_pause_mid_fight_resumes()
	await _test_retry_refights_same_enemy()
	await _test_menus_follow_state()
	await _test_restart_game()
	await _test_player_turn_api()
	await _test_walk_into_melee_range()
	await _test_turn_ends_when_nothing_is_left()
	await _test_walled_off_fights_end()
	await _test_level_up_picker()
	await _test_endless_mode()

	print("Flow tests: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	return 1 if _failures > 0 else 0


## Most of the fight tests below wait for a battle to resolve itself, and there is nobody
## here to take a player's turn. A shipped run hands those turns to the player -- `main.tscn`
## sets `CombatHud.drive_player_turns` and `combat.tscn` sets `auto_play_party = false` --
## so the suite has to ask for an auto-playing party rather than inherit one. Without this,
## every `_wait_until_not_combat()` spins out its 200 tries while the manager waits on input
## that never comes.
##
## The HUD is the half that has to be turned off, and it has to go first: `CombatHud`
## re-asserts `auto_play_party = false` on the manager whenever it is driving turns, so
## setting the manager's flag alone is overwritten the moment the next fight starts.
##
## Call this again after anything that reloads `main.tscn`, which rebuilds both nodes on
## the scene's own defaults. `_test_player_turn_api` is the exception and drives a player
## turn deliberately, so it sets the flags the other way itself.
func _let_the_ai_play_the_party() -> void:
	var hud := _tree.current_scene.get_node_or_null("UI/CombatHud")
	var combat := _tree.current_scene.get_node_or_null("Combat")
	if hud == null or combat == null:
		push_error("FAIL: no CombatHud or Combat node to configure")
		_failures += 1
		return
	hud.drive_player_turns = false
	combat.auto_play_party = true


func _check(passed: bool, label: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + label)


## Test archetype: hp max HP, +2 STR, no armor, move 4, Sword plus 2 potions
func _stats(hp := 20) -> CharacterStats:
	var stats := CharacterStats.new()
	stats.base_hp = hp - 2 * CharacterStats.HP_PER_STRENGTH
	stats.strength = 2
	stats.move_range = 4
	stats.abilities = [SWORD, POTION]
	stats.uses[POTION] = 2
	return stats


## Hits far harder than the starting Fighter and can't be killed in time, so a fight against it is always lost
func _ogre() -> Dictionary:
	var stats := _stats(400)
	stats.strength = 10
	return {"enemies": [{"id": &"ogre", "name": "Ogre", "stats": stats}]}


func _fighter(display_name: String, cell: Vector2i, hp := 20) -> Character:
	var actor := CHARACTER_SCENE.instantiate() as Character
	_tree.root.add_child(actor)
	actor.setup(PartyMemberData.new(StringName(display_name), display_name, _stats(hp)), cell)
	return actor


func _test_ability_rules() -> void:
	var a := _fighter("A", Vector2i(0, 0))
	var b := _fighter("B", Vector2i(0, 2))
	var rng := RandomNumberGenerator.new()

	var far = AbilityCommandScript.new(a, b, SWORD)
	_check(not far.can_execute(), "sword can't hit 2 tiles away")
	b.cell = Vector2i(0, 1)
	for i in 50:
		var roll: int = SWORD.roll(a.data.stats, rng).total
		_check(roll >= 4 and roll <= 14, "2d6+2 rolls 4..14, got %d" % roll)
	var used := []
	var on_used := func(actor: Node, target: Node, ability: Resource, amount: int) -> void:
		used.append([actor, target, ability, amount])
	bus.ability_used.connect(on_used)
	a.start_turn()
	far.execute()
	bus.ability_used.disconnect(on_used)
	_check(b.data.hp < 20, "adjacent sword hit deals damage")
	_check(used.size() == 1 and used[0][0] == a and used[0][1] == b and used[0][2] == SWORD and used[0][3] == 20 - b.data.hp,
			"a hit reports who swung, at whom, with what and for how much")

	a.data.hp = 5
	var potion = AbilityCommandScript.new(a, a, POTION)
	potion.execute()
	a.start_turn()
	potion.execute()
	_check(a.data.hp > 5 and a.data.hp <= 20, "potions heal, capped at max HP")
	_check(not a.data.can_use(POTION), "2 potions used up")
	var hp_before := a.data.hp
	a.start_turn()
	potion.execute()
	_check(a.data.hp == hp_before, "third potion does nothing")
	_check(not AbilityCommandScript.new(a, b, POTION).can_execute(), "potion is self-only (range 0)")

	a.start_turn()
	b.data.hp = 0
	_check(not AbilityCommandScript.new(a, b, SWORD).can_execute(), "can't attack a knocked out fighter")
	b.data.hp = 20
	a.data.hp = 0
	_check(not AbilityCommandScript.new(a, b, SWORD).can_execute(), "a knocked out fighter can't act")
	a.free()
	b.free()


func _test_turn_resources() -> void:
	var a := _fighter("A", Vector2i(0, 0))
	var b := _fighter("B", Vector2i(0, 1), 100)
	_check(not AbilityCommandScript.new(a, b, SWORD).can_execute(), "no actions before turn starts")
	a.start_turn()
	var sword = AbilityCommandScript.new(a, b, SWORD)
	sword.execute()
	_check(not sword.can_execute(), "only one action per turn")
	_check(AbilityCommandScript.new(a, a, POTION).can_execute(), "bonus action still free after attacking")

	var world_grid: GridModel = pathfinder.get_grid()
	pathfinder.set_grid(GridModel.new(Rect2i(0, 9, 7, 5)))
	a.cell = Vector2i(0, 9)
	_check(not MoveCommandScript.new(a, Vector2i(5, 9)).can_execute(), "can't move 5 with move range 4")
	var walked := []
	var on_moved := func(_actor: Node, path: Array[Vector2i]) -> void: walked.append(path)
	bus.fighter_moved.connect(on_moved)
	MoveCommandScript.new(a, Vector2i(2, 9)).execute()
	MoveCommandScript.new(a, Vector2i(2, 11)).execute()
	bus.fighter_moved.disconnect(on_moved)
	_check(a.cell == Vector2i(2, 11) and a.moves_left == 0, "move, then move again, within budget")
	_check(walked.size() == 2 and walked[0].size() == 3 and walked[0][0] == Vector2i(0, 9) and walked[1][-1] == Vector2i(2, 11),
			"each move reports the route it walked, starting where it left")
	_check(not MoveCommandScript.new(a, Vector2i(2, 12)).can_execute(), "no moves left")
	pathfinder.set_grid(world_grid)
	a.free()
	b.free()


## A wall down column 3 with one gap at the bottom, the enemy on the left, the hero on the
## right. A straight-line walk would hit the wall; the AI has to take the detour.
func _test_ai_paths_around_walls() -> void:
	var world_grid: GridModel = pathfinder.get_grid()
	var grid := GridModel.new(Rect2i(0, 0, 7, 5))
	grid.fill_rect(Rect2i(3, 0, 1, 4), TileType.Id.WALL)
	pathfinder.set_grid(grid)

	var enemy := _fighter("Enemy", Vector2i(1, 1))
	var hero := _fighter("Hero", Vector2i(5, 1))
	var foes: Array[Character] = [hero]
	enemy.start_turn()
	AIPortScript.build_turn(enemy, foes).execute_all()
	_check(enemy.cell == Vector2i(2, 4) and enemy.moves_left == 0,
			"AI spends its 4 moves on the detour through the gap, got %s" % enemy.cell)
	_check(grid.is_walkable(enemy.cell), "AI never ends on a wall")

	# Another fighter standing in the only gap closes the route: no move, nothing spent.
	var blocker := _fighter("Blocker", Vector2i(3, 4))
	var allies: Array[Character] = [blocker]
	enemy.cell = Vector2i(1, 1)
	enemy.start_turn()
	AIPortScript.build_turn(enemy, foes, allies).execute_all()
	_check(enemy.cell == Vector2i(1, 1) and enemy.moves_left == 4, "a fighter in the gap blocks the AI's route")

	pathfinder.set_grid(world_grid)
	enemy.free()
	hero.free()
	blocker.free()


## A player move can't end on another fighter, and routes around one standing in the way.
func _test_moves_blocked_by_fighters() -> void:
	var world_grid: GridModel = pathfinder.get_grid()
	pathfinder.set_grid(GridModel.new(Rect2i(0, 0, 7, 5)))

	var hero := _fighter("Hero", Vector2i(0, 2))
	var blocked: Dictionary[Vector2i, bool] = {Vector2i(1, 2): true}
	hero.start_turn()
	_check(not MoveCommandScript.new(hero, Vector2i(1, 2), blocked).can_execute(), "can't end a move on another fighter")
	var around = MoveCommandScript.new(hero, Vector2i(2, 2), blocked)
	_check(around.can_execute(), "can walk around a fighter in the way")
	around.execute()
	_check(hero.cell == Vector2i(2, 2) and hero.moves_left == 0, "the detour costs 4 moves, got %d left" % hero.moves_left)

	pathfinder.set_grid(world_grid)
	hero.free()


func _test_initiative_order() -> void:
	var slow := _fighter("Slow", Vector2i.ZERO)
	var fast := _fighter("Fast", Vector2i.ZERO)
	var down := _fighter("Down", Vector2i.ZERO)
	slow.initiative = 3
	fast.initiative = 18
	down.initiative = 25
	down.data.hp = 0
	var queue = TurnQueueScript.new([slow, fast, down] as Array[Character])
	_check(queue.next_actor() == fast and queue.next_actor() == slow, "higher initiative goes first")
	_check(queue.next_actor() == fast, "a knocked out fighter's turn is skipped, even at the top of the order")
	slow.free()
	fast.free()
	down.free()


func _test_status_ticks_and_expires() -> void:
	var a := _fighter("A", Vector2i.ZERO)
	var poison := StatusEffectData.new()
	poison.hp_per_turn = -3
	poison.duration_turns = 2
	a.apply_status(poison)
	a.tick_status_effects()
	a.tick_status_effects()
	a.tick_status_effects()
	_check(a.data.hp == 14, "poison 3/turn for 2 turns = 6 damage, got %d" % (20 - a.data.hp))
	_check(a.status_effects.is_empty(), "expired status is removed")
	_check(poison.duration_turns == 2, "shared status resource untouched")
	a.free()


## A status built in code, so these tests don't depend on the content in combat/status_effects/
func _status(id: StringName, duration := 1) -> StatusEffectData:
	var effect := StatusEffectData.new()
	effect.id = id
	effect.duration_turns = duration
	return effect


## What the status pop-up is built from: the signal a status announces itself with, and the
## name and colour it floats in
func _test_status_applied_signal_and_popup_colors() -> void:
	var a := _fighter("A", Vector2i.ZERO)
	var seen: Array[StatusEffectData] = []
	a.status_applied.connect(func(effect: StatusEffectData) -> void: seen.append(effect))
	var shield := _status(&"shield", 2)
	a.apply_status(shield)
	_check(seen.size() == 1 and seen[0] == shield, "a new status announces itself with `status_applied`")
	_check(a.has_status(&"shield"), "and is already on the fighter when it does")
	a.apply_status(shield)
	_check(seen.size() == 2 and a.status_effects.size() == 1, "a refresh announces itself too, without adding a copy")
	var stacking := _status(&"charge_up", 2)
	stacking.stacks = true
	a.apply_status(stacking)
	a.apply_status(stacking)
	_check(seen.size() == 4, "and so does each copy of a stacking status")
	a.apply_status(null)
	_check(seen.size() == 4, "a null status announces nothing")
	a.free()

	var harmful := _status(&"poison", 2)
	harmful.hp_per_turn = -2
	var helpful := _status(&"shield", 2)
	helpful.armor_delta = 2
	_check(harmful.popup_color() == UiDesign.DANGER, "an uncoloured harmful status pops in the danger colour")
	_check(helpful.popup_color() == UiDesign.GOOD, "an uncoloured helpful status pops in the good colour")
	var picked := Color(0.1, 0.2, 0.3, 1.0)
	harmful.color = picked
	_check(harmful.popup_color() == picked, "a status with a colour picked pops in it, harmful or not")
	_check(_status(&"saving_grace").shown_name() == "Saving Grace", "an unnamed status shows its id, capitalised")
	var named := _status(&"slow")
	named.display_name = "Chilled"
	_check(named.shown_name() == "Chilled", "and a named one shows its name")

	# Every shipped status has a colour of its own, so a new one can't be forgotten
	var uncoloured: PackedStringArray = []
	var shipped := 0
	for file in DirAccess.get_files_at("res://combat/status_effects"):
		if not file.ends_with(".tres"):
			continue
		var effect := load("res://combat/status_effects/" + file) as StatusEffectData
		shipped += 1
		if effect == null or effect.color.a <= 0.0 or effect.shown_name().is_empty():
			uncoloured.append(file)
	_check(shipped > 0 and uncoloured.is_empty(), "every shipped status has a colour and a name, missing: %s" % [uncoloured])
	var by_id := {}
	var split: PackedStringArray = []
	for file in DirAccess.get_files_at("res://combat/status_effects"):
		if not file.ends_with(".tres"):
			continue
		var effect := load("res://combat/status_effects/" + file) as StatusEffectData
		if effect != null and by_id.has(effect.id) and by_id[effect.id] != effect.color:
			split.append(String(effect.id))
		by_id[effect.id] = effect.color
	_check(split.is_empty(), "statuses that share an id share a colour, split: %s" % [split])


## Effects read through Character: armor, damage, movement, stun, and refreshing instead of stacking
func _test_status_effect_rules() -> void:
	var a := _fighter("A", Vector2i.ZERO)
	var b := _fighter("B", Vector2i(0, 1), 100)

	# Armor: Shield lowers what a hit does, and Marked raises it
	var shield := _status(&"shield", 2)
	shield.armor_delta = 10
	var plain := a.damage_from(20)
	a.apply_status(shield)
	_check(a.damage_from(20) < plain, "Shield's armor lowers the damage a hit does")
	var marked := _status(&"marked", 2)
	marked.armor_delta = -10
	var open := _fighter("Open", Vector2i(3, 3))
	open.apply_status(marked)
	_check(open.damage_from(20) == 20 and open.data.stats.damage_taken(20) == 20,
			"a negative armor effect never drops below no armor, and the sheet is untouched")
	_check(a.data.stats.armor == 0, "effects are read through the character and never written to the shared class sheet")

	# Reapplying refreshes instead of adding a copy: half the turns left (rounded down) plus the
	# new duration. Only `stacks` adds a copy
	var longer := _status(&"shield", 3)
	longer.armor_delta = 10
	a.apply_status(longer)
	_check(a.status_effects.size() == 1 and a.status_effects[0].duration_turns == 4,
			"reapplying a status refreshes it to half the turns left plus the new duration (2 / 2 + 3), not a second copy")
	a.apply_status(shield)
	_check(a.status_effects.size() == 1 and a.status_effects[0].duration_turns == 4,
			"and again off the new total (4 / 2 + 2)")
	_check(shield.duration_turns == 2 and longer.duration_turns == 3, "the shared resources are untouched")
	var stacking := _status(&"charge_up", 2)
	stacking.stacks = true
	b.apply_status(stacking)
	b.apply_status(stacking)
	_check(b.status_effects.size() == 2, "a stacking status adds a copy each time")
	b.status_effects.clear()

	# Movement: Slow takes moves at once, counts down at the end of the turn, and moves are restored after
	a.status_effects.clear()
	a.start_turn()
	var slow := _status(&"slow")
	slow.move_delta = -2
	a.apply_status(slow)
	_check(a.moves_left == a.data.move_range - 2, "Slow takes 2 moves at once, mid-turn")
	_check(a.steps_walked() == 0, "and a lost move is not counted as a step walked")
	a.moves_left -= 1
	_check(a.steps_walked() == 1, "a step taken is")
	a.tick_status_effects()
	_check(not a.has_status(&"slow"), "a 1-turn Slow ends with that turn")
	a.start_turn()
	_check(a.moves_left == a.data.move_range, "and the next turn has its full moves back")
	var haste := _status(&"haste")
	haste.move_delta = 2
	a.apply_status(haste)
	_check(a.moves_left == a.data.move_range + 2, "Haste gives 2 moves at once")
	var root := _status(&"rooted")
	root.move_delta = -99
	a.apply_status(root)
	_check(a.moves_left == 0, "Rooted leaves no moves, and never negative")
	a.status_effects.clear()

	# Damage: a status on the attacker adds to each hit, before the target's armor
	var bless := _status(&"bless", 3)
	bless.damage_delta = 1
	a.apply_status(bless)
	a.start_turn()
	var swing = AbilityCommandScript.new(a, b, SWORD)
	swing.execute()
	_check(b.data.hp == 100 - (swing.roll.total + 1), "Bless adds 1 to the hit, got %d from a %d" % [100 - b.data.hp, swing.roll.total])
	a.tick_status_effects()
	a.tick_status_effects()
	_check(a.has_status(&"bless"), "Bless 3 survives two of its carrier's turns")
	a.tick_status_effects()
	_check(not a.has_status(&"bless"), "and ends after the third")

	# Stun: marks the next turn as lost, and a 1-turn Stun covers exactly one
	var stun := _status(&"stun")
	stun.skip_turn = true
	a.apply_status(stun)
	_check(a.is_stunned(), "Stun marks the fighter to lose its next turn")
	a.tick_status_effects()
	_check(not a.is_stunned(), "and ends after that one turn")

	# HP over time, and what counts as harmful
	var regen := _status(&"regen", 2)
	regen.hp_per_turn = 2
	a.data.hp = 10
	a.apply_status(regen)
	a.tick_status_effects()
	_check(a.data.hp == 12 and not regen.is_harmful() and stun.is_harmful() and marked.is_harmful(),
			"Regen heals at the end of the turn, and only the bad statuses count as harmful")

	# Cleanse removes the harmful ones and leaves the helpful ones
	var cleanse: AbilityData = load("res://combat/abilities/cleanse.tres")
	a.status_effects.clear()
	var venom := _status(&"poison", 3)
	venom.hp_per_turn = -1
	a.apply_status(venom)
	a.apply_status(bless)
	a.start_turn()
	AbilityCommandScript.new(a, a, cleanse).execute()
	_check(not a.has_status(&"poison") and a.has_status(&"bless"), "Cleanse removes the harmful status and keeps the helpful one")
	# A status only lands as often as its chance says
	var never := AbilityData.new()
	never.effect = AbilityData.Effect.NONE
	never.dice_count = 0
	never.status = _status(&"stun")
	never.status_chance = 0
	a.start_turn()
	AbilityCommandScript.new(a, b, never).execute()
	_check(not b.has_status(&"stun"), "a status with a 0% chance never lands")
	never.status_chance = 100
	a.start_turn()
	AbilityCommandScript.new(a, b, never).execute()
	_check(b.has_status(&"stun") and b.data.hp == 100 - (swing.roll.total + 1), "and at 100% always does, with no damage from a status-only ability")
	for fighter in [a, b, open]:
		fighter.free()


## An area catches by its shape and `affects`: allies only, enemies only or everyone, never past its footprint
func _test_area_affects_and_shapes() -> void:
	var world_grid: GridModel = pathfinder.get_grid()
	pathfinder.set_grid(GridModel.new(Rect2i(0, 0, 7, 5)))
	var healer := _fighter("Healer", Vector2i(2, 2))
	var ally := _fighter("Ally", Vector2i(3, 2))
	var foe := _fighter("Foe", Vector2i(2, 3))
	var corner := _fighter("Corner", Vector2i(3, 3))
	var far := _fighter("Far", Vector2i(2, 0))
	for fighter in [foe, corner, far]:
		fighter.is_player_side = false
	var everyone: Array[Character] = [healer, ally, foe, corner, far]

	var mass_heal := AbilityData.new()
	mass_heal.target = AbilityData.Target.CELL
	mass_heal.effect = AbilityData.Effect.HEAL
	mass_heal.affects = AbilityData.Affects.ALLIES
	mass_heal.area_radius = 1
	mass_heal.min_range = 0
	mass_heal.max_range = 4
	ally.data.hp = 5
	healer.data.hp = 5
	foe.data.hp = 5
	healer.start_turn()
	AbilityCommandScript.new(healer, null, mass_heal, Vector2i(2, 2), everyone).execute()
	_check(ally.data.hp > 5 and healer.data.hp > 5 and foe.data.hp == 5,
			"an ally area heals allies, the user included, and skips enemies")

	var blast := AbilityData.new()
	blast.target = AbilityData.Target.CELL
	blast.area_radius = 1
	blast.min_range = 0
	blast.max_range = 4
	var around := func(shape: GridModel.AreaShape, affects: AbilityData.Affects) -> Array[Character]:
		blast.area_shape = shape
		blast.affects = affects
		return AbilityCommandScript.new(healer, null, blast, Vector2i(2, 2), everyone)._area_targets(Vector2i(2, 2))

	var square: Array[Character] = around.call(GridModel.AreaShape.SQUARE, AbilityData.Affects.ENEMIES)
	_check(square.has(foe) and square.has(corner) and not square.has(far) and not square.has(ally) and not square.has(healer),
			"a square of radius 1 catches the enemies in its 3x3, corner included, and not its own side")
	var diamond: Array[Character] = around.call(GridModel.AreaShape.DIAMOND, AbilityData.Affects.ENEMIES)
	_check(diamond.has(foe) and not diamond.has(corner), "a diamond of radius 1 misses the diagonal")
	var cross: Array[Character] = around.call(GridModel.AreaShape.CROSS, AbilityData.Affects.ENEMIES)
	_check(cross.has(foe) and not cross.has(corner), "a cross of radius 1 reaches the sides but not the corners")
	blast.area_radius = 2
	cross = around.call(GridModel.AreaShape.CROSS, AbilityData.Affects.ENEMIES)
	_check(cross.has(far), "a cross of radius 2 reaches two cells along a line")
	blast.area_radius = 1
	var allies: Array[Character] = around.call(GridModel.AreaShape.SQUARE, AbilityData.Affects.ALLIES)
	_check(allies.has(healer) and allies.has(ally) and not allies.has(foe), "an ALLIES area catches only the user's side")
	var all: Array[Character] = around.call(GridModel.AreaShape.SQUARE, AbilityData.Affects.ALL)
	_check(all.has(healer) and all.has(ally) and all.has(foe) and all.has(corner) and not all.has(far),
			"an ALL area catches both sides inside its footprint")

	foe.data.hp = 100
	corner.data.hp = 100
	blast.area_shape = GridModel.AreaShape.DIAMOND
	blast.affects = AbilityData.Affects.ENEMIES
	blast.dice_count = 1
	blast.dice_sides = 4
	healer.start_turn()
	AbilityCommandScript.new(healer, null, blast, Vector2i(2, 2), everyone).execute()
	_check(foe.data.hp < 100 and corner.data.hp == 100 and ally.data.hp > 0 and healer.data.hp > 0,
			"a damaging area hurts the enemies inside its shape and nobody outside it")
	pathfinder.set_grid(world_grid)
	for fighter in everyone:
		fighter.free()


## Savage Attack, Medkit, Gust of Wind, Misty Step and Saving Grace
func _test_brainstorm_abilities() -> void:
	var world := _open_floor()

	# Savage Attack: 1d8 plus STR, and the target bleeds 2 a turn for 3 turns
	var hero := _fighter("Hero", Vector2i(0, 0))
	var foe := _foe("Foe", Vector2i(0, 1))
	var everyone: Array[Character] = [hero, foe]
	var savage := _ability("savage_attack")
	var hit = _cast(hero, foe, savage, everyone)
	_check(hit.roll.total >= 3 and hit.roll.total <= 10, "Savage Attack rolls 1d8 plus STR, got %d" % hit.roll.total)
	_check(foe.has_status(&"bleed"), "Savage Attack makes the target bleed")
	var card: Unlockable = null
	for entry: Unlockable in (load("res://entities/stats/fighter.tres") as CharacterStats).pool:
		if entry.ability == savage:
			card = entry
	_check(card != null and card.uses == 3, "Savage Attack is limited to 3 uses per dungeon")
	var after_hit := foe.data.hp
	foe.tick_status_effects()
	foe.tick_status_effects()
	foe.tick_status_effects()
	_check(after_hit - foe.data.hp == 6 and not foe.has_status(&"bleed"), "Bleed takes 2 a turn for 3 turns, then ends")
	_free_all(everyone)

	# Medkit: 1d10 on yourself or an ally one cell away, and no further
	hero = _fighter("Hero", Vector2i(0, 0))
	var near := _fighter("Near", Vector2i(0, 1))
	var far := _fighter("Far", Vector2i(0, 2))
	everyone = [hero, near, far]
	var medkit := _ability("medkit")
	hero.apply_damage(15)
	near.apply_damage(15)
	hero.has_action = true
	_check(AbilityCommandScript.new(hero, near, medkit).can_execute(), "Medkit reaches an ally one cell away")
	_check(not AbilityCommandScript.new(hero, far, medkit).can_execute(), "Medkit does not reach two cells away")
	_cast(hero, hero, medkit, everyone)
	_check(hero.data.hp >= 6 and hero.data.hp <= 15, "Medkit heals yourself 1d10, now %d" % hero.data.hp)
	_cast(hero, near, medkit, everyone)
	_check(near.data.hp >= 6 and near.data.hp <= 15, "Medkit heals an ally 1d10, now %d" % near.data.hp)
	_free_all(everyone)

	# Gust of Wind: shoves 5 cells down the line from the caster, and hurts more when something stops it
	var mage := _fighter("Mage", Vector2i(0, 0))
	foe = _foe("Foe", Vector2i(0, 1))
	everyone = [mage, foe]
	var gust := _ability("gust_of_wind")
	var moved: Array = []
	var on_moved := func(who: Node, path: Array[Vector2i]) -> void: moved.append([who, path])
	bus.fighter_moved.connect(on_moved)
	hit = _cast(mage, foe, gust, everyone)
	_check(foe.cell == Vector2i(0, 6), "Gust of Wind pushes the target 5 cells, now at %s" % foe.cell)
	_check(100 - foe.data.hp == hit.roll.total, "a full push adds no damage")
	_check(moved.size() == 1 and moved[0][1].size() == 6 and moved[0][1][0] == Vector2i(0, 1), "the push is announced as a route from where it started")
	bus.fighter_moved.disconnect(on_moved)
	var blocker := _foe("Blocker", Vector2i(0, 4))
	everyone.append(blocker)
	foe.cell = Vector2i(0, 1)
	foe.data.hp = 100
	hit = _cast(mage, foe, gust, everyone)
	var extra: int = 100 - foe.data.hp - hit.roll.total
	_check(foe.cell == Vector2i(0, 3), "a fighter in the way stops the push beside it, at %s" % foe.cell)
	_check(extra >= 1 and extra <= 6, "a stopped push adds 1d6, added %d" % extra)
	# Out of reach at 5 cells, but in reach from closer, and then the map's edge stops it too
	foe.cell = Vector2i(0, 5)
	foe.data.hp = 100
	blocker.cell = Vector2i(5, 5)
	_check(not AbilityCommandScript.new(mage, foe, gust, null, everyone).can_execute(), "Gust of Wind reaches only 4 cells")
	mage.cell = Vector2i(0, 3)
	hit = _cast(mage, foe, gust, everyone)
	extra = 100 - foe.data.hp - hit.roll.total
	_check(foe.cell == Vector2i(0, 6) and extra >= 1 and extra <= 6, "the edge of the floor stops a push as well")
	_free_all(everyone)

	# Misty Step: warps up to 8 cells (a diamond) to an empty cell, and costs the bonus action
	mage = _fighter("Mage", Vector2i(0, 0))
	foe = _foe("Foe", Vector2i(2, 2))
	var downed := _foe("Downed", Vector2i(3, 3), 1)
	downed.apply_damage(5)
	everyone = [mage, foe, downed]
	var step := _ability("misty_step")
	mage.has_action = true
	mage.has_bonus_action = true
	_check(not AbilityCommandScript.new(mage, null, step, Vector2i(2, 2), everyone).can_execute(), "Misty Step refuses a cell with a fighter in it")
	_check(not AbilityCommandScript.new(mage, null, step, Vector2i(3, 3), everyone).can_execute(), "Misty Step refuses a cell with a downed fighter in it")
	_check(not AbilityCommandScript.new(mage, null, step, Vector2i(5, 4), everyone).can_execute(), "Misty Step refuses a cell 9 steps away")
	var warps: Array = []
	var on_warp := func(who: Node, from: Vector2i, to: Vector2i) -> void: warps.append([who, from, to])
	bus.fighter_teleported.connect(on_warp)
	var warp = AbilityCommandScript.new(mage, null, step, Vector2i(4, 4), everyone)
	_check(warp.can_execute(), "Misty Step reaches an empty cell 8 steps away")
	warp.execute()
	bus.fighter_teleported.disconnect(on_warp)
	_check(mage.cell == Vector2i(4, 4), "Misty Step moves the caster to the cell")
	_check(mage.has_action and not mage.has_bonus_action, "Misty Step costs the bonus action only")
	_check(warps.size() == 1 and warps[0][1] == Vector2i(0, 0) and warps[0][2] == Vector2i(4, 4), "the warp is announced with where it left and landed")
	_free_all(everyone)

	# Saving Grace: the first blow that would knock the ally out leaves them on 1 HP and ends it
	var healer := _fighter("Healer", Vector2i(0, 0))
	var ward := _fighter("Ward", Vector2i(0, 6))
	everyone = [healer, ward]
	var grace := _ability("saving_grace")
	_cast(healer, ward, grace, everyone)
	_check(ward.has_status(&"saving_grace"), "Saving Grace blesses an ally 6 cells away")
	_check(healer.has_action and not healer.has_bonus_action, "Saving Grace is a bonus action")
	ward.take_hit(3)
	_check(ward.has_status(&"saving_grace"), "a hit that doesn't threaten a knockout leaves Saving Grace on")
	var before := ward.data.hp
	var dealt := ward.take_hit(500)
	_check(ward.data.hp == 1 and not ward.is_knocked_out() and dealt == before - 1,
		"a lethal hit leaves them on 1 HP, taking %d" % dealt)
	_check(not ward.has_status(&"saving_grace"), "Saving Grace is used up by the save")
	ward.take_hit(5)
	_check(ward.is_knocked_out(), "so the next lethal hit knocks them out")
	_free_all(everyone)

	# Unused, it lasts 10 turns. A damage-over-time tick is a blow, and uses the save up too
	healer = _fighter("Healer", Vector2i(0, 0))
	ward = _fighter("Ward", Vector2i(0, 6))
	everyone = [healer, ward]
	_cast(healer, ward, grace, everyone)
	for turn in 9:
		ward.tick_status_effects()
	_check(ward.has_status(&"saving_grace"), "Saving Grace is still on after 9 turns")
	ward.tick_status_effects()
	_check(not ward.has_status(&"saving_grace"), "Saving Grace lasts 10 turns")
	ward.take_hit(500)
	_check(ward.is_knocked_out(), "and once it ends a lethal hit knocks them out")
	_free_all(everyone)
	healer = _fighter("Healer", Vector2i(0, 0))
	ward = _fighter("Ward", Vector2i(0, 6))
	everyone = [healer, ward]
	_cast(healer, ward, grace, everyone)
	var bleed := StatusEffectData.new()
	bleed.id = &"test_bleed"
	bleed.hp_per_turn = -ward.data.hp
	bleed.duration_turns = 2
	ward.apply_status(bleed)
	ward.tick_status_effects()
	_check(ward.data.hp == 1 and not ward.has_status(&"saving_grace"), "a lethal bleed tick is saved once, on 1 HP")
	ward.tick_status_effects()
	_check(ward.is_knocked_out(), "and the next tick knocks them out")
	_free_all(everyone)
	pathfinder.set_grid(world)


## Stunner, Scavenger and Ace
func _test_brainstorm_feats() -> void:
	var world := _open_floor()

	# Stunner: a Stun or Root that isn't certain gets +30 points, capped at 100 when rolled
	var hero := _fighter("Hero", Vector2i(0, 0))
	var foe := _foe("Foe", Vector2i(0, 1))
	var everyone: Array[Character] = [hero, foe]
	var stunner := _give(hero, "stunner")
	var ctx := AbilityContext.new()
	var stun: StatusEffectData = load("res://combat/status_effects/stun.tres")
	var rooted: StatusEffectData = load("res://combat/status_effects/rooted.tres")
	var slow: StatusEffectData = load("res://combat/status_effects/slow.tres")
	_check(stunner.modify_status_chance(ctx, stun, 60) == 90, "Stunner: a 60% Stun becomes 90%")
	_check(stunner.modify_status_chance(ctx, rooted, 60) == 90, "Stunner: a 60% Root becomes 90%")
	_check(stunner.modify_status_chance(ctx, stun, 100) == 100, "Stunner: a certain Stun stays certain")
	_check(stunner.modify_status_chance(ctx, slow, 60) == 60, "Stunner: a Slow is left alone")
	var bash: AbilityData = _ability("shield_bash").duplicate()
	bash.status_chance = 70
	var stunned := 0
	for i in 20:
		foe.status_effects.clear()
		_cast(hero, foe, bash, everyone)
		stunned += 1 if foe.is_stunned() else 0
		foe.data.hp = 100
	_check(stunned == 20, "Stunner: 70%% plus 30 always stuns, %d of 20" % stunned)
	_free_all(everyone)

	# Scavenger: a kill has ScavengerFeat.REFUND_CHANCE to give back a use of the spent ability with the fewest left
	hero = _fighter("Hero", Vector2i(0, 0))
	foe = _foe("Foe", Vector2i(0, 1), 1)
	var zap := _ability("zap")
	hero.data.stats.abilities.append(zap)
	hero.data.stats.uses[zap] = 3
	hero.data.uses_left[zap] = 2
	hero.data.uses_left[POTION] = 0
	var scavenger := _give(hero, "scavenger")
	var lucky_seed := -1
	var unlucky_seed := -1
	for candidate in 200:
		var probe := RandomNumberGenerator.new()
		probe.seed = candidate
		# One draw per seed, as the feat makes, so a seed is judged on the roll it would give
		var roll := probe.randf()
		if roll < ScavengerFeat.REFUND_CHANCE and lucky_seed < 0:
			lucky_seed = candidate
		elif roll >= ScavengerFeat.REFUND_CHANCE and unlucky_seed < 0:
			unlucky_seed = candidate
	ctx = AbilityContext.new()
	ctx.actor = hero
	ctx.target = foe
	ctx.rng = RandomNumberGenerator.new()
	ctx.rng.seed = unlucky_seed
	scavenger.on_knockout(ctx)
	_check(hero.data.uses_left[POTION] == 0 and hero.data.uses_left[zap] == 2, "Scavenger: usually gives nothing back")
	ctx.rng.seed = lucky_seed
	scavenger.on_knockout(ctx)
	_check(hero.data.uses_left[POTION] == 1 and hero.data.uses_left[zap] == 2, "Scavenger: gives a use back to the ability with the fewest left")
	hero.data.uses_left[POTION] = 2
	hero.data.uses_left[zap] = 3
	ctx.rng.seed = lucky_seed
	scavenger.on_knockout(ctx)
	_check(hero.data.uses_left[POTION] == 2 and hero.data.uses_left[zap] == 3, "Scavenger: nothing to give back when nothing is spent")
	var ally := _fighter("Ally", Vector2i(1, 1), 1)
	ctx.target = ally
	hero.data.uses_left[POTION] = 0
	ctx.rng.seed = lucky_seed
	scavenger.on_knockout(ctx)
	_check(hero.data.uses_left[POTION] == 0, "Scavenger: only an enemy's knockout counts")
	ally.free()
	foe.free()
	hero.free()

	# Ace: each turn in a row with a knockout adds 1 to the next turn's first attack, stacking
	hero = _fighter("Hero", Vector2i(0, 0))
	var first := _foe("First", Vector2i(0, 1), 1)
	var second := _foe("Second", Vector2i(1, 0), 1)
	var dummy := _foe("Dummy", Vector2i(-1, 0), 1000)
	everyone = [hero, first, second, dummy]
	_give(hero, "ace")
	_begin_turn(hero, everyone)
	_cast(hero, first, SWORD, everyone)
	_check(first.is_knocked_out(), "Ace: the first turn's knockout")
	_begin_turn(hero, everyone)
	var swing = _cast(hero, second, SWORD, everyone)
	_check(second.is_knocked_out(), "Ace: the second turn's first attack, which also knocks out")
	swing = _cast(hero, dummy, SWORD, everyone)
	_check(1000 - dummy.data.hp == swing.roll.total, "Ace: only the first attack of a turn gets the bonus")
	dummy.data.hp = 1000
	_begin_turn(hero, everyone)
	swing = _cast(hero, dummy, SWORD, everyone)
	_check(1000 - dummy.data.hp == swing.roll.total + 2, "Ace: two knockout turns in a row add 2")
	dummy.data.hp = 1000
	_begin_turn(hero, everyone)
	swing = _cast(hero, dummy, SWORD, everyone)
	_check(1000 - dummy.data.hp == swing.roll.total, "Ace: a turn with no knockout ends the streak")
	_free_all(everyone)
	pathfinder.set_grid(world)


func _test_snapshot_keeps_uses() -> void:
	var hero: PartyMemberData = party.members[0]
	hero.spend_use(POTION)
	party.take_snapshot()
	hero.spend_use(POTION)
	party.restore_snapshot()
	_check(party.members[0].uses_left[POTION] == 1, "retry restores potion count")
	party.members[0].refill_uses()


func _test_dungeon_refills_uses() -> void:
	var hero: PartyMemberData = party.members[0]
	hero.spend_use(POTION)
	gm.load_dungeon(DungeonData.new())
	_check(hero.uses_left[POTION] == 2, "new dungeon refills ability uses")


## Pause screen party strip: one plate per member in join order, empty slots stay blank and won't open.
func _test_pause_party_panel() -> void:
	party.reset()
	var panel: Control = load("res://ui/pause/party_panel.gd").new()
	_tree.root.add_child(panel)
	panel.set_process(false)  # hover follows the real mouse; drive open() directly instead
	party.add_member(PartyMemberData.new(&"rook", "Rook", _stats()))
	_check(panel._plate_labels[0].text == "Estragon" and panel._plate_labels[1].text == "Rook", "slots fill in join order")
	_check(panel._plate_labels[2].text == "" and not panel.is_slot_filled(2), "empty slot has no name")
	panel.open(2)
	_check(panel.open_slot() == -1, "an empty slot doesn't open")
	panel.open(1)
	_check(panel.open_slot() == 1 and panel._boxes[1].visible, "hovering a member opens their box")
	_check(panel._stat_labels[1][0].text == "HP: 20/20", "box shows the member's HP, got %s" % panel._stat_labels[1][0].text)
	_check(panel._portraits[1].texture == null, "no portrait yet = empty frame, nothing made up")
	var face := ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8))
	party.members[1].portrait = face
	panel.refresh()
	_check(panel._portraits[1].texture == face, "a member's portrait shows in their box")
	_check(panel._stat_labels[1][1].text == "Lv 1  XP: 0/%d" % party.LEVEL_XP[1],
			"the box shows the level and the XP to the next one, got %s" % panel._stat_labels[1][1].text)
	_check(panel._stat_labels[1][4].text == "No picks yet", "and says so before anything is learned")
	var tops: Array[float] = []
	panel.card_top_changed.connect(func(top: float) -> void: tops.append(top))
	panel.close(false)  # settle the slide `open(1)` started, so positions can be read
	panel.open(1, false)
	var card: Control = panel._boxes[1]
	_check(card is NinePatchRect, "a card is a nine-patch, so it can grow without stretching its art")
	_check(card.size.y == panel.BIG_LEFT.size.y and card.position.y == panel.BIG_OPEN_Y,
			"a short picks list leaves the card at its drawn size and place")
	_check(tops.back() == panel.BIG_OPEN_Y, "and the menu is told the card's top is at its usual place")
	for child in panel.get_children():
		_check(not (child is Label and (child as Label).text.contains("Select a name")), "the pause screen has no selection hint above the cards")
	party.members[1].learned_abilities.append(load("res://combat/abilities/shield_bash.tres"))
	party.members[1].feats.append(load("res://combat/feats/shatter.tres"))
	panel.refresh()
	_check(panel._stat_labels[1][4].text == "Shield Bash, Shatter", "learned abilities and feats are listed, got %s" % panel._stat_labels[1][4].text)
	# A long picks list wraps, and the card grows upward to hold it, its bottom staying on the name strip
	for ability_id in ["hunters_mark", "bless", "brace", "fleet", "frost_nova", "hex", "regenerate", "ray_of_frost"]:
		party.members[1].learned_abilities.append(load("res://combat/abilities/%s.tres" % ability_id))
	panel.refresh()
	var picks: Label = panel._stat_labels[1][panel.PICKS_ROW]
	_check(picks.text.begins_with("Shield Bash, Hunter's Mark, Bless") and picks.text.ends_with(", Shatter"),
			"wrapping changes how the picks are drawn, not what they say, got %s" % picks.text)
	_check(card.size.y > panel.BIG_LEFT.size.y, "a long picks list makes the card taller")
	_check(card.position.y < panel.BIG_OPEN_Y and is_equal_approx(card.get_rect().end.y, panel.STRIP_Y),
			"the card grows upward, its bottom staying on the name strip")
	_check(panel.BIG_OPEN_Y - card.position.y <= panel.MAX_GROW_PX, "but never past the cap")
	_check(is_equal_approx(picks.size.y, picks.get_line_height() + (panel.BIG_OPEN_Y - card.position.y)),
			"the picks row is as tall as the lines it shows")
	_check(picks.get_visible_line_count() == mini(picks.get_line_count(), picks.max_lines_visible),
			"and draws every line it has room for, %d of %d" % [picks.get_visible_line_count(), picks.get_line_count()])
	_check(tops.back() == card.position.y, "and the menu is told where the card's top now is")
	_check(panel._boxes[0].size.y == panel.BIG_LEFT.size.y, "each member's card is sized for their own picks")
	panel.close(false)
	_check(tops.back() == panel.BIG_OPEN_Y, "closing tells the menu the card's top is back at its usual place")
	panel.open(1, false)
	panel.close(false)
	_check(panel.open_slot() == -1 and not panel._boxes[1].visible, "closing hides the box")
	panel.free()
	party.reset()


func _test_talk_ignored_outside_exploration() -> void:
	var runner := _tree.current_scene.get_node("DialogueRunner")
	gm.change_state(gm.State.COMBAT)
	runner.request_talk(&"rook")
	_check(gm.current_state == gm.State.COMBAT, "talk request ignored mid-fight")
	gm.change_state(gm.State.EXPLORATION)


## Queued lines play in order through the dialogue box: continue, a choice that queues more, then recruit.
func _test_dialogue_queue() -> void:
	party.reset()
	var runner := _tree.current_scene.get_node("DialogueRunner")
	var box: Control = _tree.current_scene.get_node("UI/DialogueBox")
	var lines: Array = []
	var on_line := func(line: Dictionary) -> void: lines.append(line)
	bus.dialogue_line.connect(on_line)
	var ran := []
	runner.talk_to(&"rook")
	runner.say("Rook", "Hi.")
	runner.run(func() -> void: ran.append(true))
	runner.ask("Rook", "Join?", [
		["Yes", runner.recruit],
		["Say that again", func() -> void: runner.say("Rook", "I said: join?")],
	])
	_check(runner.play(), "play starts a queued conversation")
	_check(gm.current_state == gm.State.DIALOGUE and box.visible, "playing opens the dialogue box")
	_check(lines.size() == 1 and lines[0]["text"] == "Hi." and lines[0]["choices"].is_empty(), "first line has no choices")
	_check(box._choice_labels[0].text == "Continue" and not box._choice_labels[1].visible, "a line with no choices shows Continue")
	box.confirm()
	_check(ran.size() == 1, "queued code runs between lines")
	var line: Dictionary = runner.current_line()
	_check(line["text"] == "Join?" and line["choices"].size() == 2, "Continue moves to the next queued line")
	_check(box._name.text == "Rook" and box._choice_labels[1].text == "Say that again", "the box shows the speaker and choices")
	box._select(1)
	box.confirm()
	_check(runner.current_line()["text"] == "I said: join?", "a choice can queue more lines")
	box.confirm()
	_check(gm.current_state == gm.State.EXPLORATION and not box.visible, "the talk ends when the queue runs out")
	_check(party.members.size() == 1, "nobody joins unless you pick recruit")

	bus.dialogue_line.disconnect(on_line)
	party.reset()


## How a dialogue file plays: its start section, choices, goto between sections and do-actions
## Runs on a fixture of its own, so rewriting a character's lines can't break it
func _test_dialogue_files() -> void:
	party.reset()
	var runner := _tree.current_scene.get_node("DialogueRunner")
	runner.talk_to(&"rook")
	_check(runner.queue_file(DIALOGUE_FIXTURE) and runner.play(), "a dialogue file queues its start section and plays")
	_check(runner.current_line()["speaker"] == "Rook" and runner.current_line()["text"] == "Fixture opening line.",
			"the start section's first line plays, spoken by the NPC")
	runner.advance()
	_check(runner.current_line()["choices"] == ["Join me", "Who are you?"], "choices come from the file")
	runner.choose(1)
	_check(runner.current_line()["text"] == "Fixture answer.", "goto jumps to another section")
	runner.advance()
	runner.choose(0)
	_check(runner.current_line()["text"] == "Fixture keeps talking.", "a choice can goto a section that keeps talking")
	runner.advance()
	_check(gm.current_state == gm.State.EXPLORATION and party.members.size() == 2, "do: recruit adds them, then the talk ends")

	runner.talk_to(&"mira")
	runner.queue_file(DIALOGUE_FIXTURE)
	runner.play()
	runner.advance()
	runner.choose(1)
	runner.advance()
	runner.choose(1)
	_check(gm.current_state == gm.State.EXPLORATION and party.members.size() == 2, "do: leave ends the talk without recruiting")

	var default_lines: Array = (load("res://dialogue/default.json") as JSON).data["start"]
	runner.request_talk(&"shaman")
	_check(runner.current_line()["text"] == String(default_lines[0]["say"]), "an NPC without a file uses dialogue/default.json")
	runner.choose_recruit()
	party.reset()


## Every character is one file in entities/characters/: name, portrait, class sheet.
func _test_character_definitions() -> void:
	for id in [&"hero", &"rook", &"mira", &"slime", &"boss"]:
		var character := CharacterDefinition.find(id)
		_check(character != null and character.id == id and character.stats != null and character.display_name != "",
				"entities/characters/%s.tres loads with a name and a class" % id)
	_check(CharacterDefinition.find(&"nobody") == null, "an unknown id has no definition")
	var rook := CharacterDefinition.find(&"rook").create_member()
	_check(rook.display_name == "Rook" and rook.hp == rook.max_hp and rook.portrait == CharacterDefinition.find(&"rook").portrait,
			"create_member builds a fresh unit with the character's portrait")
	party.reset()
	_check(party.members[0].id == &"hero" and party.members[0].stats == CharacterDefinition.find(&"hero").stats,
			"the starting party comes from hero.tres")


## Each state picks its track, a boss encounter gets the boss track, and pause / dialogue duck it.
func _test_music_follows_state() -> void:
	var audio := _tree.root.get_node("AudioManager")
	var states := {
		gm.State.MAIN_MENU: &"menu", gm.State.EXPLORATION: &"exploration", gm.State.DIALOGUE: &"exploration",
		gm.State.COMBAT: &"combat", gm.State.VICTORY: &"victory", gm.State.GAME_OVER: &"game_over",
	}
	audio._on_encounter_started({})
	for state in states:
		_check(audio.track_for_state(state) == states[state], "%s plays %s" % [gm.State.keys()[state], states[state]])
	for key in [&"menu", &"exploration", &"combat", &"boss", &"victory", &"game_over"]:
		_check(ResourceLoader.exists("res://audio/music/%s.ogg" % key), "audio/music/%s.ogg is in the project" % key)
	audio._on_encounter_started({"is_boss": true})
	_check(audio.track_for_state(gm.State.COMBAT) == &"boss", "a boss encounter plays the boss track")
	audio._on_encounter_started({"is_boss": false})
	_check(audio.track_for_state(gm.State.COMBAT) == &"combat", "a regular encounter plays the combat track")
	audio._on_state_changed(gm.State.PAUSE)
	_check(audio.current_level_db() < 0.0, "pause ducks the music")
	audio._on_state_changed(gm.State.DIALOGUE)
	_check(audio.current_level_db() < 0.0 and audio.current_track() == &"exploration", "dialogue keeps exploration, ducked")
	audio._on_state_changed(gm.State.EXPLORATION)
	_check(is_zero_approx(audio.current_level_db()), "exploring brings the music back up")
	audio._on_state_changed(gm.current_state)


## Every ability makes a sound, each sound the director can play has a file, and effects sit on their own bus.
func _test_sfx_cover_every_ability() -> void:
	var audio := _tree.root.get_node("AudioManager")
	var sfx_script: GDScript = _tree.root.get_node("SfxDirector").get_script()
	for key: StringName in sfx_script.all_keys():
		_check(audio.has_sfx(key), "audio/sfx/%s.wav is in the project" % key)
	var dir := DirAccess.open("res://combat/abilities")
	for file in dir.get_files():
		if not file.ends_with(".tres"):
			continue
		var ability := load("res://combat/abilities/" + file) as AbilityData
		if ability == null:
			continue
		var sounds: Array = sfx_script.sounds_for(ability)
		_check(not (sounds[0] as StringName).is_empty() or not (sounds[1] as StringName).is_empty(),
				"%s makes a sound" % ability.id)
		for key: StringName in sounds:
			_check(key.is_empty() or audio.has_sfx(key), "%s's %s sound has a file" % [ability.id, key])
	var sword := load("res://combat/abilities/sword.tres") as AbilityData
	_check(sfx_script.sounds_for(sword) == [&"swing", &"slash"], "Sword swings, then slashes on the hit")
	var cleave := load("res://combat/abilities/cleave.tres") as AbilityData
	_check(sfx_script.sounds_for(cleave) == [&"swing", &"slash"], "Cleave, aimed at a cell, still sounds like a blade")
	var sfx_bus := AudioServer.get_bus_index(audio.SFX_BUS)
	_check(sfx_bus > 0 and AudioServer.get_bus_send(sfx_bus) == &"Master", "an Sfx bus feeds Master")
	_check(audio.SFX_BUS in audio.VOLUME_BUSES, "the effects volume is saved with the others")


func _test_pause_mid_fight_resumes() -> void:
	bus.encounter_started.emit({})
	await _tree.create_timer(0.3).timeout
	gm.request_pause()
	var combat := _tree.current_scene.get_node("Combat")
	var fighters := combat.get_child_count()
	var hp_paused: int = party.members[0].hp
	await _tree.create_timer(0.6).timeout
	_check(fighters > 0 and combat.get_child_count() == fighters, "fighters survive pause")
	_check(party.members[0].hp == hp_paused, "no turns run while paused")
	gm.resume_from_pause()
	_check(gm.current_state == gm.State.COMBAT, "resume returns to combat")
	_check(await _wait_until_not_combat(), "fight finishes after resume (no soft-lock)")
	if gm.current_state == gm.State.GAME_OVER:
		_tree.current_scene.request_retry()
		await _wait_until_not_combat()
	party.heal_party_after_combat()


func _test_retry_refights_same_enemy() -> void:
	var hp_before: int = party.members[0].hp
	var dungeon: DungeonData = gm.current_dungeon
	bus.encounter_started.emit(_ogre())
	await _wait_until_not_combat()
	_check(gm.current_state == gm.State.GAME_OVER, "hero loses to ogre")
	_check(party.members[0].hp == 0 and party._snapshot[0].hp == hp_before, "the fight snapshots HP as it started, for retry")
	_tree.current_scene.request_retry()
	await _tree.process_frame
	var enemies: Array = _tree.current_scene.get_node("Combat")._enemies
	_check(enemies.size() == 1 and enemies[0].data.display_name == "Ogre", "retry re-fights the ogre")
	_check(gm.current_dungeon == dungeon, "retry keeps the current dungeon")


func _wait_until_not_combat() -> bool:
	for i in 200:
		if gm.current_state != gm.State.COMBAT:
			return true
		await _tree.create_timer(0.05).timeout
	return false


func _test_menus_follow_state() -> void:
	await _wait_until_not_combat()  # the retried ogre fight ends in GAME_OVER
	var menus := _tree.current_scene.get_node("UI/Menus")
	_check(menus.get_node("GameOverMenu").visible, "game over menu shows on GAME_OVER")
	_check(not menus.get_node("PauseMenu").visible, "pause menu hidden on GAME_OVER")
	var esc := InputEventAction.new()
	esc.action = &"pause"
	esc.pressed = true
	_tree.current_scene.get_node("InputController")._unhandled_input(esc)
	_check(gm.current_state == gm.State.GAME_OVER, "Esc does nothing on game over")


func _test_restart_game() -> void:
	party.members[0].hp = 3
	var old_dungeon: DungeonData = gm.current_dungeon
	var old_main := _tree.current_scene
	var restart := old_main.get_node("UI/Menus/GameOverMenu/VBox/Restart") as Button
	restart.pressed.emit()
	_check(gm.current_dungeon == null, "restart clears the old dungeon immediately")
	await _tree.process_frame
	await _tree.process_frame
	_check(_tree.current_scene != old_main and _tree.current_scene.name == "Main", "restart reloads main scene")
	_check(party.members.size() == 1 and party.members[0].hp == party.members[0].max_hp, "restart resets the party")
	var menus := _tree.current_scene.get_node("UI/Menus")
	_check(not menus.get_node("GameOverMenu").visible, "game over menu hidden after restart")
	await _check_main_menu_and_start()
	_check(old_dungeon != null and gm.current_dungeon != null and gm.current_dungeon != old_dungeon
		and gm.current_dungeon.seed_value != old_dungeon.seed_value,
		"restart loads a fresh dungeon with a different seed")
	# The reload built a fresh `Combat` on the scene's own defaults.
	_let_the_ai_play_the_party()


func _check_main_menu_and_start() -> void:
	var main := _tree.current_scene
	var panel := main.get_node("UI/Menus/MainMenu") as Control
	_check(gm.current_state == gm.State.MAIN_MENU and panel.visible, "main menu is active")
	_check(not main.get_node("World").visible and not main.get_node("Combat").visible,
		"world and combat are hidden at the main menu")
	var start := panel.get_node("Box/VBox/Start") as Button
	start.pressed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while gm.current_state == gm.State.MAIN_MENU and Time.get_ticks_msec() < deadline:
		await _tree.process_frame
	_check(gm.current_state == gm.State.EXPLORATION and not panel.visible,
		"Start hides the main menu and enters exploration")
	_check(main.get_node("World").visible, "world is visible after Start")


func _test_player_turn_api() -> void:
	var combat := _tree.current_scene.get_node("Combat")
	combat.auto_play_party = false
	bus.encounter_started.emit({"enemies": [{"id": &"dummy", "name": "Dummy", "stats": _stats(999)}]})
	for i in 100:
		if combat.current_actor != null and combat.current_actor.is_player_side:
			break
		await _tree.create_timer(0.05).timeout
	var hero: Character = combat.current_actor
	_check(hero != null and hero.is_player_side, "combat waits on the player's turn")
	if hero == null:
		return
	var dummy: Character = combat._enemies[0]
	var start := hero.cell
	# Use a two-step approach along the party's row, clear of the cover pillar.
	var attack_cell := start + Vector2i(2, 0)
	dummy.cell = attack_cell + Vector2i.RIGHT
	_check(not combat.use_ability(SWORD, dummy), "out-of-range attack refused")
	_check(combat.turn_status(hero) == combat.TurnStatus.IN_PROGRESS, "the acting fighter shows in progress")
	_check(combat.turn_order().has(hero) and combat.turn_order().has(dummy), "turn order lists both fighters")
	var walkable_targets: Array[Character] = combat.approach_targets_for(SWORD)
	_check(combat.why_not(SWORD) == "" and combat.targets_for(SWORD).is_empty()
			and walkable_targets.size() == 1 and walkable_targets[0] == dummy,
			"sword stays usable while the enemy is a walk away, got '%s'" % combat.why_not(SWORD))
	var reach: Dictionary = combat.reachable_cells()
	_check(reach.has(attack_cell) and not reach.has(start) and not reach.has(dummy.cell),
			"move range covers open cells but not your own or the enemy's")
	_check(combat.move_current(start + Vector2i(1, 0)) and combat.can_undo_move(), "a move can be undone")
	_check(combat.undo_move() and hero.cell == start and hero.moves_left == hero.data.move_range,
			"undo puts you back and refunds the steps")
	_check(combat.move_current(attack_cell) and hero.moves_left == hero.data.move_range - 2,
			"spend two steps to move next to the enemy")
	_check(combat.targets_for(SWORD).size() == 1 and combat.targets_for(SWORD)[0] == dummy, "sword targets the adjacent enemy")
	var hp_before := dummy.data.hp
	_check(combat.use_ability(SWORD, dummy) and dummy.data.hp < hp_before, "attack after moving")
	_check(not combat.use_ability(SWORD, dummy), "second attack refused")
	_check(not combat.can_undo_move(), "moves before an attack are locked in")
	_check(combat.why_not(SWORD) == "No action left", "sword greyed out after attacking")
	var potion_targets: Array = combat.targets_for(POTION)
	_check(combat.why_not(POTION) == "" and potion_targets.size() == 1 and potion_targets[0] == hero,
			"potion still usable on yourself as the bonus action")
	await _tree.create_timer(0.5).timeout
	_check(combat.current_actor == hero, "turn holds until end_turn")
	combat.end_turn()
	await _tree.create_timer(0.1).timeout
	_check(combat.current_actor != hero, "end_turn passes the turn")
	_check(combat.turn_status(hero) != combat.TurnStatus.IN_PROGRESS, "a finished turn no longer shows in progress")
	gm.change_state(gm.State.EXPLORATION)
	await _tree.process_frame
	var left := combat.get_children().filter(func(child: Node) -> bool: return child is Character)
	_check(not combat._running and left.is_empty(), "leaving combat mid-fight stops the battle and frees its fighters")
	combat.auto_play_party = true


## An armed melee attack on an enemy a walk away walks up and swings, in one call
func _test_walk_into_melee_range() -> void:
	var combat := _tree.current_scene.get_node("Combat")
	combat.auto_play_party = false
	bus.encounter_started.emit({"enemies": [{"id": &"dummy", "name": "Dummy", "stats": _stats(999)}]})
	for i in 100:
		if combat.current_actor != null and combat.current_actor.is_player_side:
			break
		await _tree.create_timer(0.05).timeout
	var hero: Character = combat.current_actor
	_check(hero != null and hero.is_player_side, "walk-in: combat waits on the player's turn")
	if hero == null:
		return
	var dummy: Character = combat._enemies[0]
	var start := hero.cell
	# Along the party's row, clear of the cover pillar, as in _test_player_turn_api
	var attack_cell := start + Vector2i(2, 0)
	dummy.cell = attack_cell + Vector2i.RIGHT
	var hp_before := dummy.data.hp
	var short_shot := AbilityData.new()
	short_shot.max_range = 2
	_check(not combat.walk_and_use(short_shot, dummy) and hero.cell == start and hero.has_action,
			"walk-in: a ranged ability out of range still refuses, with nothing moved or spent")
	var moves := hero.moves_left
	hero.moves_left = 1
	_check(combat.approach_cell(SWORD, dummy) == null and not combat.walk_and_use(SWORD, dummy)
			and hero.cell == start and hero.has_action and hero.moves_left == 1,
			"walk-in: an enemy beyond walking range refuses, with nothing moved or spent")
	hero.moves_left = moves
	_check(combat.approach_cell(SWORD, dummy) == attack_cell,
			"walk-in: the attack is made from the cell with the fewest steps")
	_check(combat.walk_and_use(SWORD, dummy) and hero.cell == attack_cell
			and hero.moves_left == moves - 2 and not hero.has_action and dummy.data.hp < hp_before,
			"walk-in: a melee attack a walk away moves next to the enemy and lands")
	combat.end_turn()
	gm.change_state(gm.State.EXPLORATION)
	await _tree.process_frame
	combat.auto_play_party = true


## A full move that leaves nothing usable ends the turn, even with the action unspent
func _test_turn_ends_when_nothing_is_left() -> void:
	var combat := _tree.current_scene.get_node("Combat")
	combat.auto_play_party = false
	bus.encounter_started.emit({"enemies": [{"id": &"dummy", "name": "Dummy", "stats": _stats(999)}]})
	for i in 100:
		if combat.current_actor != null and combat.current_actor.is_player_side:
			break
		await _tree.create_timer(0.05).timeout
	var hero: Character = combat.current_actor
	_check(hero != null and hero.is_player_side, "stuck turn: combat waits on the player's turn")
	if hero == null:
		return
	var dummy: Character = combat._enemies[0]
	var start := hero.cell
	# Far enough that no walk this turn brings the Sword into reach
	dummy.cell = start + Vector2i(hero.data.move_range + 4, 0)
	var reach: Dictionary = combat.reachable_cells()
	var step: Vector2i = reach.keys()[0]
	hero.moves_left = reach[step]
	_check(combat.move_current(step) and hero.moves_left == 0 and hero.has_action
			and combat.has_manual_turn() and combat.why_not(POTION) == "",
			"stuck turn: a usable potion keeps the turn open after a full move")
	combat.undo_move()
	hero.has_bonus_action = false
	hero.moves_left = reach[step]
	_check(combat.targets_for(SWORD).is_empty() and combat.approach_targets_for(SWORD).is_empty(),
			"stuck turn: the Sword has nobody in reach, walking included")
	var next_turns: Array[Character] = []
	var record := func(actor: Character) -> void: next_turns.append(actor)
	bus.turn_started.connect(record)
	_check(combat.move_current(step) and hero.moves_left == 0 and hero.has_action,
			"stuck turn: the last step is taken with the action still unspent")
	_check(not combat.has_manual_turn(),
			"stuck turn: with nothing in reach and no bonus action, the turn ends without End Turn")
	for i in 100:
		if next_turns.any(func(actor: Character) -> bool: return actor != hero):
			break
		await _tree.create_timer(0.05).timeout
	bus.turn_started.disconnect(record)
	_check(next_turns.size() >= 1 and next_turns[0] != hero, "stuck turn: the next fighter's turn starts on its own")
	gm.change_state(gm.State.EXPLORATION)
	await _tree.process_frame
	combat.auto_play_party = true


## A fight walled off in a one-wide corridor still ends, whether an NPC or a wall stands between the two sides
func _test_walled_off_fights_end() -> void:
	var combat := _tree.current_scene.get_node("Combat")
	var world_grid: GridModel = pathfinder.get_grid()
	party.reset()
	combat.pace_to_animations = false
	combat.auto_play_party = true
	if gm.current_state != gm.State.EXPLORATION:
		gm.change_state(gm.State.EXPLORATION)
	var ended: Array[bool] = []
	var on_end := func(won: bool) -> void: ended.append(won)
	bus.combat_ended.connect(on_end)
	var freed_rounds: Array[int] = []
	var on_round := func(round_num: int) -> void:
		if combat.blocked_cells.is_empty() and freed_rounds.is_empty():
			freed_rounds.append(round_num)
	combat.round_started.connect(on_round)

	pathfinder.set_grid(GridModel.new(Rect2i(0, 0, 9, 1)))
	bus.encounter_started.emit({
		"in_place": true,
		"party_cells": [Vector2i(0, 0)],
		"blocked_cells": [Vector2i(4, 0)],
		"enemies": [{"id": &"past_the_npc", "name": "Past the NPC", "stats": _stats(8), "cell": Vector2i(8, 0), "xp": 0}],
	})
	await _until_ended(ended)
	_check(not freed_rounds.is_empty() and freed_rounds[0] <= 3,
			"walled off: an NPC in the only corridor stops blocking once a round changes nothing")
	_check(ended == [true], "walled off: the fight then plays out past the NPC's cell and is won")

	var walled := GridModel.new(Rect2i(0, 0, 9, 1))
	walled.set_terrain(Vector2i(4, 0), TileType.Id.WALL)
	pathfinder.set_grid(walled)
	if gm.current_state != gm.State.EXPLORATION:
		gm.change_state(gm.State.EXPLORATION)
	party.reset()
	ended.clear()
	bus.encounter_started.emit({
		"in_place": true,
		"party_cells": [Vector2i(0, 0)],
		"enemies": [{"id": &"behind_a_wall", "name": "Behind a Wall", "stats": _stats(8), "cell": Vector2i(8, 0)}],
	})
	await _until_ended(ended)
	_check(ended == [true] and combat.round_number <= 4,
			"walled off: with a wall between them, an ordinary fight ends as won after two rounds that change nothing")
	_check(party.members[0].xp == 0, "walled off: the enemy nobody reached gives no XP")

	bus.combat_ended.disconnect(on_end)
	combat.round_started.disconnect(on_round)
	pathfinder.set_grid(world_grid)
	if gm.current_state != gm.State.EXPLORATION:
		gm.change_state(gm.State.EXPLORATION)
	combat.pace_to_animations = true
	await _tree.process_frame


## Waits up to 20 s for a fight to end, so a deadlock fails the check instead of hanging the suite
func _until_ended(ended: Array[bool]) -> void:
	for i in 400:
		if not ended.is_empty():
			return
		await _tree.create_timer(0.05).timeout


## Endless mode end to end, on a fresh title screen: the button, the run it starts, floors that grow, bosses and
## recruits, XP past level 4, recruits joining at the party's level, a boss win that doesn't end the run, and the
## game over panel. Last in the suite, since it leaves an endless floor loaded
func _test_endless_mode() -> void:
	gm.restart_game()
	await _tree.process_frame
	await _tree.process_frame
	_let_the_ai_play_the_party()
	var main := _tree.current_scene
	var menus := main.get_node("UI/Menus")
	var box := menus.get_node("MainMenu/Box/VBox")
	_check(not gm.is_endless() and gm.endless_depth() == 0, "story mode has no endless run")
	_check(party.xp_to_reach(4) == party.LEVEL_XP[3] and party.xp_to_reach(5) == -1 and party.xp_for_next_level(4) == -1,
			"story mode still stops at level 4")
	_check(party.members[0].strength == 3 and party.members[0].max_hp == 24, "story mode's hero keeps the story sheet")
	var story_hero: PartyMemberData = party.members[0]
	story_hero.xp = party.LEVEL_XP[1]
	party.award_xp(1)
	_check(story_hero.level == 2 and story_hero.bonus_hp == 0 and story_hero.max_hp == 24, "story level-ups add no HP")
	story_hero.level = 1
	story_hero.xp = 0
	story_hero.picks_owed = 0
	var endless_button := box.get_node("Endless") as Button
	_check(box.get_node("Start").get_index() + 1 == endless_button.get_index()
			and endless_button.get_index() + 1 == box.get_node("Settings").get_index(), "Endless sits under Start")
	_check(menus.get_node("GameOverMenu/VBox/Depth").visible == false, "the game over panel shows no floor in story mode")

	endless_button.pressed.emit()
	var deadline := Time.get_ticks_msec() + 15000
	while gm.current_state == gm.State.MAIN_MENU and Time.get_ticks_msec() < deadline:
		await _tree.process_frame
	await _tree.process_frame
	var world := main.get_node("World")
	var loader := world.get_node("DungeonLoader") as DungeonLoader
	var entities := world.get_node("WorldEntities")
	var config: EndlessConfig = gm.endless.config
	_check(gm.current_state == gm.State.EXPLORATION and gm.is_endless() and gm.endless_depth() == 1,
			"the Endless button starts an endless run on floor 1")
	var hero: PartyMemberData = party.members[0]
	_check(hero.stats.pool_source != null and hero.strength == 1 and hero.dexterity == 0 and hero.intelligence == 0
			and hero.max_hp == 20, "the hero starts on the endless sheet: +1 STR and nothing else")
	var first: DungeonData = gm.current_dungeon
	_check(first.depth == 1 and first.exit_cell.x >= 0 and first.boss_encounter.is_empty() and first.walkable_cells.size() < 400,
			"floor 1 is a small floor with an exit and no boss (%d cells)" % first.walkable_cells.size())
	_check(not entities.hostiles().is_empty(), "and has fights on it")
	_check(entities.hostiles().all(func(r: Dictionary) -> bool: return r["spec"].enemies.all(
			func(e: Dictionary) -> bool: return not e.has("level"))), "level 1 enemies carry no level mark")

	# Floors: the exit leads on, the map grows, and the first boss floor brings a boss, company later
	gm.endless.recruit_floors.assign({&"rook": 3, &"mira": 1, &"vella": 99})
	var sizes: Array[int] = []
	for depth in [2, 3, 4]:
		entities._request_next_floor()
		await _wait_for_floor_generation(loader)
		sizes.append(loader.map_width)
		_check(gm.endless_depth() == depth and (gm.current_dungeon as DungeonData).depth == depth,
				"taking the exit reaches floor %d" % depth)
		_check(loader.map_width == config.map_size(depth), "floor %d's map is %d wide" % [depth, config.map_size(depth)])
	_check(sizes[2] >= sizes[0], "floors don't shrink")
	# Boss floors: from floor 5 each floor rolls 0 to its cap, each boss its own marker on top of the ordinary fights
	_check(not entities.hostiles().any(func(r: Dictionary) -> bool: return r["is_boss"]), "floor 4 can't hold a boss")
	var saw_company := false
	for depth in range(11, 19):
		await _generate_endless_floor(loader, depth)
		var boss_floor: DungeonData = gm.current_dungeon
		var rolled := config.boss_count(depth, boss_floor.seed_value)
		var boss_records: Array = entities.hostiles().filter(func(r: Dictionary) -> bool: return r["is_boss"])
		_check(rolled <= config.max_boss_count(depth) and boss_records.size() == rolled,
				"floor %d rolled %d bosses and has %d boss markers" % [depth, rolled, boss_records.size()])
		var cells := {}
		for record: Dictionary in boss_records:
			cells[record["cell"]] = true
		var alone: bool = boss_records.all(func(r: Dictionary) -> bool: return r["spec"].enemies.size() == 1 and not boss_floor.encounter_cells.has(r["cell"]))
		_check(cells.size() == boss_records.size() and alone,
				"floor %d's bosses each stand alone, apart from the ordinary fights" % depth)
		_check(boss_floor.exit_cell.x >= 0, "floor %d keeps its exit" % depth)
		if rolled >= 2:
			saw_company = true
			break
	_check(saw_company, "a floor past 10 can hold more than one boss")
	await _generate_endless_floor(loader, 6)
	_check((gm.current_dungeon as DungeonData).depth == 6, "floor 6 generates")
	_check(not entities.hostiles().is_empty() and entities.hostiles().all(func(r: Dictionary) -> bool: return r["spec"].enemies.all(
			func(e: Dictionary) -> bool: return e.get("level", 1) == config.enemy_level(6) and config.enemy_level(6) == 2)),
			"floor 6's enemies are marked level 2")

	# Who is on a floor: recruits whose floor has come, until they join or lose
	var ids := func(d: DungeonData) -> Array: return d.npc_spawns.map(func(s: Dictionary) -> StringName: return s["id"])
	await _generate_endless_floor(loader, 1)
	_check(ids.call(gm.current_dungeon) == [&"mira"], "floor 1 holds only the recruit whose floor it is, got %s" % [ids.call(gm.current_dungeon)])
	await _generate_endless_floor(loader, 3)
	var third: Array = ids.call(gm.current_dungeon)
	third.sort()
	_check(third == [&"mira", &"rook"], "floor 3 adds the next, got %s" % [third])
	gm.endless.defeated[&"mira"] = true
	await _generate_endless_floor(loader, 4)
	_check(ids.call(gm.current_dungeon) == [&"rook"], "a recruit who was beaten doesn't come back, got %s" % [ids.call(gm.current_dungeon)])
	gm.endless.defeated.clear()
	_check(entities._npcs.values().all(func(b: ExplorationCharacter) -> bool: return gm.endless.recruitable_at(4).has(b.get_meta(&"npc_id"))),
			"and only those are on the map")

	# XP past level 4, and a recruit joining at the party's level
	_check(party.xp_to_reach(2) == config.level_xp[1] and party.xp_to_reach(2) < party.LEVEL_XP[1],
			"endless levels need less XP than story's")
	_check(party.xp_to_reach(5) == config.level_xp[4] and party.xp_to_reach(6) == config.level_xp[4] + config.xp_step_start
			and party.xp_to_reach(7) == party.xp_to_reach(6) + config.xp_step_start + config.xp_step_growth
			and party.xp_for_next_level(4) == party.xp_to_reach(5), "and go on past the table, each level costing more")
	_check(hero.bonus_hp == 0 and hero.max_hp == 20, "the hero starts at level 1 with no level HP yet")
	hero.xp = party.xp_to_reach(3)
	party.award_xp(1)
	_check(hero.level == 3 and hero.picks_owed == 2, "the hero reaches level 3")
	_check(hero.bonus_hp == 2 * config.hp_per_level and hero.max_hp == 20 + hero.bonus_hp and hero.hp == hero.max_hp,
			"two level-ups added %d max HP each, which arrived full (%d bonus)" % [config.hp_per_level, hero.bonus_hp])
	var mira := CharacterDefinition.find(&"mira").create_member(true)
	party.add_member(mira)
	_check(mira.level == 3 and mira.picks_owed == 2 and mira.xp == party.xp_to_reach(3) and mira.intelligence == 1,
			"a recruit joins at the party's level on the endless sheet, owing a pick for each level it skipped")
	_check(mira.bonus_hp == 2 * config.hp_per_level and mira.hp == mira.max_hp,
			"and gains level HP for the levels they skipped (%d bonus)" % mira.bonus_hp)
	var config_copy := config.duplicate() as EndlessConfig
	config_copy.recruit_level_lag = 1
	gm.endless.config = config_copy
	var rook := CharacterDefinition.find(&"rook").create_member(true)
	party.add_member(rook)
	_check(rook.level == 2 and rook.picks_owed == 1, "or a level below, with the lag set")
	gm.endless.config = config
	# Synchronous and reset, so the level-up picker's deferred check finds nothing owed
	party.reset(true)
	for member in party.members:
		member.picks_owed = 0

	# A level mark on an enemy's entry teaches it abilities when the fight spawns it, and a joiner is made the same way
	var combat := main.get_node("Combat")
	_test_endless_killing_blows(combat, config)
	_test_level_hp(config)
	_test_stat_passives(config)
	_test_revive()
	var marked: PartyMemberData = combat._member_from_spec(
			{"id": &"slime_1", "character": EncounterData.SLIME_CHARACTER, "level": 4})
	var unmarked: PartyMemberData = combat._member_from_spec({"id": &"slime_1", "character": EncounterData.SLIME_CHARACTER})
	_check(marked.abilities.size() == 3 and marked.feats.size() == 1 and unmarked.abilities.size() == 1
			and unmarked.learned_abilities.is_empty() and unmarked.feats.is_empty(),
			"a level 4 slime has its own attack, two it learned and a stat feat, an unmarked one only its own")
	_check(marked.stats == unmarked.stats and marked.id == &"slime_1", "on the same shared sheet")

	# A boss win goes on to the next floor, with the XP it was worth
	bus.encounter_started.emit({"id": &"endless_boss", "is_boss": true,
			"enemies": [{"id": &"dummy", "name": "Dummy", "stats": _stats(1), "xp": 6}]})
	await _wait_until_not_combat()
	_check(gm.current_state == gm.State.EXPLORATION and gm.is_endless(), "beating an endless boss doesn't end the run (%s)" % gm.current_state)
	var expected_xp := 6 + ceili(6 * config.kill_bonus_share)
	_check(party.members[0].xp == expected_xp, "its XP goes to the party, with the killing blow's bonus on top: wanted %d, got %d" % [expected_xp, party.members[0].xp])

	await _test_revive_in_a_fight(combat)

	# An endless run only ends in a loss, and the panel says how far it got
	gm.endless.depth = 7
	(menus as Control).call(&"_show_for", gm.State.GAME_OVER)
	var depth_label := menus.get_node("GameOverMenu/VBox/Depth") as Label
	_check(depth_label.visible and depth_label.text == "Reached floor 7", "the game over panel shows the floor reached, got '%s'" % depth_label.text)
	(menus as Control).call(&"_show_for", gm.current_state)

	gm.restart_game()
	await _tree.process_frame
	await _tree.process_frame
	_check(not gm.is_endless() and party.members[0].strength == 3, "restarting goes back to story mode on the story sheets")
	_let_the_ai_play_the_party()


## An ability that knocks an enemy out sends a killing blow, and in endless mode the one who landed it earns a share of
## the victim's XP on top of the party's split
func _test_endless_killing_blows(combat: Node, config: EndlessConfig) -> void:
	var killer := _fighter("Killer", Vector2i(0, 0))
	var victim := _fighter("Victim", Vector2i(0, 1), 1)
	var tank := _fighter("Tank", Vector2i(1, 0), 500)
	for foe in [victim, tank]:
		foe.is_player_side = false
	var kills: Array = []
	var on_kill := func(by: Node, slain: Node) -> void: kills.append([by, slain])
	bus.killing_blow.connect(on_kill)
	killer.start_turn()
	AbilityCommandScript.new(killer, tank, SWORD).execute()
	_check(kills.is_empty(), "a hit that leaves its target standing is no killing blow")
	killer.start_turn()
	AbilityCommandScript.new(killer, victim, SWORD).execute()
	_check(kills.size() == 1 and kills[0][0] == killer and kills[0][1] == victim, "a lethal ability sends one")
	bus.killing_blow.disconnect(on_kill)

	combat._kill_bonus.clear()
	combat._on_killing_blow(killer, victim)
	var share := ceili(victim.data.stats.xp_value * config.kill_bonus_share)
	_check(combat._kill_bonus.get(killer.data.id, 0) == share and share > 0, "the killer earns a share of the victim's XP (%d)" % share)
	combat._on_killing_blow(killer, victim)
	_check(combat._kill_bonus.get(killer.data.id, 0) == 2 * share, "and kills add up")
	combat._on_killing_blow(victim, killer)
	_check(combat._kill_bonus.size() == 1, "an enemy's kill earns nothing")
	combat._kill_bonus.clear()
	killer.free()
	victim.free()
	tank.free()

	var rook := CharacterDefinition.find(&"rook").create_member(true)
	party.add_member(rook)
	var hero_xp: int = party.members[0].xp
	party.award_xp(10, {rook.id: 5})
	_check(party.members[0].xp == hero_xp + 5 and rook.xp == 10, "a bonus goes to the one who earned it, over the split")
	party.reset(true)


## Each level-up in endless mode adds a flat hp_per_level to max HP, which arrives full
func _test_level_hp(config: EndlessConfig) -> void:
	var mage := CharacterDefinition.find(&"vella").create_member(true)
	var before := mage.max_hp
	party._gain_level_hp(mage)
	_check(mage.bonus_hp == config.hp_per_level and mage.max_hp == before + config.hp_per_level and mage.hp == mage.max_hp,
			"a level-up adds %d max HP, which arrives full" % config.hp_per_level)
	var copy := mage.duplicate_data()
	_check(copy.bonus_hp == mage.bonus_hp and copy.max_hp == mage.max_hp, "a battle snapshot keeps it")
	mage.hp = 0
	party._gain_level_hp(mage)
	_check(mage.hp == 0 and mage.bonus_hp == 2 * config.hp_per_level, "a downed member gains max HP without standing back up")


## Endless mode's stat passives: every armor_per_dexterity points of DEX add 1 armor, and every intelligence_per_damage
## points of INT add 1 to each damaging hit, never to a heal. Story mode has neither
func _test_stat_passives(config: EndlessConfig) -> void:
	# Fixed steps, so retuning the config doesn't break the arithmetic below
	var fixed := config.duplicate() as EndlessConfig
	fixed.armor_per_dexterity = 2
	fixed.intelligence_per_damage = 3
	gm.endless.config = fixed

	var probe := _fighter("Probe", Vector2i(0, 0), 100)
	var armor_at := {}
	for dex in [0, 1, 2, 3, 4]:
		probe.data.stats.dexterity = dex
		armor_at[dex] = probe.data.passive_armor()
	_check(armor_at == {0: 0, 1: 0, 2: 1, 3: 1, 4: 2}, "1 armor for every 2 DEX, got %s" % [armor_at])
	probe.data.stats.dexterity = 4
	_check(probe.data.armor == 2 and probe.damage_from(20) == probe.data.stats.damage_taken(20, 2) and probe.damage_from(20) < 20,
			"that armor is added to the sheet's and shrinks hits")
	probe.data.stats.dexterity = 1
	_check(probe.data.armor == 0 and probe.damage_from(20) == 20, "1 DEX isn't a point of armor yet")
	var plus_dex: Feat = load("res://combat/feats/plus_dexterity.tres")
	probe.data.feats.append(plus_dex)
	_check(probe.data.armor == 1, "but a Plus Dexterity feat takes it there")

	var bonus_at := {}
	for intelligence in [-3, -2, 0, 2, 3, 5, 6]:
		probe.data.stats.intelligence = intelligence
		bonus_at[intelligence] = probe.data.damage_bonus()
	_check(bonus_at == {-3: -1, -2: 0, 0: 0, 2: 0, 3: 1, 5: 1, 6: 2}, "1 damage for every 3 INT, got %s" % [bonus_at])

	probe.data.stats.intelligence = 3
	var span: String = TooltipText._amount(SWORD, probe.data)
	_check(span.contains("+1 INT bonus") and span.contains("(5-15)"), "the tooltip's damage span includes the INT bonus, got %s" % span)
	_check(not TooltipText._amount(POTION, probe.data).contains("INT bonus"), "and a heal's span doesn't")

	var run: EndlessRun = gm.endless
	gm.endless = null
	probe.data.stats.dexterity = 6
	probe.data.stats.intelligence = 6
	_check(probe.data.passive_armor() == 0 and probe.data.armor == 0 and probe.data.damage_bonus() == 0, "story mode has neither passive")
	gm.endless = run
	probe.free()

	# The same seeded sword swing and potion from an attacker with 0 INT and one with 3
	var dealt := []
	var healed := []
	for intelligence in [0, 3]:
		var attacker := _fighter("Attacker", Vector2i(0, 0))
		var target := _fighter("Target", Vector2i(0, 1), 100)
		attacker.data.stats.intelligence = intelligence
		attacker.start_turn()
		var swing = AbilityCommandScript.new(attacker, target, SWORD)
		swing.rng.seed = 179
		swing.execute()
		dealt.append(100 - target.data.hp)
		attacker.data.hp = 1
		attacker.start_turn()
		var drink = AbilityCommandScript.new(attacker, attacker, POTION)
		drink.rng.seed = 179
		drink.execute()
		healed.append(attacker.data.hp - 1)
		attacker.free()
		target.free()
	_check(dealt[0] > 0 and dealt[1] == dealt[0] + 1, "an INT 3 attacker's hit lands 1 harder, got %s" % [dealt])
	_check(healed[0] > 0 and healed[1] == healed[0], "but its heal doesn't, got %s" % [healed])
	gm.endless.config = config


## Revive brings a downed ally back on their feet, and nothing else can target one
func _test_revive() -> void:
	var revive: AbilityData = load("res://combat/abilities/revive.tres")
	var healer := _fighter("Healer", Vector2i(0, 0))
	var fallen := _fighter("Fallen", Vector2i(1, 0))
	var standing := _fighter("Standing", Vector2i(2, 0))
	var burn := _status(&"burning", 3)
	burn.hp_per_turn = -2
	fallen.apply_status(burn)
	fallen.apply_damage(fallen.data.hp)
	healer.start_turn()
	_check(fallen.is_knocked_out() and revive.revives, "the ally is down")
	_check(not AbilityCommandScript.new(healer, standing, revive).can_execute(), "Revive can't target a standing ally")
	_check(not AbilityCommandScript.new(healer, fallen, SWORD).can_execute(), "and an ordinary ability can't target a downed one")
	_check(AbilityCommandScript.new(healer, fallen, revive).can_execute(), "but Revive can")
	AbilityCommandScript.new(healer, fallen, revive).execute()
	_check(not fallen.is_knocked_out() and fallen.data.hp >= 1 and fallen.data.hp <= 6, "it brings them back on 1d6 HP (%d)" % fallen.data.hp)
	_check(fallen.status_effects.is_empty(), "without what was still burning them")
	_check(not healer.has_action, "and costs the healer's action")
	_check(not LevelUpDraft.offers(PartyMemberData.new(&"probe", "Probe", load("res://entities/stats/healer.tres")),
			RandomNumberGenerator.new(), 100).any(func(u: Unlockable) -> bool: return u.ability == revive),
			"a healer isn't offered Revive until level 4")
	healer.free()
	fallen.free()
	standing.free()


## In a fight, a healer's Revive has a target only once an ally is down
func _test_revive_in_a_fight(combat: Node) -> void:
	var revive: AbilityData = load("res://combat/abilities/revive.tres")
	var mira := CharacterDefinition.find(&"mira").create_member(true)
	mira.learned_abilities.append(revive)
	mira.learned_uses[revive] = 1
	mira.uses_left[revive] = 1
	party.add_member(mira)
	combat.auto_play_party = false
	bus.encounter_started.emit({"enemies": [{"id": &"dummy", "name": "Dummy", "stats": _stats(999)}]})
	for i in 100:
		if combat.current_actor != null and combat.current_actor.is_player_side:
			break
		await _tree.create_timer(0.05).timeout
	var hero_fighter: Character = null
	var healer_fighter: Character = null
	for fighter: Character in combat._party:
		if fighter.data.id == &"mira":
			healer_fighter = fighter
		else:
			hero_fighter = fighter
	_check(hero_fighter != null and healer_fighter != null, "both party fighters are in the fight")
	if hero_fighter != null and healer_fighter != null:
		combat.current_actor = healer_fighter
		healer_fighter.start_turn()
		_check(combat.targets_for(revive).is_empty() and combat.why_not(revive) == "No downed ally in range",
				"with nobody down, Revive says so")
		hero_fighter.apply_damage(hero_fighter.data.hp)
		var targets: Array[Character] = combat.targets_for(revive)
		_check(targets.size() == 1 and targets[0] == hero_fighter and combat.why_not(revive) == "",
				"with the hero down, he is Revive's only target")
	gm.change_state(gm.State.EXPLORATION)
	await _tree.process_frame
	combat.auto_play_party = true
	party.reset(true)


## The loader builds an endless floor, as the exit would ask for it, and hands it over once the world is ready
func _generate_endless_floor(loader: DungeonLoader, depth: int) -> void:
	_check(loader.generate_endless_floor(depth), "the loader takes a request for floor %d" % depth)
	await _wait_for_floor_generation(loader)


func _wait_for_floor_generation(loader: DungeonLoader) -> void:
	for i in 400:
		if not loader.is_generating:
			break
		await _tree.process_frame
	await _tree.process_frame
	await _tree.process_frame


## A share of XP levels a member up and owes a pick, a late recruit catches up, and a retry's snapshot carries all of it
## Synchronous and reset at the end, so the level-up picker's deferred check finds nothing owed
func _test_xp_and_level_ups() -> void:
	party.reset()
	party.add_member(PartyMemberData.new(&"rook", "Rook", _stats()))
	var hero: PartyMemberData = party.members[0]
	party.award_xp(2 * party.LEVEL_XP[1])
	_check(hero.xp == party.LEVEL_XP[1] and hero.level == 2 and hero.picks_owed == 1,
			"XP is split between members, and reaching the threshold levels up and owes a pick")
	party.add_member(PartyMemberData.new(&"late", "Late", _stats()))
	var late: PartyMemberData = party.members[2]
	_check(late.xp == floori(party.LEVEL_XP[1] * party.RECRUIT_XP_SHARE) and late.level == 1 and late.picks_owed == 0,
			"a recruit joins with only a quarter of the party's lowest XP")
	for member in party.members:
		member.xp = 4 * party.LEVEL_XP[1]
	party.add_member(PartyMemberData.new(&"later", "Later", _stats()))
	var later: PartyMemberData = party.members[3]
	_check(later.xp == party.LEVEL_XP[1] and later.level == 2 and later.picks_owed == 1,
			"and owes a pick for any level that quarter reaches")
	party.members.resize(2)
	party.take_snapshot()
	hero.xp += 100
	hero.level = 4
	party.restore_snapshot()
	_check(party.members[0].level == 2 and party.members[0].picks_owed == 1,
			"a retry restores the level and the owed pick")
	party.reset()


## The same run, member and pick offer the same cards, a taken ability joins the loadout with its uses,
## and a feat pick in a pool with no feats offers abilities instead of nothing
func _test_level_up_offers() -> void:
	var stats := _stats()
	for i in 5:
		var unlock := Unlockable.new()
		unlock.ability = AbilityData.new()
		unlock.ability.id = StringName("skill_%d" % i)
		unlock.uses = 2
		stats.pool.append(unlock)
	var member := PartyMemberData.new(&"probe", "Probe", stats)
	member.level = 3
	member.picks_owed = 2
	var first := LevelUpDraft.offers(member, LevelUpDraft.rng_for(member))
	var again := LevelUpDraft.offers(member, LevelUpDraft.rng_for(member))
	_check(first.size() == 3 and first == again, "the same run, member and pick offer the same three cards")
	var learned := first[0].ability
	LevelUpDraft.take(member, first[0])
	_check(member.abilities.has(learned) and member.picks_owed == 1, "a taken ability joins the loadout")
	_check(member.max_uses(learned) == 2 and member.uses_left[learned] == 2, "and brings its uses per dungeon")
	member.spend_use(learned)
	member.refill_uses()
	_check(member.uses_left[learned] == 2, "which a new dungeon refills")
	var feat_pick := LevelUpDraft.offers(member, LevelUpDraft.rng_for(member))
	_check(feat_pick.size() == 3 and not feat_pick.any(func(u: Unlockable) -> bool: return u.ability == learned),
			"the level-3 pick offers abilities while the pool has no feats, never one already taken")
	_check(stats.abilities.size() == 2, "learning never changes the shared class sheet")


## Cards are only offered once they can be: min_level, `requires` (all of them), `requires_any` (one of them),
## and tags make a card likelier when an earlier pick shares one
func _test_level_up_requirements() -> void:
	var stats := _stats()
	var base := _unlock("base")
	var needs_base := _unlock("needs_base")
	needs_base.requires = [base] as Array[Unlockable]
	var other := _unlock("other")
	var either := _unlock("either")
	either.requires_any = [base, other] as Array[Unlockable]
	var late := _unlock("late")
	late.min_level = 4
	var both := _unlock("both")
	both.requires = [base, other] as Array[Unlockable]
	stats.pool = [base, needs_base, other, either, late, both] as Array[Unlockable]
	var member := PartyMemberData.new(&"gate", "Gate", stats)
	member.picks_owed = 3
	var names := func() -> Array:
		return LevelUpDraft.offers(member, LevelUpDraft.rng_for(member), 10).map(
			func(u: Unlockable) -> String: return String(u.ability.id))
	var first: Array = names.call()
	first.sort()
	_check(first == ["base", "other"], "only the cards with nothing to wait on are offered first, got %s" % [first])
	LevelUpDraft.take(member, base)
	var second: Array = names.call()
	second.sort()
	_check(second == ["either", "needs_base", "other"],
			"taking one card opens what needed it, and `requires_any` needs just one, got %s" % [second])
	_check(not second.has("both") and not second.has("late"), "a card needing two, or a later level, stays closed")
	LevelUpDraft.take(member, other)
	var third: Array = names.call()
	third.sort()
	_check(third == ["both", "either", "late", "needs_base"],
			"with both taken, the card needing both opens, and the level-4 card now its level, got %s" % [third])

	# Tags: a card sharing a tag with an earlier pick is drawn first about twice as often as a plain one
	var plain := _unlock("plain")
	var tagged := _unlock("tagged")
	var pick := _unlock("pick")
	pick.tags = [&"frost"] as Array[StringName]
	tagged.tags = [&"frost"] as Array[StringName]
	var tag_stats := _stats()
	tag_stats.pool = [pick, plain, tagged] as Array[Unlockable]
	var tagger := PartyMemberData.new(&"tagger", "Tagger", tag_stats)
	LevelUpDraft.take(tagger, pick)
	var tagged_first := 0
	for seed_value in 600:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		if LevelUpDraft.offers(tagger, rng, 1)[0] == tagged:
			tagged_first += 1
	_check(tagged_first > 330 and tagged_first < 470, "a card sharing a tag is drawn first about 2 in 3 times, got %d of 600" % tagged_first)


func _unlock(id: String) -> Unlockable:
	var unlock := Unlockable.new()
	unlock.ability = AbilityData.new()
	unlock.ability.id = StringName(id)
	return unlock


## A wall stops an area's spread: a cross aimed beside a wall doesn't reach the fighter behind it
func _test_area_blocked_by_walls() -> void:
	var world_grid: GridModel = pathfinder.get_grid()
	var grid := GridModel.new(Rect2i(0, 0, 7, 3))
	grid.set_terrain(Vector2i(3, 1), TileType.Id.WALL)
	pathfinder.set_grid(grid)
	var mage := _fighter("Mage", Vector2i(0, 1))
	var beside := _fighter("Beside", Vector2i(2, 0))
	var behind := _fighter("Behind", Vector2i(4, 1))
	var near := _fighter("Near", Vector2i(1, 1))
	for foe in [beside, behind, near]:
		foe.is_player_side = false
	var lance: AbilityData = load("res://combat/abilities/lightning_lance.tres")
	_check(lance.area_covers(Vector2i(2, 1), Vector2i(4, 1)), "the cross's footprint alone reaches past the wall")
	_check(not lance.area_reaches(Vector2i(2, 1), Vector2i(4, 1), pathfinder), "but the wall stops the spread")
	var everyone: Array[Character] = [mage, beside, behind, near]
	mage.start_turn()
	var command = AbilityCommandScript.new(mage, null, lance, Vector2i(2, 1), everyone)
	var caught: Array[Character] = command._area_targets(Vector2i(2, 1))
	_check(caught.has(beside) and caught.has(near) and not caught.has(behind),
			"Lightning Lance beside a wall hits the enemies on its side, not the one behind it")
	pathfinder.set_grid(world_grid)
	for fighter in everyone:
		fighter.free()


## Ray of Frost freezes. A second one on the Freezing target shatters it: stunned, and the Freezing gone
func _test_shatter() -> void:
	var mage := _fighter("Mage", Vector2i(0, 0))
	var dummy := _fighter("Dummy", Vector2i(0, 1), 100)
	dummy.is_player_side = false
	mage.data.feats.append(load("res://combat/feats/shatter.tres"))
	var frost: AbilityData = load("res://combat/abilities/ray_of_frost.tres")
	mage.start_turn()
	AbilityCommandScript.new(mage, dummy, frost).execute()
	_check(dummy.has_status(&"freezing") and not dummy.is_stunned(), "Ray of Frost freezes, and Shatter waits for a Freezing target")
	mage.start_turn()
	AbilityCommandScript.new(mage, dummy, frost).execute()
	_check(dummy.is_stunned() and not dummy.has_status(&"freezing"), "a second Ray of Frost shatters it: stunned, no longer Freezing")
	mage.free()
	dummy.free()

	# A plain Slow (Ensnaring Shot, Slime Bash) doesn't set Shatter off, only the frost spells' Freezing
	var archer := _fighter("Archer", Vector2i(0, 0))
	var target := _fighter("Target", Vector2i(0, 1), 100)
	target.is_player_side = false
	archer.data.feats.append(load("res://combat/feats/shatter.tres"))
	target.apply_status(load("res://combat/status_effects/slow.tres"))
	archer.start_turn()
	AbilityCommandScript.new(archer, target, SWORD).execute()
	_check(not target.is_stunned() and target.has_status(&"slow"), "Shatter ignores a plain Slow")
	archer.free()
	target.free()


## +1 stat feats count on the member, not the class sheet: the modifier, the roll, initiative and max HP, and
## they stack. A wounded member keeps their wound and gains the HP
func _test_stat_feats() -> void:
	var plus_str: Feat = load("res://combat/feats/plus_strength.tres")
	var plus_dex: Feat = load("res://combat/feats/plus_dexterity.tres")
	var plus_int: Feat = load("res://combat/feats/plus_intelligence.tres")
	var stats := _stats(20)
	for feat in [plus_str, plus_dex, plus_int]:
		var u := Unlockable.new()
		u.feat = feat
		u.max_takes = 0
		stats.pool.append(u)
	var member := PartyMemberData.new(&"booster", "Booster", stats)
	member.picks_owed = 3
	_check(member.strength == 2 and member.dexterity == 0 and member.max_hp == 20, "before any feat the member reads its sheet")
	var sword_before := SWORD.average(member)
	LevelUpDraft.take(member, stats.pool[0])
	_check(member.strength == 3 and stats.strength == 2, "+1 STR counts on the member and leaves the shared sheet alone")
	_check(member.max_hp == 22 and member.hp == 22, "and +2 max HP comes with its HP (%d/%d)" % [member.hp, member.max_hp])
	_check(is_equal_approx(SWORD.average(member), sword_before + 1.0), "a STR roll averages 1 higher")
	LevelUpDraft.take(member, stats.pool[0])
	_check(member.strength == 4 and member.max_hp == 24, "taking it again stacks")
	member.hp = 10
	LevelUpDraft.take(member, stats.pool[1])
	_check(member.dexterity == 1 and member.hp == 10 and member.max_hp == 24, "+1 DEX raises initiative's modifier and heals nothing")
	member.picks_owed = 1
	member.hp = 10
	LevelUpDraft.take(member, stats.pool[0])
	_check(member.hp == 12, "a wounded member gains the new HP, not a full heal")
	_check(member.duplicate_data().strength == member.strength, "a battle snapshot keeps the feats, so a retry keeps the stats")
	var actor := _fighter("Booster", Vector2i.ZERO)
	actor.data.feats.append(plus_dex)
	actor.data.feats.append(plus_dex)
	_check(actor.data.dexterity == 2, "feats on a fighter's own data count too")
	var roll := SWORD.roll(member, RandomNumberGenerator.new())
	_check(roll.total >= SWORD.dice_count + member.strength, "a rolled hit adds the member's own modifier")
	actor.free()


## The endless sheets offer their stat feats at feat levels, as many times as the pick comes up, next to the
## story sheet's own pool, and the story sheets never offer one
func _test_endless_level_up_offers() -> void:
	var story: CharacterStats = load("res://entities/stats/fighter.tres")
	var endless: CharacterStats = load("res://entities/stats/endless/fighter.tres")
	var names := func(member: PartyMemberData) -> Array:
		return LevelUpDraft.offers(member, LevelUpDraft.rng_for(member), 100).map(
			func(u: Unlockable) -> StringName: return u.feat.id if u.feat != null else u.ability.id)
	var runner := PartyMemberData.new(&"endless_probe", "Probe", endless)
	runner.learned_abilities.append(load("res://combat/abilities/cleave.tres"))
	runner.picks_owed = 5
	_check(LevelUpDraft.pick_level(runner) == 3, "one learned ability makes the next pick level 3")
	var at_three: Array = names.call(runner)
	_check(at_three.has(&"plus_strength") and at_three.has(&"plus_dexterity") and at_three.has(&"plus_intelligence"),
			"an endless sheet offers its three stat feats at a feat level, got %s" % [at_three])
	_check(at_three.has(&"momentum") and at_three.has(&"riposte"), "alongside the story sheet's own feats")
	var plain := PartyMemberData.new(&"story_probe", "Probe", story)
	plain.learned_abilities.append(load("res://combat/abilities/cleave.tres"))
	plain.picks_owed = 5
	_check(not (names.call(plain) as Array).any(func(n: StringName) -> bool: return String(n).begins_with("plus_")),
			"the story sheet never offers a stat feat")
	var plus_str := endless.pool[0]
	_check(plus_str.weight == 2.0 and endless.pool[1].weight == 1.0, "the damage stat's feat is drawn twice as often")
	LevelUpDraft.take(runner, plus_str)
	LevelUpDraft.take(runner, plus_str)
	_check(LevelUpDraft.pick_level(runner) == 5 and (names.call(runner) as Array).has(&"plus_strength"),
			"a stat feat can be taken again (max_takes 0)")
	var momentum: Unlockable = null
	for u in endless.level_pool():
		if u.feat != null and u.feat.id == &"momentum":
			momentum = u
	LevelUpDraft.take(runner, momentum)
	runner.learned_abilities.append(load("res://combat/abilities/whirlwind.tres"))
	runner.picks_owed = 3
	_check(LevelUpDraft.pick_level(runner) == 7 and not (names.call(runner) as Array).has(&"momentum"),
			"an ordinary feat is offered once and not again")


## Momentum refunds the bonus action once a turn, Juggernaut adds the walk, Splinter splashes with the
## hit, and Riposte strikes back at a melee attacker
func _test_feat_hooks() -> void:
	var hero := _fighter("Hero", Vector2i(0, 0))
	var foe := _fighter("Foe", Vector2i(0, 1), 100)
	var other := _fighter("Other", Vector2i(1, 1), 100)
	for f in [foe, other]:
		f.is_player_side = false
	var everyone: Array[Character] = [hero, foe, other]

	hero.data.feats.append(load("res://combat/feats/momentum.tres"))
	hero.start_turn()
	hero.has_bonus_action = false
	foe.data.hp = 1
	AbilityCommandScript.new(hero, foe, SWORD, null, everyone).execute()
	_check(foe.is_knocked_out() and hero.has_bonus_action, "Momentum: a knockout gives back the bonus action")
	hero.has_bonus_action = false
	other.data.hp = 1
	hero.has_action = true
	other.cell = Vector2i(1, 0)
	AbilityCommandScript.new(hero, other, SWORD, null, everyone).execute()
	_check(other.is_knocked_out() and not hero.has_bonus_action, "but only once a turn")
	hero.data.feats.clear()

	foe.data.hp = 100
	other.data.hp = 100
	other.cell = Vector2i(1, 1)
	hero.data.feats.append(load("res://combat/feats/juggernaut.tres"))
	hero.start_turn()
	hero.moves_left -= 4
	var before := foe.data.hp
	var swing = AbilityCommandScript.new(hero, foe, SWORD, null, everyone)
	swing.execute()
	_check(before - foe.data.hp == foe.damage_from(swing.roll.total + 2), "Juggernaut: 4 cells walked add 2 to a melee hit")
	hero.data.feats.clear()

	var bow: AbilityData = load("res://combat/abilities/bow.tres")
	hero.data.feats.append(load("res://combat/feats/splinter.tres"))
	hero.cell = Vector2i(0, -3)
	hero.start_turn()
	# Open floor, since the Bow needs a clear line and the world grid has walls here
	var world_grid: GridModel = pathfinder.get_grid()
	pathfinder.set_grid(GridModel.new(Rect2i(-2, -4, 5, 7)))
	var side := []
	var on_side := func(_actor: Node, impacts: Array) -> void: side.append_array(impacts)
	bus.ability_side_impacts.connect(on_side)
	var other_before := other.data.hp
	AbilityCommandScript.new(hero, foe, bow, null, everyone).execute()
	bus.ability_side_impacts.disconnect(on_side)
	pathfinder.set_grid(world_grid)
	_check(other.data.hp < other_before, "Splinter: a Bow hit splashes onto the enemy beside the target")
	_check(side.size() == 1 and side[0]["target"] == other and side[0]["amount"] == other_before - other.data.hp,
			"and hands the splash to the animator as a side impact of that shot")
	hero.data.feats.clear()

	hero.cell = Vector2i(0, 0)
	hero.data.feats.append(load("res://combat/feats/riposte.tres"))
	foe.start_turn()
	var foe_before := foe.data.hp
	AbilityCommandScript.new(foe, hero, SWORD, null, everyone).execute()
	_check(foe.data.hp < foe_before, "Riposte: a melee hit on the owner is struck back")
	foe_before = foe.data.hp
	foe.start_turn()
	AbilityCommandScript.new(foe, hero, SWORD, null, everyone).execute()
	_check(foe.data.hp == foe_before, "but only once between the owner's turns")
	for f in everyone:
		f.free()


# -- Feats ---------------------------------------------------------------------------------------
# The feats the first five tests don't reach, grouped by class. Each builds its own little fight on open
# floor (a wall-free grid, so the Bow and Zap always see their targets), gives the hero the feat, uses a
# real ability, and checks what changed. Armor is 0 on every test fighter, so the HP a hit takes off is
# exactly its roll plus whatever the feat added.

## Open floor for a fight, returning the world grid to put back afterwards
func _open_floor() -> GridModel:
	var world: GridModel = pathfinder.get_grid()
	pathfinder.set_grid(GridModel.new(Rect2i(-6, -6, 13, 13)))
	return world


func _give(fighter: Character, feat_id: String) -> Feat:
	var feat: Feat = load("res://combat/feats/%s.tres" % feat_id)
	fighter.data.feats.append(feat)
	return feat


func _foe(display_name: String, cell: Vector2i, hp := 100) -> Character:
	var foe := _fighter(display_name, cell, hp)
	foe.is_player_side = false
	return foe


func _ability(id: String) -> AbilityData:
	return load("res://combat/abilities/%s.tres" % id)


## user spends an action on ability against target and returns the command, whose roll is what was rolled
func _cast(user: Character, target: Character, ability: AbilityData, everyone: Array[Character]):
	user.has_action = true
	user.has_bonus_action = true
	var command = AbilityCommandScript.new(user, target, ability, null, everyone)
	command.execute()
	return command


## Starts fighter's turn the way the turn loop does: its moves and actions, then its feats' turn-start hooks
func _begin_turn(fighter: Character, everyone: Array[Character]) -> void:
	fighter.start_turn()
	for feat in fighter.feats():
		feat.on_turn_start(fighter, everyone)


func _free_all(fighters: Array) -> void:
	for fighter in fighters:
		fighter.free()


func _test_fighter_feats() -> void:
	var world := _open_floor()

	# Cleaving Blow: a melee knockout swings at the enemy beside the one that fell, and only a knockout
	var hero := _fighter("Hero", Vector2i(0, 0))
	var first := _foe("First", Vector2i(0, 1), 1)
	var beside := _foe("Beside", Vector2i(1, 1))
	var spared := _foe("Spared", Vector2i(-1, 0))
	var behind := _foe("Behind", Vector2i(-2, 0))
	var everyone: Array[Character] = [hero, first, beside, spared, behind]
	_give(hero, "cleaving_blow")
	_cast(hero, first, SWORD, everyone)
	_check(first.is_knocked_out() and beside.data.hp >= 92 and beside.data.hp <= 97,
			"Cleaving Blow: a knockout swings 1d6+STR at the enemy beside it, which took %d" % (100 - beside.data.hp))
	_cast(hero, spared, SWORD, everyone)
	_check(not spared.is_knocked_out() and behind.data.hp == 100, "Cleaving Blow: a blow that doesn't knock out swings no further")
	_free_all(everyone)

	# Bulwark: allies beside the owner gain Shield when its turn starts, and nobody else
	hero = _fighter("Hero", Vector2i(0, 0))
	var ally := _fighter("Ally", Vector2i(1, 0))
	var distant := _fighter("Distant", Vector2i(4, 4))
	var enemy := _foe("Enemy", Vector2i(0, 1))
	everyone = [hero, ally, distant, enemy]
	_give(hero, "bulwark")
	_begin_turn(hero, everyone)
	_check(ally.has_status(&"shield") and not distant.has_status(&"shield") and not enemy.has_status(&"shield")
			and not hero.has_status(&"shield"), "Bulwark: only the allies beside the owner gain Shield")
	_free_all(everyone)

	# Iron Stomach: a Health Potion heals 2 more and cures Poison
	hero = _fighter("Hero", Vector2i(0, 0))
	everyone = [hero]
	_give(hero, "iron_stomach")
	hero.data.hp = 5
	var venom := _status(&"poison", 3)
	venom.hp_per_turn = -1
	hero.apply_status(venom)
	var sip = _cast(hero, hero, POTION, everyone)
	_check(hero.data.hp == 5 + sip.roll.total + 2 and not hero.has_status(&"poison"),
			"Iron Stomach: the Potion heals 2 more and cures Poison, healed %d from a %d" % [hero.data.hp - 5, sip.roll.total])
	_free_all(everyone)
	pathfinder.set_grid(world)


func _test_archer_feats() -> void:
	var world := _open_floor()
	var bow := _ability("bow")

	# Sniper: +2 from 6 cells away, nothing closer
	var hero := _fighter("Hero", Vector2i(-3, 0))
	var foe := _foe("Foe", Vector2i(3, 0))
	var everyone: Array[Character] = [hero, foe]
	_give(hero, "sniper")
	var shot = _cast(hero, foe, bow, everyone)
	_check(100 - foe.data.hp == shot.roll.total + 2, "Sniper: +2 at 6 cells, took %d from a %d" % [100 - foe.data.hp, shot.roll.total])
	foe.data.hp = 100
	foe.cell = Vector2i(2, 0)
	shot = _cast(hero, foe, bow, everyone)
	_check(100 - foe.data.hp == shot.roll.total, "Sniper: nothing extra at 5 cells")
	_free_all(everyone)

	# Steady Aim: +1d4 while the owner hasn't moved this turn
	hero = _fighter("Hero", Vector2i(0, 0))
	foe = _foe("Foe", Vector2i(0, 1))
	everyone = [hero, foe]
	_give(hero, "steady_aim")
	hero.start_turn()
	var swing = _cast(hero, foe, SWORD, everyone)
	var bonus: int = 100 - foe.data.hp - swing.roll.total
	_check(bonus >= 1 and bonus <= 4, "Steady Aim: +1d4 standing still, added %d" % bonus)
	foe.data.hp = 100
	hero.start_turn()
	hero.moves_left -= 1
	swing = _cast(hero, foe, SWORD, everyone)
	_check(100 - foe.data.hp == swing.roll.total, "Steady Aim: nothing once the owner has moved")
	_free_all(everyone)

	# Skirmisher: a damaging hit gives 2 more moves, once a turn
	hero = _fighter("Hero", Vector2i(0, 0))
	foe = _foe("Foe", Vector2i(0, 1))
	everyone = [hero, foe]
	var skirmisher := _give(hero, "skirmisher")
	_begin_turn(hero, everyone)
	var moves := hero.moves_left
	_cast(hero, foe, SWORD, everyone)
	_check(hero.moves_left == moves + 2 and hero.steps_walked() == 0, "Skirmisher: a hit gives 2 more moves, none of them counted as walked")
	_cast(hero, foe, SWORD, everyone)
	_check(hero.moves_left == moves + 2, "Skirmisher: only once a turn")
	_begin_turn(hero, everyone)
	_cast(hero, foe, SWORD, everyone)
	_check(hero.moves_left == moves + 2 and skirmisher != null, "Skirmisher: and again the next turn")
	_free_all(everyone)

	# Relentless Mark: damage on a Marked target refreshes the Mark, and an unmarked one stays unmarked
	hero = _fighter("Hero", Vector2i(0, 0))
	foe = _foe("Foe", Vector2i(0, 1))
	var fresh := _foe("Fresh", Vector2i(1, 0))
	everyone = [hero, foe, fresh]
	_give(hero, "relentless_mark")
	foe.apply_status(load("res://combat/status_effects/marked.tres"))
	foe.status_effects[0].duration_turns = 1
	_cast(hero, foe, SWORD, everyone)
	_check(foe.status_effects.size() == 1 and foe.status_effects[0].duration_turns == 2, "Relentless Mark: a hit refreshes the Mark to full")
	_cast(hero, fresh, SWORD, everyone)
	_check(not fresh.has_status(&"marked"), "Relentless Mark: a target that wasn't Marked isn't")
	_free_all(everyone)
	pathfinder.set_grid(world)


func _test_healer_feats() -> void:
	var world := _open_floor()
	var mend := _ability("mend")

	# Guardian Angel: a heal on an ally under 25% HP also gives Shield
	var hero := _fighter("Hero", Vector2i(0, 0))
	var ally := _fighter("Ally", Vector2i(1, 0))
	var everyone: Array[Character] = [hero, ally]
	_give(hero, "guardian_angel")
	ally.data.hp = 3
	_cast(hero, ally, mend, everyone)
	_check(ally.has_status(&"shield"), "Guardian Angel: a heal on an ally under 25% HP also shields them")
	ally.status_effects.clear()
	ally.data.hp = 12
	_cast(hero, ally, mend, everyone)
	_check(not ally.has_status(&"shield"), "Guardian Angel: a healthier ally gets no Shield")
	_free_all(everyone)

	# Overflow: a heal that overflows by 3 or more gives Shield. Fixed dice, so the overflow is exact
	hero = _fighter("Hero", Vector2i(0, 0))
	ally = _fighter("Ally", Vector2i(1, 0))
	everyone = [hero, ally]
	_give(hero, "overflow")
	var burst := AbilityData.new()
	burst.target = AbilityData.Target.ALLY
	burst.effect = AbilityData.Effect.HEAL
	burst.min_range = 0
	burst.max_range = 4
	burst.dice_sides = 1
	ally.data.hp = ally.data.max_hp - 1
	burst.dice_count = 3
	_cast(hero, ally, burst, everyone)
	_check(not ally.has_status(&"shield"), "Overflow: healing 3 into 1 missing HP overflows by 2, which is not enough")
	ally.data.hp = ally.data.max_hp - 1
	burst.dice_count = 5
	_cast(hero, ally, burst, everyone)
	_check(ally.has_status(&"shield"), "Overflow: healing 5 into 1 missing HP overflows by 4, which gives Shield")
	_free_all(everyone)

	# Field Medic: allies beside the owner regain 1 HP at the start of its turn, nobody else does
	hero = _fighter("Hero", Vector2i(0, 0))
	ally = _fighter("Ally", Vector2i(1, 0))
	var distant := _fighter("Distant", Vector2i(4, 4))
	var enemy := _foe("Enemy", Vector2i(0, 1))
	everyone = [hero, ally, distant, enemy]
	_give(hero, "field_medic")
	for fighter in [ally, distant, enemy]:
		fighter.data.hp = 5
	_begin_turn(hero, everyone)
	_check(ally.data.hp == 6 and distant.data.hp == 5 and enemy.data.hp == 5, "Field Medic: only the ally beside the owner heals 1")
	_free_all(everyone)

	# Martyr: Mend on an ally heals the owner for half as much, and a Mend on yourself isn't doubled
	hero = _fighter("Hero", Vector2i(0, 0))
	ally = _fighter("Ally", Vector2i(1, 0))
	everyone = [hero, ally]
	_give(hero, "martyr")
	hero.data.hp = 5
	ally.data.hp = 1
	var cast = _cast(hero, ally, mend, everyone)
	_check(hero.data.hp - 5 == maxi(1, cast.roll.total / 2),
			"Martyr: Mend on an ally heals the owner for half, healed %d from a %d" % [hero.data.hp - 5, cast.roll.total])
	hero.data.hp = 5
	cast = _cast(hero, hero, mend, everyone)
	_check(hero.data.hp - 5 == cast.roll.total, "Martyr: Mend on yourself heals once")
	_free_all(everyone)

	# Blessed Strikes: Smite heals the most wounded ally for half the damage
	hero = _fighter("Hero", Vector2i(0, 0))
	var worst := _fighter("Worst", Vector2i(4, 4))
	var better := _fighter("Better", Vector2i(4, 3))
	var foe := _foe("Foe", Vector2i(0, 2))
	everyone = [hero, worst, better, foe]
	_give(hero, "blessed_strikes")
	worst.data.hp = 5
	better.data.hp = 15
	_cast(hero, foe, _ability("smite"), everyone)
	var dealt: int = 100 - foe.data.hp
	_check(worst.data.hp - 5 == maxi(1, dealt / 2) and better.data.hp == 15 and hero.data.hp == hero.data.max_hp,
			"Blessed Strikes: the most wounded ally heals half of the %d dealt, healed %d" % [dealt, worst.data.hp - 5])
	_free_all(everyone)
	pathfinder.set_grid(world)


func _test_mage_feats() -> void:
	var world := _open_floor()

	# Contagion: knocking out a Poisoned enemy poisons the ones beside it. A clean knockout spreads nothing
	var hero := _fighter("Hero", Vector2i(0, 0))
	var sick := _foe("Sick", Vector2i(0, 1), 1)
	var beside := _foe("Beside", Vector2i(1, 1))
	var far := _foe("Far", Vector2i(4, 4))
	var clean := _foe("Clean", Vector2i(-1, 0), 1)
	var neighbour := _foe("Neighbour", Vector2i(-2, 0))
	var everyone: Array[Character] = [hero, sick, beside, far, clean, neighbour]
	_give(hero, "contagion")
	sick.apply_status(load("res://combat/status_effects/poison.tres"))
	_cast(hero, sick, SWORD, everyone)
	_check(sick.is_knocked_out() and beside.has_status(&"poison") and not far.has_status(&"poison"),
			"Contagion: a Poisoned knockout poisons the enemy beside it, and not one far away")
	_cast(hero, clean, SWORD, everyone)
	_check(clean.is_knocked_out() and not neighbour.has_status(&"poison"), "Contagion: a knockout that wasn't Poisoned spreads nothing")
	_free_all(everyone)

	# Overcharge: a Zap that rolls its top face arcs to the nearest other enemy within 3. One-sided dice
	# always roll the top face, so the arc is certain, and a different ability id never arcs
	hero = _fighter("Hero", Vector2i(0, 0))
	var target := _foe("Target", Vector2i(0, 2))
	var nearest := _foe("Nearest", Vector2i(1, 2))
	var edge := _foe("Edge", Vector2i(3, 2))
	var out_of_reach := _foe("OutOfReach", Vector2i(5, 2))
	everyone = [hero, target, nearest, edge, out_of_reach]
	_give(hero, "overcharge")
	var zap := AbilityData.new()
	zap.id = &"zap"
	zap.min_range = 1
	zap.max_range = 8
	zap.dice_sides = 1
	_cast(hero, target, zap, everyone)
	_check(nearest.data.hp < 100 and nearest.data.hp >= 90 and edge.data.hp == 100 and out_of_reach.data.hp == 100,
			"Overcharge: a top-face Zap arcs 1d10 to the nearest other enemy only, which took %d" % (100 - nearest.data.hp))
	nearest.data.hp = 100
	zap.id = &"bolt"
	_cast(hero, target, zap, everyone)
	_check(nearest.data.hp == 100, "Overcharge: only a Zap arcs")
	_free_all(everyone)

	# Arcane Recovery: a spell knockout regains a spent use, once a fight. A weapon knockout doesn't
	hero = _fighter("Hero", Vector2i(0, 0))
	var first := _foe("First", Vector2i(0, 1), 1)
	var second := _foe("Second", Vector2i(1, 2), 1)
	everyone = [hero, first, second]
	_give(hero, "arcane_recovery")
	hero.data.spend_use(POTION)
	_cast(hero, first, SWORD, everyone)
	_check(first.is_knocked_out() and hero.data.uses_left[POTION] == 1, "Arcane Recovery: a weapon knockout regains nothing")
	_cast(hero, second, _ability("zap"), everyone)
	_check(second.is_knocked_out() and hero.data.uses_left[POTION] == 2, "Arcane Recovery: a spell knockout regains a spent use")
	hero.data.spend_use(POTION)
	var third := _foe("Third", Vector2i(2, 2), 1)
	everyone.append(third)
	_cast(hero, third, _ability("zap"), everyone)
	_check(third.is_knocked_out() and hero.data.uses_left[POTION] == 1, "Arcane Recovery: only once a fight")
	_free_all(everyone)
	pathfinder.set_grid(world)


func _test_any_class_feats() -> void:
	var world := _open_floor()

	# Opportunist: +1d6 against a target with any status
	var hero := _fighter("Hero", Vector2i(0, 0))
	var marked := _foe("Marked", Vector2i(0, 1))
	var plain := _foe("Plain", Vector2i(1, 0))
	var everyone: Array[Character] = [hero, marked, plain]
	_give(hero, "opportunist")
	marked.apply_status(_status(&"slow"))
	var hit = _cast(hero, marked, SWORD, everyone)
	var bonus: int = 100 - marked.data.hp - hit.roll.total
	_check(bonus >= 1 and bonus <= 6, "Opportunist: +1d6 on a target with a status, added %d" % bonus)
	hit = _cast(hero, plain, SWORD, everyone)
	_check(100 - plain.data.hp == hit.roll.total, "Opportunist: nothing on a target with no status")
	_free_all(everyone)

	# Tactician: +1 move every turn, not counted as walked
	hero = _fighter("Hero", Vector2i(0, 0))
	everyone = [hero]
	_give(hero, "tactician")
	_begin_turn(hero, everyone)
	_check(hero.moves_left == hero.data.move_range + 1 and hero.steps_walked() == 0, "Tactician: +1 move, none of it counted as walked")
	_begin_turn(hero, everyone)
	_check(hero.moves_left == hero.data.move_range + 1, "Tactician: and it doesn't pile up turn after turn")
	_free_all(everyone)

	# Lucky: once a turn, a roll below its average gets +2. Hooks called with built rolls, since a roll
	# can't be forced below its average
	hero = _fighter("Hero", Vector2i(0, 0))
	everyone = [hero]
	var lucky := _give(hero, "lucky")
	var d6 := AbilityData.new()
	var ctx := AbilityContext.new()
	ctx.actor = hero
	ctx.ability = d6
	ctx.roll = Roll.new(6, [6] as Array[int])
	lucky.modify_roll(ctx)
	_check(ctx.bonus == 0, "Lucky: a high roll gets nothing")
	ctx.roll = Roll.new(6, [1] as Array[int])
	lucky.modify_roll(ctx)
	_check(ctx.bonus == 2, "Lucky: a roll of 1 on a d6 (average 3.5) gets +2")
	lucky.modify_roll(ctx)
	_check(ctx.bonus == 2, "Lucky: only once a turn")
	_begin_turn(hero, everyone)
	lucky.modify_roll(ctx)
	_check(ctx.bonus == 4, "Lucky: and again the next turn")
	d6.effect = AbilityData.Effect.NONE
	hero.feat_memory.clear()
	lucky.modify_roll(ctx)
	_check(ctx.bonus == 4, "Lucky: a status-only ability has nothing to boost")
	_free_all(everyone)

	# Second Breath: once a fight, a hit that leaves the owner standing under 25% HP heals 1d6
	hero = _fighter("Hero", Vector2i(0, 0))
	everyone = [hero]
	var breath := _give(hero, "second_breath")
	ctx = AbilityContext.new()
	ctx.target = hero
	ctx.rng = RandomNumberGenerator.new()
	hero.data.hp = 10
	breath.on_hit_taken(ctx)
	_check(hero.data.hp == 10, "Second Breath: nothing while the owner is above 25% HP")
	hero.data.hp = 3
	breath.on_hit_taken(ctx)
	_check(hero.data.hp >= 4 and hero.data.hp <= 9, "Second Breath: under 25%% HP heals 1d6, now %d" % hero.data.hp)
	hero.data.hp = 3
	breath.on_hit_taken(ctx)
	_check(hero.data.hp == 3, "Second Breath: only once a fight")
	hero.data.hp = 0
	hero.feat_memory.clear()
	breath.on_hit_taken(ctx)
	_check(hero.data.hp == 0, "Second Breath: it can't revive a fighter who went down")
	_free_all(everyone)
	pathfinder.set_grid(world)


# -- Game state and the level-up picker ------------------------------------------------------------

## LEVEL_UP is only reachable from exploration and only leads back to it, and it was added last so the
## state numbers scenes store don't shift
func _test_level_up_state() -> void:
	party.reset()
	gm.change_state(gm.State.EXPLORATION)
	var keys: Array = gm.State.keys()
	_check(keys.back() == "LEVEL_UP" and gm.State.COMBAT == 3, "LEVEL_UP is the last state, so combat.tscn's stored state number holds")
	_check(gm.can_change_to(gm.State.LEVEL_UP), "exploration can open the level-up picker")
	gm.change_state(gm.State.LEVEL_UP)
	_check(gm.can_change_to(gm.State.EXPLORATION), "the picker returns to exploration")
	_check(not gm.can_change_to(gm.State.PAUSE) and not gm.can_change_to(gm.State.COMBAT)
			and not gm.can_change_to(gm.State.MAIN_MENU), "and nothing else, so Esc can't pause under it")
	var audio := _tree.root.get_node("AudioManager")
	_check(audio.track_for_state(gm.State.LEVEL_UP) == audio.current_track(), "the picker keeps whatever music was playing")
	gm.change_state(gm.State.EXPLORATION)


## XP that levels someone opens the picker over exploration with three cards, one member at a time, until
## every pick is made. A level-3 pick offers feats, and picks are theirs alone
func _test_level_up_picker() -> void:
	party.reset()
	if gm.current_state != gm.State.EXPLORATION:
		gm.change_state(gm.State.EXPLORATION)
	var main := _tree.current_scene
	var picker := main.get_node("UI/LevelUpPicker") as LevelUpPicker
	var toast := main.get_node("UI/XpToast") as Label
	await _tree.process_frame
	_check(not picker.visible and not toast.visible, "the picker and the toast start hidden")
	var hero: PartyMemberData = party.members[0]
	var archer := PartyMemberData.new(&"archer_probe", "Archer", load("res://entities/stats/archer.tres"))
	party.add_member(archer)

	# Both reach level 2, so both owe a pick. The first member's cards come first
	var abilities_before := hero.abilities.size()
	party.award_xp(2 * party.LEVEL_XP[1])
	await _tree.process_frame
	await _tree.process_frame
	_check(toast.visible and toast.text == "+%d XP each" % party.LEVEL_XP[1], "the toast shows each member's share, got '%s'" % toast.text)
	_check(gm.current_state == gm.State.LEVEL_UP and picker.visible, "a level-up opens the picker over exploration")
	_check(not gm.can_change_to(gm.State.PAUSE), "and Esc can't pause underneath it")
	var cards := picker._cards.get_children()
	_check(cards.size() == 3, "three cards are offered, got %d" % cards.size())
	_check(picker._heading.text.contains(hero.display_name) and picker._heading.text.contains("level 2"),
			"the first member's level-2 pick is shown, got '%s'" % picker._heading.text)
	var panel := picker.get_child(1).get_child(0) as Control
	_check(_tree.root.get_visible_rect().encloses(panel.get_global_rect()), "the panel fits on screen")
	for card: Button in cards:
		_check(card.text.count("\n") >= 1 and card.tooltip_text != "", "each card shows a name and details, with the full tooltip on hover")
	# Focus is for the keyboard and pad only, as in the menus, so a mouse player never has a card left lit
	var input := main.get_node("InputController") as InputController
	var lit := func() -> Array:
		return picker._cards.get_children().filter(func(c: Button) -> bool: return c.has_focus())
	_check(not input.is_pad_driving() and lit.call().is_empty(), "for a mouse player no card starts out highlighted")
	input.navigate_requested.emit(Vector2i(1, 0))
	_check(cards[0].has_focus() and lit.call().size() == 1, "the first keyboard step lands on the first card")
	input.navigate_requested.emit(Vector2i(1, 0))
	_check(cards[1].has_focus() and lit.call().size() == 1, "the next step moves along, one card lit at a time")
	input.navigate_requested.emit(Vector2i(-1, 0))
	input.navigate_requested.emit(Vector2i(-1, 0))
	_check(cards[2].has_focus(), "stepping back from the first card wraps to the last, not out of the picker")
	input.input_device_changed.emit(false)
	_check(lit.call().is_empty(), "going back to the mouse drops the highlight")
	# A pad starts on the first card of each member's cards
	input._using_pad = true
	(cards[0] as Button).pressed.emit()
	await _tree.process_frame
	await _tree.process_frame
	_check(hero.abilities.size() == abilities_before + 1 and hero.picks_owed == 0 and archer.picks_owed == 1,
			"the pick is the first member's alone, and the second still owes theirs")
	_check(gm.current_state == gm.State.LEVEL_UP and picker.visible and picker._heading.text.contains("Archer"),
			"the picker stays open and moves on to the second member, got '%s'" % picker._heading.text)
	cards = picker._cards.get_children()
	_check(cards[0].has_focus() and lit.call().size() == 1, "with a pad driving, the next member's cards open on their first card")
	input._using_pad = false
	input.input_device_changed.emit(false)
	_check(lit.call().is_empty(), "and the highlight goes when the mouse takes over")
	(cards[1] as Button).pressed.emit()
	await _tree.process_frame
	await _tree.process_frame
	_check(archer.picks_owed == 0 and archer.learned_abilities.size() == 1, "the second member's pick is learned")
	_check(gm.current_state == gm.State.EXPLORATION and not picker.visible, "with every pick made, the picker closes back to exploration")

	# Level 3 offers feats, and a feat card shows its name and text
	party.award_xp(2 * (party.LEVEL_XP[2] - party.LEVEL_XP[1]))
	await _tree.process_frame
	await _tree.process_frame
	cards = picker._cards.get_children()
	var offers := LevelUpDraft.offers(hero, LevelUpDraft.rng_for(hero))
	_check(picker.visible and picker._heading.text.contains("level 3") and cards.size() == offers.size() and not offers.is_empty()
			and offers.all(func(u: Unlockable) -> bool: return u.feat != null), "the level-3 pick offers feats")
	for i in cards.size():
		_check((cards[i] as Button).text.begins_with(offers[i].feat.display_name), "the feat card is named for its feat: %s" % offers[i].feat.display_name)
	var chosen: Feat = offers[0].feat
	(cards[0] as Button).pressed.emit()
	await _tree.process_frame
	await _tree.process_frame
	_check(hero.feats.has(chosen), "a taken feat joins the member's feats")
	(picker._cards.get_children()[0] as Button).pressed.emit()
	await _tree.process_frame
	await _tree.process_frame
	_check(gm.current_state == gm.State.EXPLORATION and not picker.visible, "and the archer's level-3 pick closes it")
	party.reset()
	await _tree.process_frame
