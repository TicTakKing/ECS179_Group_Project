class_name SkirmisherFeat
extends Feat
## A damaging hit gives 2 more moves this turn, once per turn

const EXTRA_MOVES := 2


func on_turn_start(owner: Character, _fighters: Array[Character]) -> void:
	owner.feat_memory.erase(id)


func after_hit(ctx: AbilityContext) -> void:
	if ctx.ability.effect != AbilityData.Effect.DAMAGE or ctx.amount <= 0 or ctx.actor.feat_memory.has(id):
		return
	ctx.actor.feat_memory[id] = true
	ctx.actor.moves_left += EXTRA_MOVES
	ctx.actor.turn_moves += EXTRA_MOVES
