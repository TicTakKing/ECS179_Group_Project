class_name BlessedStrikesFeat
extends Feat
## Smite heals the owner's most wounded ally for half the damage it dealt


func after_hit(ctx: AbilityContext) -> void:
	if ctx.ability.id != &"smite" or ctx.amount <= 0:
		return
	var wounded: Character = null
	for fighter in ctx.fighters:
		if not is_instance_valid(fighter) or fighter.is_player_side != ctx.actor.is_player_side \
				or fighter.is_knocked_out() or fighter.data.hp >= fighter.data.max_hp:
			continue
		if wounded == null or _share(fighter) < _share(wounded):
			wounded = fighter
	if wounded != null:
		ctx.heal(wounded, maxi(1, ctx.amount / 2))


func _share(fighter: Character) -> float:
	return float(fighter.data.hp) / fighter.data.max_hp
