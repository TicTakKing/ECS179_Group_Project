class_name EncounterData
extends RefCounted
## Normalized encounter payload for EventBus.encounter_started / boss fights.

const SLIME := preload("res://entities/stats/slime.tres")
const BOSS := preload("res://entities/stats/boss.tres")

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


static func from_dict(data: Dictionary) -> EncounterData:
	return EncounterData.new(
		data.get("id", &""),
		data.get("enemies", []),
		bool(data.get("is_boss", false)),
	)


static func slime_default() -> EncounterData:
	return EncounterData.new(
		&"slime_pack",
		[{"id": &"slime_1", "name": "Slime", "stats": SLIME}],
		false,
	)


static func boss_stub() -> EncounterData:
	return EncounterData.new(
		&"boss",
		[{"id": &"boss", "name": "Boss", "stats": BOSS}],
		true,
	)
