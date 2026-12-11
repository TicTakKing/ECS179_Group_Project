class_name ShatterFeat
extends Feat
## Damage on a Freezing target (Ray of Frost, Frost Nova) stuns it and ends the Freezing

const STUN := preload("res://combat/status_effects/stun.tres")


func after_hit(ctx: AbilityContext) -> void:
	# Against the statuses from before the hit, so Ray of Frost's own Freezing can't set it off. Removed
	# after the status step, so a Freezing that Ray of Frost just refreshed goes too
	if ctx.ability.effect != AbilityData.Effect.DAMAGE or ctx.amount <= 0 or ctx.target.is_knocked_out() \
			or not ctx.statuses_before.has(&"freezing"):
		return
	ctx.target.status_effects = ctx.target.status_effects.filter(
		func(e: StatusEffectData) -> bool: return e.id != &"freezing")
	ctx.target.apply_status(STUN)
