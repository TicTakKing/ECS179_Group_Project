class_name SteadyAimFeat
extends Feat
## +1d4 damage when the owner hasn't moved this turn


func modify_roll(ctx: AbilityContext) -> void:
	if ctx.ability.effect == AbilityData.Effect.DAMAGE and ctx.actor.steps_walked() == 0:
		ctx.bonus += ctx.rng.randi_range(1, 4)
