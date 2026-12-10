class_name EnemyLeveling
extends RefCounted
## Teaches an enemy the abilities its class sheet unlocks as it levels, for endless mode's deeper floors.
## An enemy sheet's `pool` holds ability Unlockables the same way a party class does, so the draw is
## LevelUpDraft's own: min_level, requires and weights all apply. Enemies take abilities only, no feats,
## so the AI never has to value a hidden bonus


## Level 1 changes nothing. Every level above it is one pick, drawn from rng so the same seed always gives
## the same enemy, and a retry meets the one it lost to
static func apply(member: PartyMemberData, level: int, rng: RandomNumberGenerator) -> void:
	for _step in maxi(level, 1) - 1:
		var offered := LevelUpDraft.offers(member, rng, 1)
		if offered.is_empty() or offered[0].ability == null:
			return
		var pick := offered[0]
		member.learned_abilities.append(pick.ability)
		if pick.uses > 0:
			member.learned_uses[pick.ability] = pick.uses
			member.uses_left[pick.ability] = pick.uses


## The seeded draw for one enemy of a run: the same run, enemy and level always roll the same
static func rng_for(id: StringName, level: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([PartyManager.run_seed, id, level])
	return rng
