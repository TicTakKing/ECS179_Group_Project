class_name IronStomachFeat
extends Feat
## Health Potions heal 2 more and cure Poison


func modify_roll(ctx: AbilityContext) -> void:
	if ctx.ability.id == &"health_potion":
		ctx.bonus += 2


func after_hit(ctx: AbilityContext) -> void:
	if ctx.ability.id == &"health_potion":
		ctx.target.status_effects = ctx.target.status_effects.filter(
			func(e: StatusEffectData) -> bool: return e.id != &"poison")
