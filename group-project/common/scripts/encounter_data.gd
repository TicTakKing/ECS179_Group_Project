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
## Set only for a fight that starts on the dungeon grid, where the party is already standing
## (#185). Every arena caller leaves these alone and `to_dict()` leaves them out of the
## payload, so the fight runs on the fixed rows as it always has.
var in_place: bool = false
## One cell per `PartyManager.members` entry, in that order.
var party_cells: Array[Vector2i] = []
## Cells nobody in the fight may be placed on or called onto: the NPCs and the hostiles that
## were not pulled into this fight.
var blocked_cells: Array[Vector2i] = []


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
	var payload := {
		"id": id,
		"is_boss": is_boss,
		"enemies": enemies,
	}
	# Absent rather than empty: the arena payload is still the three keys it has always been,
	# so nothing downstream has to tell "no cells" from "cells I could not read".
	if in_place:
		payload["in_place"] = true
	if not party_cells.is_empty():
		payload["party_cells"] = party_cells
	if not blocked_cells.is_empty():
		payload["blocked_cells"] = blocked_cells
	return payload


## Pins a payload to the cells its fighters are already standing on, for `WorldEntities` to
## call on the dict it was about to emit. `party` lines up with `PartyManager.members` and
## `enemies_at` with the payload's own `enemies`, each entry getting a `cell`.
##
## Returns a new payload and copies every enemy entry it writes a cell onto, so the encounter
## the caller holds -- `EncounterData.boss_stub()` and the pool entries are shared -- keeps no
## cells from this fight.
##
## An entry past the end of `enemies_at` is left without a cell, and `CombatManager` finds it
## one by the fight rather than refusing to spawn it.
static func with_cells(
	payload: Dictionary,
	party: Array[Vector2i],
	enemies_at: Array[Vector2i],
	blocked: Array[Vector2i] = ([] as Array[Vector2i]),
) -> Dictionary:
	var out := payload.duplicate()
	out["in_place"] = true
	out["party_cells"] = party.duplicate()
	out["blocked_cells"] = blocked.duplicate()
	var specs: Array[Dictionary] = []
	for i in (payload.get("enemies", []) as Array).size():
		var spec: Dictionary = payload["enemies"][i]
		if i < enemies_at.size():
			spec = spec.duplicate()
			spec["cell"] = enemies_at[i]
		specs.append(spec)
	out["enemies"] = specs
	return out


## Whether a payload really starts the fight where the fighters stand: it has to ask for it
## and carry cells to stand somebody on. `Main` and `CombatManager` both read the one answer,
## so the world stays on screen exactly for the fights that are placed on it.
static func payload_in_place(payload: Dictionary) -> bool:
	if not bool(payload.get("in_place", false)):
		return false
	if not (payload.get("party_cells", []) as Array).is_empty():
		return true
	for spec in payload.get("enemies", []) as Array:
		if spec is Dictionary and (spec as Dictionary).has("cell"):
			return true
	return false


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

static func character_stub(id: StringName) -> EncounterData:
	var character_definition : Variant
	match id:
		&"rook":
			character_definition = ROOK_CHARACTER
		&"mira":
			character_definition = MIRA_CHARACTER
		&"vella":
			character_definition = VELLA_CHARACTER
		_:
			return null
	return EncounterData.new(
		id,
		[{
			"id": id,
			"character": character_definition,
			"xp": PartyManager.NPC_FIGHT_XP,
		}]
	)

## An endless-mode fight on floor `depth`: the pack the party's size calls for, plus an extra fighter every few floors
static func endless_regular(rng: RandomNumberGenerator, party_size: int, depth: int, config: EndlessConfig) -> EncounterData:
	var encounter := random_regular(rng, party_size)
	var stragglers: Array = [SLIME_CHARACTER, SPITTER_CHARACTER, SHAMAN_CHARACTER]
	for i in config.extra_enemies(depth):
		var character: CharacterDefinition = stragglers[rng.randi_range(0, stragglers.size() - 1)]
		encounter.enemies.append({
			"id": StringName("%s_%d" % [character.id, encounter.enemies.size() + 1]),
			"character": character,
		})
	return encounter


## What an endless floor's boss marker fights: `count` changelings together, each taking a party member's form as it
## is hurt, with no recruit-based adds or backup because there is no recruit-or-fight ending. Shaped like
## DungeonData.boss_encounter, which WorldEntities already reads for an authored boss
static func endless_boss(count: int, xp := 60) -> Dictionary:
	var template: Dictionary = boss_stub().enemies[0]
	var enemies: Array[Dictionary] = []
	for i in maxi(count, 1):
		var entry := template.duplicate()
		for key in ["adds", "adds_at", "backup"]:
			entry.erase(key)
		entry["id"] = &"boss" if count <= 1 else StringName("boss_%d" % (i + 1))
		entry["xp"] = xp
		enemies.append(entry)
	return {"id": &"endless_boss", "enemies": enemies}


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
