class_name SniperFeat
extends Feat
## +2 damage against a target 6 or more cells away


func modify_roll(ctx: AbilityContext) -> void:
	if ctx.ability.effect == AbilityData.Effect.DAMAGE and PathGrid.distance(ctx.actor.cell, ctx.target.cell) >= 6:
		ctx.bonus += 2
