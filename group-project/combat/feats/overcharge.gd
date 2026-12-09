class_name OverchargeFeat
extends Feat
## A Zap that rolls its highest face arcs 1d10 to the nearest other enemy within 3 cells

const ARC_REACH := 3


func after_hit(ctx: AbilityContext) -> void:
	if ctx.ability.id != &"zap" or ctx.amount <= 0 or ctx.roll.faces.is_empty() \
			or ctx.roll.faces[0] != ctx.roll.sides:
		return
	var nearest: Character = null
	for fighter in ctx.fighters:
		if not is_instance_valid(fighter) or fighter == ctx.target or fighter.is_knocked_out() \
				or fighter.is_player_side != ctx.target.is_player_side:
			continue
		var steps := PathGrid.distance(fighter.cell, ctx.target.cell)
		if steps <= ARC_REACH and (nearest == null or steps < PathGrid.distance(nearest.cell, ctx.target.cell)):
			nearest = fighter
	if nearest != null:
		ctx.hit(nearest, ctx.rng.randi_range(1, 10))
