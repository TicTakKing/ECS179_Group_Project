class_name GuardianAngelFeat
extends Feat
## A heal on an ally below 25% HP also gives them Shield

const SHIELD := preload("res://combat/status_effects/shield.tres")


func after_hit(ctx: AbilityContext) -> void:
	if ctx.ability.effect == AbilityData.Effect.HEAL and ctx.amount > 0 \
			and ctx.hp_before < ctx.target.data.max_hp * 0.25:
		ctx.target.apply_status(SHIELD)
