class_name RiposteFeat
extends Feat
## When hit by a melee ability, strike back for 1d4 + STR, once between the owner's turns


func on_turn_start(owner: Character, _fighters: Array[Character]) -> void:
	owner.feat_memory.erase(id)


func on_hit_taken(ctx: AbilityContext) -> void:
	var owner := ctx.target
	if not ctx.ability.is_melee() or owner.is_knocked_out() or ctx.actor.is_knocked_out() \
			or owner.feat_memory.has(id):
		return
	owner.feat_memory[id] = true
	ctx.hit(ctx.actor, maxi(1, ctx.rng.randi_range(1, 4) + owner.data.stats.strength))
