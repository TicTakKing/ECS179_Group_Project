class_name CharacterStats
extends Resource
## Base numbers for one kind of unit, shared by party members and enemies alike

enum Stat { NONE, STRENGTH, DEXTERITY, INTELLIGENCE }

## Max HP gained per point of STR
const HP_PER_STRENGTH := 2
## Short names the dice overlay labels and colors rolls by
const STAT_LABELS := {
	Stat.NONE: &"",
	Stat.STRENGTH: &"STR",
	Stat.DEXTERITY: &"DEX",
	Stat.INTELLIGENCE: &"INT",
}

## Archetype name, like Fighter or Slime
@export var display_name := ""
## Max HP before STR adds to it
@export var base_hp := 10
## D&D-style modifiers added to rolls
@export var strength := 0
@export var dexterity := 0
@export var intelligence := 0
## Grid steps per turn
@export var move_range := 4
@export var abilities: Array[AbilityData] = []
## Uses per dungeon for limited abilities, abilities left out are unlimited
@export var uses: Dictionary[AbilityData, int] = {}


func max_hp() -> int:
	return maxi(1, base_hp + strength * HP_PER_STRENGTH)


func modifier(stat: Stat) -> int:
	match stat:
		Stat.STRENGTH:
			return strength
		Stat.DEXTERITY:
			return dexterity
		Stat.INTELLIGENCE:
			return intelligence
	return 0
