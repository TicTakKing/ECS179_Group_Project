class_name SplinterFeat
extends Feat
## A Bow hit splashes half its damage onto one enemy next to the target


func after_hit(ctx: AbilityContext) -> void:
	if ctx.ability.id != &"bow" or ctx.amount <= 0:
		return
	var nearby := neighbours(ctx.fighters, ctx.target.cell, ctx.target.is_player_side, ctx.target)
	if not nearby.is_empty():
		ctx.hit(nearby[0], maxi(1, ctx.amount / 2))
