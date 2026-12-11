class_name ArcaneRecoveryFeat
extends Feat
## A spell knockout regains one use of a spent limited ability, once per fight


func on_knockout(ctx: AbilityContext) -> void:
	if ctx.ability.stat != CharacterStats.Stat.INTELLIGENCE or ctx.actor.feat_memory.has(id) \
			or ctx.target.is_player_side == ctx.actor.is_player_side:
		return
	var member := ctx.actor.data
	for ability in member.abilities:
		var most := member.max_uses(ability)
		if most != PartyMemberData.UNLIMITED and member.uses_left.get(ability, most) < most:
			member.uses_left[ability] += 1
			ctx.actor.feat_memory[id] = true
			return
