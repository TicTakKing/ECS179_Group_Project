class_name OpportunistFeat
extends Feat
## +1d6 damage against a target that has any status


func modify_roll(ctx: AbilityContext) -> void:
	if ctx.ability.effect == AbilityData.Effect.DAMAGE and not ctx.statuses_before.is_empty():
		ctx.bonus += ctx.rng.randi_range(1, 6)
