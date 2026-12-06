class_name EncounterData
extends RefCounted
## Normalized encounter payload for EventBus.encounter_started / boss fights.

## Class sheets, kept for encounters that list "stats" directly.
const SLIME := preload("res://entities/stats/slime.tres")
const BOSS := preload("res://entities/stats/boss.tres")
## Character files. An enemy entry can be {"character": <CharacterDefinition>} instead of id/name/stats.
const SLIME_CHARACTER := preload("res://entities/characters/slime.tres")
const BOSS_CHARACTER := preload("res://entities/characters/boss.tres")
const SPITTER_CHARACTER := preload("res://entities/characters/spitter.tres")
const SHAMAN_CHARACTER := preload("res://entities/characters/shaman.tres")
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


## A mixed encounter balanced for a solo hero.
static func spitter_pack() -> EncounterData:
	return pack(&"spitter_pack", [SLIME_CHARACTER, SPITTER_CHARACTER])


## The ordinary fights an encounter cell can start, easiest first by how much HP they cost a lone Hero
static func regular_pool() -> Array[EncounterData]:
	return [
		slime_default(),
		pack(&"monster_pair", [SLIME_CHARACTER, SLIME_CHARACTER]),
		spitter_pack(),
		pack(&"mixed_pack", [SLIME_CHARACTER, SPITTER_CHARACTER, SHAMAN_CHARACTER]),
		# The one a lone Hero can lose, 3 of 20 AI fights, since the Shaman keeps mending the Monsters
		pack(&"shaman_pack", [SLIME_CHARACTER, SLIME_CHARACTER, SHAMAN_CHARACTER]),
	]


## A fight from the pool for a party of party_size, which meets the harder ones only once it has company
## A lone Hero draws from the first three, and each member after opens one more
static func random_regular(rng: RandomNumberGenerator, party_size: int) -> EncounterData:
	var pool := regular_pool()
	return pool[rng.randi_range(0, clampi(party_size + 2, 1, pool.size()) - 1)]


## An ordinary fight against characters, each entry's id numbered after its character's
static func pack(pack_id: StringName, characters: Array) -> EncounterData:
	var entries: Array[Dictionary] = []
	for i in characters.size():
		entries.append({"id": StringName("%s_%d" % [characters[i].id, i + 1]), "character": characters[i]})
	return EncounterData.new(pack_id, entries, false)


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
			# Called only when the party recruited all three, so a full party still has a fight
			# Five: a full party wins 36 of 48 AI fights, against 24 of 24 with three and 8 of 24 with six
			"backup": [
				{"id": &"backup_1", "character": SPITTER_CHARACTER},
				{"id": &"backup_2", "character": SHAMAN_CHARACTER},
				{"id": &"backup_3", "character": SLIME_CHARACTER},
				{"id": &"backup_4", "character": SPITTER_CHARACTER},
				{"id": &"backup_5", "character": SLIME_CHARACTER},
			],
		}],
		true,
	)
