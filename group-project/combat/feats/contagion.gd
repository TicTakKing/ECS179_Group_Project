class_name ContagionFeat
extends Feat
## Knocking out a Poisoned enemy poisons the enemies next to it

const POISON := preload("res://combat/status_effects/poison.tres")


func on_knockout(ctx: AbilityContext) -> void:
	if not ctx.statuses_before.has(&"poison"):
		return
	for foe in neighbours(ctx.fighters, ctx.target.cell, ctx.target.is_player_side, ctx.target):
		foe.apply_status(POISON)
