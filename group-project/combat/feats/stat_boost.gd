class_name StatBoostFeat
extends Feat
## +1 to a stat, for as many times as the member takes it. Read through PartyMemberData.modifier(),
## so it adds to rolls of that stat, to initiative (DEX) and to max HP (STR, 2 per point)

@export var stat := CharacterStats.Stat.STRENGTH
@export var amount := 1


func stat_bonus(for_stat: CharacterStats.Stat) -> int:
	return amount if for_stat == stat else 0
