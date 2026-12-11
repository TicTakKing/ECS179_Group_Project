class_name Feat
extends Resource
## A passive pick that hooks into abilities. Each feat is a script extending this, plus a .tres in combat/feats/
## Feat resources are shared by everyone who picks them: keep per-fighter memory in Character.feat_memory
##
## For each target of an ability, in order: the user's modify_roll, the amount lands, the status
## (on_status_applied), the user's after_hit, the target's on_hit_taken, then the user's on_knockout.
## Damage that bypasses an ability runs no hooks (poison ticks, a feat's own splash), so feats can't chain

@export var id: StringName
@export var display_name := ""
@export_multiline var description := ""


## Added to the owner's STR, DEX or INT while they have this feat, for +1 stat feats.
## Read through PartyMemberData.modifier(), so rolls, initiative, HP and tooltips all follow
func stat_bonus(_stat: CharacterStats.Stat) -> int:
	return 0


## Change this target's result before it lands, e.g. ctx.bonus += 3
func modify_roll(_ctx: AbilityContext) -> void:
	pass


## The chance, in percent, that the owner's ability puts `effect` on ctx.target, before it is rolled.
## Return the chance to roll against: the base `chance` plus whatever the feat adds. Over 100 counts as 100
func modify_status_chance(_ctx: AbilityContext, _effect: StatusEffectData, chance: int) -> int:
	return chance


## The owner's ability put a status on ctx.target
func on_status_applied(_ctx: AbilityContext, _effect: StatusEffectData) -> void:
	pass


## The owner's hit or heal landed: ctx.amount is what got through
func after_hit(_ctx: AbilityContext) -> void:
	pass


## The owner's ability knocked ctx.target out
func on_knockout(_ctx: AbilityContext) -> void:
	pass


## Someone's damage landed on the owner, who is ctx.target
func on_hit_taken(_ctx: AbilityContext) -> void:
	pass


## The owner's turn is starting, after its moves and actions are handed out
func on_turn_start(_owner: Character, _fighters: Array[Character]) -> void:
	pass


## Living fighters on side's team one step from cell, other than except
static func neighbours(fighters: Array[Character], cell: Vector2i, player_side: bool, except: Character = null) -> Array[Character]:
	var out: Array[Character] = []
	for fighter in fighters:
		if is_instance_valid(fighter) and fighter != except and fighter.is_player_side == player_side \
				and not fighter.is_knocked_out() and PathGrid.distance(fighter.cell, cell) == 1:
			out.append(fighter)
	return out
