class_name EnemyLeveling
extends RefCounted
## Levels an enemy up for endless mode's deeper floors. An enemy sheet's `pool` holds Unlockables the same way a
## party class does, so the draw is LevelUpDraft's own: min_level, requires and weights all apply. Picks alternate,
## abilities on even levels and +1 stat feats on odd ones, taking the other kind when one runs out. Stat feats feed
## the stat passives (STR max HP, and in endless DEX armor and INT damage), and every enemy_levels_per_hp levels
## adds hp_per_level max HP


## Level 1 changes nothing. Every level above it is one pick, drawn from rng so the same seed always gives
## the same enemy, and a retry meets the one it lost to
static func apply(member: PartyMemberData, level: int, rng: RandomNumberGenerator, config: EndlessConfig = null) -> void:
	if config == null:
		config = EndlessConfig.default()
	# Drawn for each level in turn, so a level whose pool has nothing yet is skipped rather than ending the climb
	for step_level in range(2, maxi(level, 1) + 1):
		var offered := LevelUpDraft.offers(member, rng, 1, step_level)
		if offered.is_empty():
			continue
		var pick := offered[0]
		if pick.ability != null:
			member.learned_abilities.append(pick.ability)
			if pick.uses > 0:
				member.learned_uses[pick.ability] = pick.uses
				member.uses_left[pick.ability] = pick.uses
		else:
			member.feats.append(pick.feat)
	@warning_ignore("integer_division")
	member.bonus_hp += config.hp_per_level * ((maxi(level, 1) - 1) / maxi(config.enemy_levels_per_hp, 1))
	# The member was made at its sheet's HP, so the STR feats' and level HP arrive full
	member.hp = member.max_hp


## The seeded draw for one enemy of a run: the same run, enemy and level always roll the same
static func rng_for(id: StringName, level: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([PartyManager.run_seed, id, level])
	return rng
