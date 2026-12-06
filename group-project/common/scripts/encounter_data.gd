class_name EncounterData
extends RefCounted
## Normalized encounter payload for EventBus.encounter_started / boss fights.

## Class sheets, kept for encounters that list "stats" directly.
const SLIME := preload("res://entities/stats/slime.tres")
const BOSS := preload("res://entities/stats/boss.tres")
## Character files. An enemy entry can be {"character": <CharacterDefinition>} instead of id/name/stats.
const SLIME_CHARACTER := preload("res://entities/characters/slime.tres")
const BOSS_CHARACTER := preload("res://entities/characters/boss.tres")
## The recruitable NPCs, who fight beside the boss when the party didn't take them on
const ROOK_CHARACTER := preload("res://entities/characters/rook.tres")
const MIRA_CHARACTER := preload("res://entities/characters/mira.tres")
const VELLA_CHARACTER := preload("res://entities/characters/vella.tres")
## The boss's forms after its first, which is boss.tres as its character file names
const BOSS_ARCHER := preload("res://entities/stats/boss_archer.tres")
const BOSS_MAGE := preload("res://entities/stats/boss_mage.tres")
const BOSS_HEALER := preload("res://entities/stats/boss_healer.tres")

var id: StringName = &""
var is_boss: bool = false
var enemies: Array[Dictionary] = []


func _init(
	p_id: StringName = &"",
	p_enemies: Array = [],
	p_is_boss: bool = false,
) -> void:
	id = p_id
	is_boss = p_is_boss
	for entry in p_enemies:
		enemies.append(entry)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"is_boss": is_boss,
		"enemies": enemies,
	}


static func slime_default() -> EncounterData:
	return EncounterData.new(
		&"slime_pack",
		[{"id": &"slime_1", "character": SLIME_CHARACTER}],
		false,
	)


static func boss_stub() -> EncounterData:
	return EncounterData.new(
		&"boss",
		[{
			"id": &"boss",
			"character": BOSS_CHARACTER,
			# The changeling takes a party member's form at each threshold, keeping its share of HP (#56)
			"phases": [
				{"below": 0.75, "stats": BOSS_ARCHER},
				{"below": 0.5, "stats": BOSS_MAGE},
				{"below": 0.25, "stats": BOSS_HEALER},
			],
			# Whoever the party didn't recruit joins it at half HP
			"adds_at": 0.5,
			"adds": [
				{"id": &"rook", "character": ROOK_CHARACTER, "unless_recruited": true},
				{"id": &"mira", "character": MIRA_CHARACTER, "unless_recruited": true},
				{"id": &"vella", "character": VELLA_CHARACTER, "unless_recruited": true},
			],
		}],
		true,
	)
