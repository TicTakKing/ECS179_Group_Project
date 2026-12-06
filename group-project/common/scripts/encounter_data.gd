class_name EncounterData
extends RefCounted
## Normalized encounter payload for EventBus.encounter_started / boss fights.

## Class sheets, kept for encounters that list "stats" directly.
const SLIME := preload("res://entities/stats/slime.tres")
const BOSS := preload("res://entities/stats/boss.tres")
## Character files. An enemy entry can be {"character": <CharacterDefinition>} instead of id/name/stats.
const SLIME_CHARACTER := preload("res://entities/characters/slime.tres")
const BOSS_CHARACTER := preload("res://entities/characters/boss.tres")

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
			# Two slimes join once the boss is down to half HP (#56)
			"adds_at": 0.5,
			"adds": [
				{"id": &"boss_slime_1", "character": SLIME_CHARACTER},
				{"id": &"boss_slime_2", "character": SLIME_CHARACTER},
			],
		}],
		true,
	)
