class_name MomentumFeat
extends Feat
## A knockout gives back the bonus action, once per turn


func on_turn_start(owner: Character, _fighters: Array[Character]) -> void:
	owner.feat_memory.erase(id)


func on_knockout(ctx: AbilityContext) -> void:
	if ctx.actor.feat_memory.has(id) or ctx.target.is_player_side == ctx.actor.is_player_side:
		return
	ctx.actor.feat_memory[id] = true
	ctx.actor.has_bonus_action = true
