class_name AceFeat
extends Feat
## Each turn in a row that ends with a knockout adds 1 damage to the next turn's first attack, stacking
##
## Memory is { streak, killed, armed, roll }: `killed` is this turn's knockout, `streak` the turns in a row that
## had one before this turn, `armed` what this turn's first attack adds, and `roll` the cast that spent it.


func on_turn_start(owner: Character, _fighters: Array[Character]) -> void:
	var mem := _memory(owner)
	mem["streak"] = int(mem["streak"]) + 1 if mem["killed"] else 0
	mem["killed"] = false
	mem["armed"] = mem["streak"]
	mem["roll"] = null


func on_knockout(ctx: AbilityContext) -> void:
	if ctx.target.is_player_side != ctx.actor.is_player_side:
		_memory(ctx.actor)["killed"] = true


func modify_roll(ctx: AbilityContext) -> void:
	if ctx.ability.effect != AbilityData.Effect.DAMAGE or ctx.target.is_player_side == ctx.actor.is_player_side:
		return
	var mem := _memory(ctx.actor)
	if int(mem["armed"]) <= 0:
		return
	# The first damaging cast claims the bonus. An area rolls once, so every target of that cast gets it
	if mem["roll"] == null:
		mem["roll"] = ctx.roll
	if mem["roll"] == ctx.roll:
		ctx.bonus += int(mem["armed"])


func _memory(owner: Character) -> Dictionary:
	return owner.feat_memory.get_or_add(id, {"streak": 0, "killed": false, "armed": 0, "roll": null})
