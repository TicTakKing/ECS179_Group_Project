class_name CleavingBlowFeat
extends Feat
## A melee knockout swings 1d6 + STR at another enemy next to the one that fell


func on_knockout(ctx: AbilityContext) -> void:
	if not ctx.ability.is_melee() or ctx.ability.effect != AbilityData.Effect.DAMAGE:
		return
	var nearby := neighbours(ctx.fighters, ctx.target.cell, ctx.target.is_player_side, ctx.target)
	if not nearby.is_empty():
		ctx.hit(nearby[0], maxi(1, ctx.rng.randi_range(1, 6) + ctx.actor.data.stats.strength))
