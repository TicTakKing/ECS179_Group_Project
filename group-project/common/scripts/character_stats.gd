class_name CharacterStats
extends Resource
## Base numbers for one kind of unit, shared by party members and enemies alike

enum Stat { NONE, STRENGTH, DEXTERITY, INTELLIGENCE }

## Max HP gained per point of STR
const HP_PER_STRENGTH := 2
## Armor that halves incoming damage, the curve's midpoint: 5 takes a third off, 20 two thirds
const ARMOR_HALVES_AT := 10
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
## Shrinks incoming hits along a curve rather than blocking them, see damage_taken
@export var armor := 0
@export var abilities: Array[AbilityData] = []
## Uses per dungeon for limited abilities, abilities left out are unlimited
@export var uses: Dictionary[AbilityData, int] = {}
## How a fighter of this class weighs its options when the AI plays it, null for the shared default
@export var ai_profile: AIProfile
## Artwork to mount when a fighter takes this form mid-battle.
@export var form_visual: PackedScene
## Prefix for boss transitions
@export var form_anim_prefix: StringName
## What this class can learn on level-up
@export var pool: Array[Unlockable] = []
## Another sheet whose pool this one offers as well, so a variant sheet (the endless-mode ones)
## adds its own cards without copying the original's
@export var pool_source: CharacterStats
## XP the party shares out for defeating one of these
@export var xp_value := 10


## Every card this class can be offered: its own pool, then the pool_source's
func level_pool() -> Array[Unlockable]:
	var out: Array[Unlockable] = pool.duplicate()
	if pool_source != null:
		out.append_array(pool_source.level_pool())
	return out


func max_hp() -> int:
	return maxi(1, base_hp + strength * HP_PER_STRENGTH)


## Share of a hit that gets through armor, falling off so each point helps less but nothing becomes immune
func damage_multiplier(armor_bonus := 0) -> float:
	return ARMOR_HALVES_AT / float(ARMOR_HALVES_AT + maxi(armor + armor_bonus, 0))

## Damage this unit takes from a hit of raw, at least 1 so every landed hit counts
func damage_taken(raw: int, armor_bonus := 0) -> int:
	if raw <= 0:
		return 0
	return maxi(1, roundi(raw * damage_multiplier(armor_bonus)))

func modifier(stat: Stat) -> int:
	match stat:
		Stat.STRENGTH:
			return strength
		Stat.DEXTERITY:
			return dexterity
		Stat.INTELLIGENCE:
			return intelligence
	return 0
