class_name JuggernautFeat
extends Feat
## +1 damage per 2 steps walked this turn, on a melee hit. Charge and the walk-in make this a build


func modify_roll(ctx: AbilityContext) -> void:
	if ctx.ability.is_melee() and ctx.ability.effect == AbilityData.Effect.DAMAGE:
		ctx.bonus += floori(ctx.actor.steps_walked() / 2.0)
