class_name OverflowFeat
extends Feat
## A heal that overflows by 3 or more gives the target Shield instead of wasting it

const SHIELD := preload("res://combat/status_effects/shield.tres")


func after_hit(ctx: AbilityContext) -> void:
	if ctx.ability.effect == AbilityData.Effect.HEAL and ctx.roll.total + ctx.bonus - ctx.amount >= 3:
		ctx.target.apply_status(SHIELD)
