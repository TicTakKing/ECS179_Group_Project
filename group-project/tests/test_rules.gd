extends SceneTree
## Headless checks for character stats, abilities, dice rolls and per-unit state, exits with 1 when any check fails
## Run from the repo root: godot --headless --path group-project --script res://tests/test_rules.gd

const FIGHTER := preload("res://entities/stats/fighter.tres")
const ARCHER := preload("res://entities/stats/archer.tres")
const MAGE := preload("res://entities/stats/mage.tres")
const SLIME := preload("res://entities/stats/slime.tres")
const BOSS := preload("res://entities/stats/boss.tres")
const SWORD := preload("res://combat/abilities/sword.tres")
const BOW := preload("res://combat/abilities/bow.tres")
const ZAP := preload("res://combat/abilities/zap.tres")
const FIREBALL := preload("res://combat/abilities/fireball.tres")
const POTION := preload("res://combat/abilities/health_potion.tres")
const SLIME_BASH := preload("res://combat/abilities/slime_bash.tres")

var _failures := 0


func _initialize() -> void:
	_test_preset_hp()
	_test_preset_loadouts()
	_test_ability_rules()
	_test_averages()
	_test_roll_math()
	_test_roll_spread()
	_test_member_uses()
	_test_snapshot_copies_state()
	_test_heal_keeps_uses()
	await _test_combat_loop_still_runs()
	print("Rules tests: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	quit(1 if _failures > 0 else 0)


func _check(passed: bool, label: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + label)


func _test_preset_hp() -> void:
	_check(FIGHTER.max_hp() == 24, "Fighter has 18 base + 2 per STR for 24 HP")
	_check(ARCHER.max_hp() == 16, "Archer has 16 HP")
	_check(MAGE.max_hp() == 12, "Mage's -1 STR takes 2 off 14 base for 12 HP")
	_check(SLIME.max_hp() == 10, "Slime has 10 HP")
	_check(BOSS.max_hp() == 60, "Boss has 60 HP")
	_check(FIGHTER.move_range == 5 and ARCHER.move_range == 6, "Fighter moves 5 to close on targets, Archer 6")
	_check(MAGE.move_range == 4 and SLIME.move_range == 3, "Mage moves 4, Slime 3")
	var frail := CharacterStats.new()
	frail.base_hp = 1
	frail.strength = -3
	_check(frail.max_hp() == 1, "max HP never drops below 1")


func _carries(stats: CharacterStats, expected: Array) -> bool:
	if stats.abilities.size() != expected.size():
		return false
	for i in expected.size():
		if stats.abilities[i] != expected[i]:
			return false
	return true


func _test_preset_loadouts() -> void:
	_check(_carries(FIGHTER, [SWORD, POTION]), "Fighter carries Sword and Health Potion")
	_check(_carries(ARCHER, [BOW, POTION]), "Archer carries Bow and Health Potion")
	_check(_carries(MAGE, [ZAP, FIREBALL]), "Mage carries Zap and Fireball")
	_check(_carries(SLIME, [SLIME_BASH]), "Slime carries Slime Bash")
	_check(FIGHTER.uses.get(POTION) == 2 and ARCHER.uses.get(POTION) == 1, "Fighter has 2 potions, Archer 1")
	_check(MAGE.uses.get(FIREBALL) == 1 and not MAGE.uses.has(ZAP), "Mage has 1 Fireball and unlimited Zap")


func _test_ability_rules() -> void:
	_check(SWORD.max_range == 1 and not SWORD.needs_clear_line, "Sword is melee and needs no clear line")
	_check(BOW.max_range == 10 and BOW.needs_clear_line, "Bow reaches 10 tiles past nothing but units")
	_check(ZAP.max_range == 8 and ZAP.needs_clear_line, "Zap reaches 8 tiles with a clear line")
	_check(FIREBALL.cost == AbilityData.Cost.BONUS_ACTION, "Fireball is the Mage's special, leaving the normal attack free")
	_check(FIREBALL.target == AbilityData.Target.CELL and FIREBALL.area_radius == 1, "Fireball aims at a tile and hits the 3x3 around it")
	_check(POTION.cost == AbilityData.Cost.BONUS_ACTION and POTION.effect == AbilityData.Effect.HEAL, "Potion is a bonus-action heal")
	_check(POTION.target == AbilityData.Target.SELF and POTION.max_range == 0, "Potion is drunk by its user")
	for ability: AbilityData in [SWORD, BOW, ZAP, FIREBALL, POTION, SLIME_BASH]:
		_check(ability.accuracy == 100, "%s always lands" % ability.display_name)


func _test_averages() -> void:
	_check(is_equal_approx(SWORD.average(FIGHTER), 10.0), "Fighter's Sword averages 2d6 7 + STR 3")
	_check(is_equal_approx(BOW.average(ARCHER), 8.0), "Archer's Bow averages 2d4 5 + DEX 3")
	_check(is_equal_approx(ZAP.average(MAGE), 8.5), "Mage's Zap averages 1d10 5.5 + INT 3")
	_check(is_equal_approx(FIREBALL.average(MAGE), 31.0), "Mage's Fireball averages 8d6 28 + INT 3")
	_check(is_equal_approx(POTION.average(FIGHTER), 7.0), "Potion averages 2d6 7 with no stat")
	_check(is_equal_approx(SLIME_BASH.average(SLIME), 4.5), "Slime Bash averages 1d6 3.5 + STR 1")


func _test_roll_math() -> void:
	var fixed := Roll.new(6, [4, 3] as Array[int], 3, &"STR")
	_check(fixed.total == 10, "a roll's total is its faces plus modifier")
	var rng := RandomNumberGenerator.new()
	rng.seed = 179
	var sword := SWORD.roll(FIGHTER, rng)
	_check(sword.faces.size() == 2 and sword.sides == 6, "Sword rolls two d6")
	_check(sword.modifier == 3 and sword.stat == &"STR", "Sword adds the Fighter's STR and labels it")
	_check(sword.total == sword.faces[0] + sword.faces[1] + 3, "Sword total adds up")
	var potion := POTION.roll(FIGHTER, rng)
	_check(potion.modifier == 0 and potion.stat == &"", "Potion adds no stat")


func _test_roll_spread() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var low := 99
	var high := 0
	var sum := 0
	for _i in 6000:
		var roll := Roll.of(2, 6, 0, &"", rng)
		low = mini(low, roll.total)
		high = maxi(high, roll.total)
		sum += roll.total
	_check(low == 2 and high == 12, "2d6 covers 2 through 12")
	_check(absf(sum / 6000.0 - 7.0) < 0.15, "2d6 averages close to 7 over 6000 rolls")


func _test_member_uses() -> void:
	var hero := PartyMemberData.new(&"hero", "Hero", FIGHTER)
	_check(hero.hp == 24 and hero.max_hp == 24, "a new member starts at full HP")
	_check(hero.can_use(SWORD), "unlimited abilities are always usable")
	hero.spend_use(POTION)
	hero.spend_use(POTION)
	_check(not hero.can_use(POTION), "two potions run out after two drinks")
	hero.spend_use(POTION)
	_check(hero.uses_left[POTION] == 0, "spending past zero stays at zero")
	var other := PartyMemberData.new(&"other", "Other", FIGHTER)
	_check(other.can_use(POTION), "spending one member's potions leaves the shared preset alone")


func _test_snapshot_copies_state() -> void:
	var hero := PartyMemberData.new(&"hero", "Hero", FIGHTER)
	hero.apply_damage(9)
	hero.spend_use(POTION)
	var snapshot := hero.duplicate_data()
	hero.apply_damage(9)
	hero.spend_use(POTION)
	_check(snapshot.hp == 15 and snapshot.uses_left[POTION] == 1, "a snapshot keeps HP and uses from when it was taken")
	_check(snapshot.stats == FIGHTER, "a snapshot shares the preset instead of copying it")


func _test_heal_keeps_uses() -> void:
	var hero := PartyMemberData.new(&"hero", "Hero", FIGHTER)
	hero.apply_damage(30)
	hero.spend_use(POTION)
	_check(hero.is_knocked_out(), "damage past max HP knocks out at 0")
	hero.heal(5)
	_check(hero.hp == 5, "heal adds HP")
	hero.heal(99)
	_check(hero.hp == 24, "heal stops at max HP")
	hero.apply_damage(10)
	hero.heal_full()
	_check(hero.hp == 24 and hero.uses_left[POTION] == 1, "the after-combat heal refills HP but not uses")


func _test_combat_loop_still_runs() -> void:
	var main: Node = load("res://common/scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var bus := root.get_node("EventBus")
	var outcome := []
	bus.combat_ended.connect(func(won: bool) -> void: outcome.append(won))
	bus.encounter_started.emit({})
	var waited := 0.0
	while outcome.is_empty() and waited < 20.0:
		await process_frame
		waited += 1.0 / 60.0
	_check(outcome == [true], "the starting Fighter still beats the default Slime")

	var runner := main.get_node("DialogueRunner")
	runner.request_talk(&"rook")
	runner.choose_recruit()
	var rook: PartyMemberData = root.get_node("PartyManager").members[-1]
	_check(rook.id == &"rook" and rook.stats == ARCHER, "recruiting Rook adds an Archer")

	var fought := []
	bus.encounter_started.connect(func(encounter: Dictionary) -> void: fought.append(encounter))
	runner.request_talk(&"mira")
	runner.choose_fight()
	_check(fought.size() == 1 and fought[0].enemies[0].stats == MAGE, "a hostile NPC fights with the archetype it would join as")
	main.queue_free()
