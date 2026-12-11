class_name LuckyFeat
extends Feat
## Once per turn, a roll below average gets +2


func on_turn_start(owner: Character, _fighters: Array[Character]) -> void:
	owner.feat_memory.erase(id)


func modify_roll(ctx: AbilityContext) -> void:
	if ctx.ability.effect == AbilityData.Effect.NONE or ctx.actor.feat_memory.has(id):
		return
	if ctx.roll.total < ctx.ability.average(ctx.actor.data.stats):
		ctx.actor.feat_memory[id] = true
		ctx.bonus += 2
