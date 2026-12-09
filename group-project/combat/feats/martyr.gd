class_name MartyrFeat
extends Feat
## Mend on an ally also heals the owner for half as much


func after_hit(ctx: AbilityContext) -> void:
	if ctx.ability.id == &"mend" and ctx.target != ctx.actor and ctx.amount > 0:
		ctx.heal(ctx.actor, maxi(1, ctx.amount / 2))
