extends RefCounted
## Stat, ability, dice and per-unit checks, loaded by test_rules.gd once the project autoloads are in the tree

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
const SPITTER := preload("res://entities/stats/spitter.tres")
const SHAMAN := preload("res://entities/stats/shaman.tres")
const SPIT := preload("res://combat/abilities/spit.tres")
const HEX := preload("res://combat/abilities/hex.tres")
const MEND := preload("res://combat/abilities/mend.tres")

var _tree: SceneTree
var _failures := 0


func run(tree: SceneTree) -> int:
	_tree = tree
	_test_preset_hp()
	_test_preset_loadouts()
	_test_endless_sheets()
	_test_elements()
	_test_endless_config()
	_test_enemy_leveling()
	_test_endless_run()
	_test_monster_types()
	_test_regular_pool()
	_test_ability_rules()
	_test_averages()
	_test_armor_curve()
	_test_ability_command_lands_through_armor()
	_test_roll_math()
	_test_roll_spread()
	_test_roll_distribution()
	_test_member_uses()
	_test_snapshot_copies_state()
	_test_heal_keeps_uses()
	_test_turn_order_ties_keep_spawn_order()
	await _test_combat_loop_still_runs()
	print("Rules tests: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	return 1 if _failures > 0 else 0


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


## The monsters beyond the Monster itself, each played by its own AI profile while the party classes share one
func _test_monster_types() -> void:
	for id: StringName in [&"spitter", &"shaman"]:
		var enemy := CharacterDefinition.find(id)
		_check(enemy != null and enemy.visual != null and enemy.visual.can_instantiate(),
				"%s has an available combat visual" % id)
	_check(SPITTER.max_hp() == 7 and _carries(SPITTER, [SPIT]), "the Spitter has 7 HP and spits")
	_check(SPIT.min_range == 2 and SPIT.max_range == 6 and SPIT.needs_clear_line,
			"Spit reaches 2 to 6 steps with a clear line, so it can't be used point blank")
	_check(SHAMAN.max_hp() == 8 and _carries(SHAMAN, [HEX, MEND]) and SHAMAN.uses.get(MEND) == 2,
			"the Shaman has 8 HP, hexes, and mends twice a fight")
	_check(SPITTER.ai_profile != null and SPITTER.ai_profile.keep_away_weight > 0.0, "the Spitter keeps its distance")
	_check(SHAMAN.ai_profile != null and SHAMAN.ai_profile.heal_below > 0.5, "the Shaman heals before half HP")
	_check(FIGHTER.ai_profile == null and ARCHER.ai_profile == null and SLIME.ai_profile == null,
			"the party classes and the Monster keep the shared profile")


## Every ordinary fight an encounter cell can start, each one a fight CombatManager can stage
func _test_regular_pool() -> void:
	var pool := EncounterData.regular_pool()
	var pack_ids := {}
	var sound := true
	for encounter in pool:
		pack_ids[encounter.id] = true
		var entry_ids := {}
		for entry in encounter.enemies:
			var character: CharacterDefinition = entry.get("character")
			sound = sound and character != null and character.stats != null and not entry_ids.has(entry["id"])
			entry_ids[entry["id"]] = true
		sound = sound and not encounter.is_boss and not encounter.enemies.is_empty()
	_check(pool.size() == 5 and pack_ids.size() == 5, "five regular fights, each with its own id")
	_check(sound, "each is an ordinary fight of characters with stats and distinct ids")
	_check(pool[0].id == EncounterData.slime_default().id, "the easiest is the default single-Monster encounter")
	var rng := RandomNumberGenerator.new()
	rng.seed = 179
	var alone := {}
	var full := {}
	for _draw in 200:
		alone[EncounterData.random_regular(rng, 1).id] = true
		full[EncounterData.random_regular(rng, 4).id] = true
	_check(alone.size() == 3 and not alone.has(&"shaman_pack") and not alone.has(&"mixed_pack"),
			"a lone Hero only meets the three easiest fights")
	_check(full.size() == 5, "a full party can meet all five")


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


## The endless class sheets: +1 in the damage stat and nothing else, their own HP, the story sheet's armor,
## loadout and pool, and the story sheets themselves left as they were
func _test_endless_sheets() -> void:
	var damage_stat := {
		"fighter": CharacterStats.Stat.STRENGTH, "archer": CharacterStats.Stat.DEXTERITY,
		"healer": CharacterStats.Stat.INTELLIGENCE, "mage": CharacterStats.Stat.INTELLIGENCE,
	}
	var endless_hp := {"fighter": 20, "archer": 14, "healer": 16, "mage": 12}
	for cls: String in damage_stat:
		var story: CharacterStats = load("res://entities/stats/%s.tres" % cls)
		var sheet: CharacterStats = load("res://entities/stats/endless/%s.tres" % cls)
		for stat in [CharacterStats.Stat.STRENGTH, CharacterStats.Stat.DEXTERITY, CharacterStats.Stat.INTELLIGENCE]:
			_check(sheet.modifier(stat) == (1 if stat == damage_stat[cls] else 0),
					"endless %s has +1 in its damage stat and 0 elsewhere (stat %d)" % [cls, stat])
		_check(sheet.max_hp() == endless_hp[cls], "endless %s has %d HP (got %d)" % [cls, endless_hp[cls], sheet.max_hp()])
		_check(sheet.armor == story.armor and sheet.move_range == story.move_range, "endless %s keeps armor and moves" % cls)
		_check(sheet.abilities == story.abilities and sheet.uses == story.uses, "endless %s starts with the story loadout" % cls)
		_check(sheet.pool_source == story, "endless %s offers the story pool as well as its own" % cls)
		_check(sheet.level_pool().size() == sheet.pool.size() + story.pool.size(), "endless %s level_pool is both pools" % cls)
		_check(sheet.pool.size() == 3 and sheet.pool.all(func(u: Unlockable) -> bool: return u.feat is StatBoostFeat and u.max_takes == 0),
				"endless %s's own pool is the three repeatable stat feats" % cls)
		_check(not story.pool.any(func(u: Unlockable) -> bool: return u.feat is StatBoostFeat), "story %s never offers a stat feat" % cls)
	_check(FIGHTER.strength == 3 and ARCHER.dexterity == 3 and MAGE.intelligence == 3, "the story sheets keep their stats")
	var story_of := {&"hero": FIGHTER, &"rook": ARCHER, &"vella": MAGE}
	for id: StringName in [&"hero", &"rook", &"mira", &"vella"]:
		var def := CharacterDefinition.find(id)
		_check(def != null and def.endless_stats != null, "%s has an endless sheet" % id)
		_check(def.create_member().stats == def.stats and def.create_member(true).stats == def.endless_stats,
				"%s joins on the story sheet, or the endless one when asked" % id)


## Every elemental ability has the element it should, and its status, if it has one, has the same element or none.
## The element is the ability's damage type, so most elemental abilities apply no status at all
func _test_elements() -> void:
	var expected := {
		"fireball": Element.Type.FIRE, "ray_of_frost": Element.Type.ICE, "frost_nova": Element.Type.ICE,
		"zap": Element.Type.LIGHTNING, "lightning_lance": Element.Type.LIGHTNING,
		"poison_spray": Element.Type.POISON, "spit": Element.Type.POISON, "savage_attack": Element.Type.BLEED,
		"smite": Element.Type.RADIANT, "radiance": Element.Type.RADIANT,
		"pinning_shot": Element.Type.NATURE, "gust_of_wind": Element.Type.NATURE,
		"ensnaring_shot": Element.Type.NONE, "sword": Element.Type.NONE, "bow": Element.Type.NONE,
	}
	for file in DirAccess.get_files_at("res://combat/abilities"):
		if not file.ends_with(".tres"):
			continue
		var ability := load("res://combat/abilities/" + file) as AbilityData
		var name := file.get_basename()
		if expected.has(name):
			_check(ability.element == expected[name], "%s has element %s" % [name, Element.label(expected[name])])
		if ability.status != null and ability.element != Element.Type.NONE:
			_check(ability.status.element == ability.element or ability.status.element == Element.Type.NONE,
					"%s's status is its element or none, not %s" % [name, Element.label(ability.status.element)])
	for name in ["zap", "lightning_lance", "smite", "radiance"]:
		_check(load("res://combat/abilities/%s.tres" % name).status == null, "%s is elemental damage with no status" % name)
	_check(load("res://combat/abilities/fireball.tres").status_chance == 50, "Fireball burns half the time")
	_check(load("res://combat/abilities/ensnaring_shot.tres").status.id == &"slow", "Ensnaring Shot still applies a plain Slow")
	var burning := load("res://combat/status_effects/burning.tres") as StatusEffectData
	_check(burning.hp_per_turn == -2 and burning.duration_turns == 2 and burning.is_harmful(), "Burning hurts for 2 a turn, 2 turns")
	_check(is_equal_approx(StatusEffectData.new().popup_color().r, UiDesign.GOOD.r), "a status with no element or colour keeps red or green")


## The tuning numbers: small floors that grow and stop growing, bosses rolled per floor up to a cap that grows,
## and enemies that level up and bring extra fighters
func _test_endless_config() -> void:
	var c := EndlessConfig.default()
	_check(c != null and c.start_map_size < 34, "the first endless floor is smaller than a story floor")
	_check(c.map_size(1) == 16 and c.map_size(2) == 18 and c.map_size(10) == 34, "the map grows by two every floor")
	_check(c.map_size(1000) == c.max_map_size, "and stops at the cap")
	_check(c.fight_spacing > DungeonLoader.TARGET_ENCOUNTER_SPACING, "an endless floor spaces its fights wider than a story floor")
	for depth in [1, 2, 3, 4]:
		_check(c.max_boss_count(depth) == 0 and c.boss_count(depth, 7) == 0, "floor %d can't hold a boss" % depth)
	_check(c.max_boss_count(5) == 1 and c.max_boss_count(7) == 1, "floors 5 to 7 can hold one boss")
	_check(c.max_boss_count(8) == 2 and c.max_boss_count(10) == 2 and c.max_boss_count(11) == 3,
			"then one more every three floors")
	_check(c.max_bosses == 12 and c.max_boss_count(38) == 12 and c.max_boss_count(1000) == 12, "up to 12")
	var stable := true
	var rolled := {}
	for seed_value in 200:
		var n := c.boss_count(11, seed_value)
		stable = stable and n == c.boss_count(11, seed_value)
		rolled[n] = true
	_check(stable, "the same floor seed always rolls the same count")
	_check(rolled.has(0) and rolled.has(3) and rolled.keys().all(func(n: int) -> bool: return n >= 0 and n <= 3),
			"floor 11 rolls anywhere from 0 to its cap of 3")
	_check(c.enemy_level(1) == 1 and c.enemy_level(5) == 1 and c.enemy_level(6) == 2 and c.enemy_level(11) == 3,
			"enemies gain a level every five floors")
	_check(c.level_xp[1] < PartyManager.LEVEL_XP[1] and c.level_xp[2] < PartyManager.LEVEL_XP[2],
			"endless levels come quicker than story's")
	_check(c.kill_bonus_share > 0.0, "a killing blow is worth something")
	_check(c.hp_per_level > 0 and c.armor_per_dexterity > 0 and c.intelligence_per_damage > 0, "level HP and both stat passives are on")
	_check(c.extra_enemies(1) == 0 and c.extra_enemies(5) == 0 and c.extra_enemies(6) == 1 and c.extra_enemies(11) == 2,
			"a pack gains a fighter every five floors")
	_check(c.fight_count(1) == 4 and c.fight_count(3) == 4 and c.fight_count(4) == 5 and c.fight_count(1000) == c.max_fights,
			"a floor gains a fight every three, up to the cap")
	_check(c.extra_enemies(1000) == c.max_extra_enemies, "up to the cap")
	var boss := EncounterData.endless_boss(2, 60)
	_check(boss["enemies"].size() == 2 and boss["enemies"][0]["id"] != boss["enemies"][1]["id"], "a boss floor's pack has distinct bosses")
	var plain := true
	for entry: Dictionary in boss["enemies"]:
		plain = plain and not entry.has("adds") and not entry.has("backup") and entry["xp"] == 60 and entry["phases"].size() == 3
	_check(plain, "each keeps its forms and an XP reward, but has no recruit-based adds or backup")
	_check(EncounterData.boss_stub().enemies[0].has("adds") and EncounterData.boss_stub().enemies[0].has("backup"),
			"the story boss is left as it was")


## A level 1 enemy has only its own kit. Each level above takes one card from its sheet's pool, LevelUpDraft's way:
## abilities on even levels, stat feats on odd ones, only stat feats once the abilities run out. Stats and level HP
## arrive full, and the same run always draws the same ones
func _test_enemy_leveling() -> void:
	var config := EndlessConfig.default()
	var slime := CharacterDefinition.find(&"slime")
	var base := slime.create_member()
	EnemyLeveling.apply(base, 1, EnemyLeveling.rng_for(&"slime_1", 1), config)
	_check(base.learned_abilities.is_empty() and base.feats.is_empty() and base.bonus_hp == 0
			and base.abilities == slime.stats.abilities, "a level 1 enemy learns nothing")
	# level: [abilities, stat feats]
	var counts := {2: [1, 0], 3: [1, 1], 4: [2, 1], 6: [3, 2], 9: [3, 5]}
	for level: int in counts:
		var member := slime.create_member()
		EnemyLeveling.apply(member, level, EnemyLeveling.rng_for(&"slime_1", level), config)
		_check(member.learned_abilities.size() == counts[level][0] and member.feats.size() == counts[level][1],
				"a level %d slime has %d abilities and %d stat feats (got %d and %d)"
				% [level, counts[level][0], counts[level][1], member.learned_abilities.size(), member.feats.size()])
		_check(member.feats.all(func(f: Feat) -> bool: return f is StatBoostFeat), "a level %d enemy's feats are stat feats" % level)
		_check(member.learned_abilities[0].id == &"savage_attack", "level 2 takes Savage Attack")
		@warning_ignore("integer_division")
		var level_hp := config.hp_per_level * ((level - 1) / config.enemy_levels_per_hp)
		_check(member.bonus_hp == level_hp, "a level %d enemy has %d level HP (got %d)" % [level, level_hp, member.bonus_hp])
		_check(member.hp == member.max_hp, "a level %d enemy arrives at full HP" % level)
	var strong := slime.create_member()
	EnemyLeveling.apply(strong, 9, EnemyLeveling.rng_for(&"slime_1", 9), config)
	var str_feats := strong.feats.filter(func(f: Feat) -> bool: return f.stat_bonus(CharacterStats.Stat.STRENGTH) > 0).size()
	_check(strong.max_hp == slime.stats.max_hp() + str_feats * CharacterStats.HP_PER_STRENGTH + strong.bonus_hp,
			"each +1 STR an enemy takes adds %d max HP" % CharacterStats.HP_PER_STRENGTH)
	var whirlwind := load("res://combat/abilities/whirlwind.tres") as AbilityData
	_check(strong.max_uses(whirlwind) == 1 and strong.uses_left[whirlwind] == 1, "a limited ability comes with its uses")
	_check(strong.abilities.has(whirlwind) and slime.stats.abilities.size() == 1 and slime.stats.strength == 1,
			"the enemy gets it, and the shared sheet doesn't")
	var again := slime.create_member()
	EnemyLeveling.apply(again, 9, EnemyLeveling.rng_for(&"slime_1", 9), config)
	_check(again.learned_abilities == strong.learned_abilities and again.feats == strong.feats,
			"the same run and enemy draw the same picks")
	var spitter := CharacterDefinition.find(&"spitter").create_member()
	EnemyLeveling.apply(spitter, 2, EnemyLeveling.rng_for(&"spitter_1", 2), config)
	var shaman := CharacterDefinition.find(&"shaman").create_member()
	EnemyLeveling.apply(shaman, 2, EnemyLeveling.rng_for(&"shaman_1", 2), config)
	_check(spitter.learned_abilities[0].id == &"hunters_mark" and shaman.learned_abilities[0].id == &"bless",
			"a Spitter marks and a Shaman blesses first")
	# The boss's pool opens at level 3, so its empty level 2 draw is skipped rather than ending the climb
	var boss := CharacterDefinition.find(&"boss").create_member()
	EnemyLeveling.apply(boss, 4, EnemyLeveling.rng_for(&"boss", 4), config)
	_check(boss.feats.size() == 2 and boss.feats.all(func(f: Feat) -> bool: return f is StatBoostFeat),
			"a level 4 boss takes a stat feat at levels 3 and 4 (got %d feats)" % boss.feats.size())


## A run rolls a first floor for each recruit, in range and the same from the same seed, and offers only those
## whose floor has come and who are neither in the party nor beaten
func _test_endless_run() -> void:
	var run := EndlessRun.new(12345)
	var again := EndlessRun.new(12345)
	var other := EndlessRun.new(54321)
	_check(run.recruit_floors == again.recruit_floors, "the same seed rolls the same recruit floors")
	for id in run.config.recruit_ids:
		var floor_number: int = run.recruit_floors[id]
		_check(floor_number >= run.config.earliest_recruit_floor and floor_number <= run.config.latest_recruit_floor,
				"%s turns up on floor %d, inside the window" % [id, floor_number])
	_check(run.recruit_floors != other.recruit_floors or EndlessRun.new(1).recruit_floors != EndlessRun.new(2).recruit_floors,
			"different seeds roll different floors")
	run.recruit_floors.assign({&"rook": 1, &"mira": 3, &"vella": 99})
	var floor_one: Array = run.recruitable_at(1)
	var floor_three: Array = run.recruitable_at(3)
	_check(floor_one == [&"rook"] and floor_three == [&"rook", &"mira"], "recruits wait for their floor")
	run.defeated[&"rook"] = true
	var after_loss: Array = run.recruitable_at(3)
	_check(after_loss == [&"mira"], "a beaten recruit doesn't come back")
	_check(run.recruitable_at(5).size() == 1 and run.depth == 1, "and one whose floor is far off is never offered")


func _test_ability_rules() -> void:
	_check(SWORD.max_range == 1 and not SWORD.needs_clear_line, "Sword is melee and needs no clear line")
	_check(BOW.max_range == 10 and BOW.needs_clear_line, "Bow reaches 10 tiles past nothing but units")
	_check(ZAP.max_range == 8 and ZAP.needs_clear_line, "Zap reaches 8 tiles with a clear line")
	_check(FIREBALL.cost == AbilityData.Cost.ACTION_AND_BONUS, "Fireball takes the action and the bonus action, as the rules doc says")
	_check(FIREBALL.target == AbilityData.Target.CELL and FIREBALL.area_radius == 1, "Fireball aims at a tile and hits the 3x3 around it")
	_check(POTION.cost == AbilityData.Cost.BONUS_ACTION and POTION.effect == AbilityData.Effect.HEAL, "Potion is a bonus-action heal")
	_check(POTION.target == AbilityData.Target.SELF and POTION.max_range == 0, "Potion is drunk by its user")


func _test_averages() -> void:
	_check(is_equal_approx(SWORD.average(FIGHTER), 10.0), "Fighter's Sword averages 2d6 7 + STR 3")
	_check(is_equal_approx(BOW.average(ARCHER), 8.0), "Archer's Bow averages 2d4 5 + DEX 3")
	_check(is_equal_approx(ZAP.average(MAGE), 8.5), "Mage's Zap averages 1d10 5.5 + INT 3")
	_check(is_equal_approx(FIREBALL.average(MAGE), 31.0), "Mage's Fireball averages 8d6 28 + INT 3")
	_check(is_equal_approx(POTION.average(FIGHTER), 7.0), "Potion averages 2d6 7 with no stat")
	_check(is_equal_approx(SLIME_BASH.average(SLIME), 4.5), "Slime Bash averages 1d6 3.5 + STR 1")


func _test_armor_curve() -> void:
	_check(FIGHTER.armor == 4 and ARCHER.armor == 2 and MAGE.armor == 0, "Fighter wears 4 armor, Archer 2, Mage none")
	_check(SLIME.armor == 1 and BOSS.armor == 3, "Slime has 1 armor, Boss 3")
	_check(is_equal_approx(MAGE.damage_multiplier(), 1.0), "no armor lets the whole hit through")
	var plate := CharacterStats.new()
	plate.armor = CharacterStats.ARMOR_HALVES_AT
	_check(is_equal_approx(plate.damage_multiplier(), 0.5), "armor at the midpoint halves hits")
	_check(FIGHTER.damage_taken(10) == 7, "a 10 hit on the Fighter's 4 armor lands as 7")
	_check(ARCHER.damage_taken(12) == 10, "a 12 hit on the Archer's 2 armor lands as 10")
	plate.armor = 1000
	_check(plate.damage_taken(3) == 1, "even huge armor lets 1 damage through")
	_check(plate.damage_taken(0) == 0, "a zero hit stays zero")
	var cursed := CharacterStats.new()
	cursed.armor = -5
	_check(is_equal_approx(cursed.damage_multiplier(), 1.0), "negative armor counts as none")


func _test_ability_command_lands_through_armor() -> void:
	var scene := load("res://entities/Character.tscn")
	var command := load("res://combat/commands/ability_command.gd")
	var hero: Character = scene.instantiate()
	var slime: Character = scene.instantiate()
	hero.setup(PartyMemberData.new(&"hero", "Hero", FIGHTER))
	slime.setup(PartyMemberData.new(&"slime", "Slime", SLIME), Vector2i(1, 0), false)
	hero.start_turn()

	var swing = command.new(hero, slime, SWORD)
	swing.execute()
	var expected_hp := maxi(0, SLIME.max_hp() - SLIME.damage_taken(swing.roll.total))
	_check(slime.data.hp == expected_hp, "a Sword hit lands on the Slime after its armor")

	hero.apply_damage(15)
	var drink = command.new(hero, hero, POTION)
	drink.execute()
	_check(hero.data.hp == mini(24, 9 + drink.roll.total), "a potion heals the full roll, untouched by armor")
	_check(hero.data.uses_left[POTION] == 1, "drinking spends one of the Fighter's two potions")
	hero.free()
	slime.free()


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


func _test_roll_distribution() -> void:
	var two_d6 := Roll.distribution(2, 6)
	_check(two_d6.size() == 11, "2d6 has 11 possible sums")
	_check(is_equal_approx(two_d6[5], 6.0 / 36.0) and is_equal_approx(two_d6[0], 1.0 / 36.0), "2d6 rolls 7 in 6 of 36 ways, 2 in 1")
	var eight_d6 := Roll.distribution(8, 6)
	var total := 0.0
	var mean := 0.0
	for i in eight_d6.size():
		total += eight_d6[i]
		mean += eight_d6[i] * (8 + i)
	_check(eight_d6.size() == 41 and is_equal_approx(total, 1.0), "8d6 chances cover 8 through 48 and sum to 1")
	_check(is_equal_approx(mean, Roll.average(8, 6)), "8d6 chances agree with the average")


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


func _test_turn_order_ties_keep_spawn_order() -> void:
	var scene := load("res://entities/Character.tscn")
	var queue_script := load("res://combat/turn_queue.gd")
	var hero: Character = scene.instantiate()
	var slime: Character = scene.instantiate()
	var archer: Character = scene.instantiate()
	hero.setup(PartyMemberData.new(&"hero", "Hero", FIGHTER))
	slime.setup(PartyMemberData.new(&"slime", "Slime", SLIME), Vector2i.ZERO, false)
	archer.setup(PartyMemberData.new(&"rook", "Rook", ARCHER))
	hero.initiative = 10
	slime.initiative = 10
	archer.initiative = 15
	var combatants: Array[Character] = [hero, slime, archer]
	for _i in 20:
		var queue = queue_script.new(combatants)
		var order := [queue.next_actor(), queue.next_actor(), queue.next_actor()]
		_check(order == [archer, hero, slime], "highest initiative goes first and ties keep spawn order")
	hero.free()
	slime.free()
	archer.free()


func _test_combat_loop_still_runs() -> void:
	var scene := load("res://common/scenes/main.tscn") as PackedScene
	_check(scene != null and scene.can_instantiate(), "rules tests require a loadable main scene")
	if scene == null or not scene.can_instantiate():
		return
	var main := scene.instantiate()
	_check(main != null, "rules tests could instantiate the main scene")
	if main == null:
		return
	var combat := main.get_node_or_null("Combat")
	var runner := main.get_node_or_null("DialogueRunner")
	var bus := _tree.root.get_node_or_null("EventBus")
	var game := _tree.root.get_node_or_null("GameManager")
	var party := _tree.root.get_node_or_null("PartyManager")
	var dependencies_loaded := (main.has_method("_on_encounter_started")
			and combat != null and combat.has_method("start_battle")
			and runner != null and runner.has_method("request_talk")
			and bus != null and bus.has_signal("encounter_started")
			and game != null and game.has_method("load_dungeon")
			and party != null and party.has_method("reset"))
	_check(dependencies_loaded, "rules tests require Main, Combat, DialogueRunner and gameplay autoloads")
	if not dependencies_loaded:
		main.free()
		return
	_tree.root.add_child(main)
	# Run the party through the AI regardless of the shipped scene settings.
	var hud := main.get_node_or_null(^"UI/CombatHud")
	if hud != null:
		hud.drive_player_turns = false
	combat.auto_play_party = true
	combat.pace_to_animations = false
	await _tree.process_frame
	game.change_state(game.State.EXPLORATION)
	var outcome := []
	bus.combat_ended.connect(func(won: bool) -> void: outcome.append(won))
	bus.encounter_started.emit({})
	var waited := 0.0
	while outcome.is_empty() and waited < 20.0:
		await _tree.process_frame
		waited += 1.0 / 60.0
	_check(outcome == [true], "the starting Fighter still beats the default Slime")
	var winner: PartyMemberData = party.members[0]
	_check(game.current_state == game.State.EXPLORATION and winner.hp == winner.max_hp,
			"a win heals the party and goes back to exploring")

	runner.request_talk(&"rook")
	runner.choose_recruit()
	var rook: PartyMemberData = party.members[-1]
	_check(rook.id == &"rook" and rook.stats == ARCHER, "recruiting Rook adds an Archer")
	_check(winner.xp > 0 and rook.xp == floori(winner.xp * party.RECRUIT_XP_SHARE),
			"Rook joins with a quarter of the hero's %d XP, got %d" % [winner.xp, rook.xp])

	var hero: PartyMemberData = party.members[0]
	hero.spend_use(POTION)
	hero.spend_use(POTION)
	rook.spend_use(POTION)
	game.load_dungeon(DungeonData.new())
	_check(hero.uses_left[POTION] == 2 and rook.uses_left[POTION] == 1, "loading a new dungeon restocks every member's potions")

	# The fight a conversation starts, built by WorldEntities when the talk ends
	var hostile := EncounterData.character_stub(&"mira")
	var hostile_mira: Dictionary = hostile.enemies[0] if hostile != null and not hostile.enemies.is_empty() else {}
	var definition := hostile_mira.get("character") as CharacterDefinition
	_check(definition != null and definition.stats == CharacterDefinition.find(&"mira").stats,
			"a hostile NPC fights with the class it would join as")
	_check(hostile_mira.get("xp") == party.NPC_FIGHT_XP,
			"and is worth NPC_FIGHT_XP, not its class sheet's xp_value")

	# In endless mode, at the level its floor's packs have reached and on the sheet it would join on
	game.endless = EndlessRun.new(179)
	game.endless.depth = 7
	var world := main.get_node("World/WorldEntities")
	var endless_spec: EncounterData = world._npc_fight_spec(&"rook")
	var endless_entry: Dictionary = endless_spec.enemies[0] if endless_spec != null else {}
	_check(int(endless_entry.get("level", 1)) == game.endless.config.enemy_level(7),
			"an endless NPC fight on floor 7 is at that floor's enemy level")
	var hostile_rook: PartyMemberData = combat._member_from_spec(endless_entry) if not endless_entry.is_empty() else null
	_check(hostile_rook != null and hostile_rook.stats == CharacterDefinition.find(&"rook").endless_stats,
			"and fights on the endless sheet it would join on")
	_check(hostile_rook != null and hostile_rook.learned_abilities.size() + hostile_rook.feats.size() == 2,
			"with a pick for each level above 1")
	game.endless = null
	main.queue_free()
