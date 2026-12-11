class_name RelentlessMarkFeat
extends Feat
## Damage on a Marked target refreshes the Mark

const MARKED := preload("res://combat/status_effects/marked.tres")


func after_hit(ctx: AbilityContext) -> void:
	if ctx.ability.effect == AbilityData.Effect.DAMAGE and ctx.amount > 0 and not ctx.target.is_knocked_out() \
			and ctx.statuses_before.has(&"marked"):
		ctx.target.apply_status(MARKED)
