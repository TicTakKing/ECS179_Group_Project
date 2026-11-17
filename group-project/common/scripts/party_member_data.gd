class_name PartyMemberData
extends RefCounted
## Reusable class for a single party members data

const SWORD_ATTACK := preload("res://common/data/abilities/sword_attack.tres")

var id: StringName
var display_name: String
var max_hp: int
var hp: int
## Stat modifiers by name, e.g. { &"str": 2, &"dex": 1 }. Missing = 0.
## dex adds to initiative; an ability's `stat` adds to its roll.
var stats: Dictionary = {}
## Grid steps per turn.
var move_range: int = 4
## First entry is the basic attack.
var abilities: Array[AbilityData] = [SWORD_ATTACK]
## Ability id -> uses left this dungeon. Missing = full.
var uses_left: Dictionary = {}


func _init(p_id: StringName = &"", p_name: String = "", p_max_hp: int = 10) -> void:
	id = p_id
	display_name = p_name
	max_hp = p_max_hp
	hp = p_max_hp


func is_knocked_out() -> bool:
	return hp <= 0


func apply_damage(amount: int) -> void:
	hp = maxi(0, hp - maxi(0, amount))


func heal(amount: int) -> void:
	hp = mini(max_hp, hp + maxi(0, amount))


func heal_full() -> void:
	hp = max_hp


func can_use(ability: AbilityData) -> bool:
	return ability.max_uses < 0 or uses_left.get(ability.id, ability.max_uses) > 0


func spend_use(ability: AbilityData) -> void:
	if ability.max_uses >= 0:
		uses_left[ability.id] = uses_left.get(ability.id, ability.max_uses) - 1


func duplicate_data() -> PartyMemberData:
	var copy := PartyMemberData.new(id, display_name, max_hp)
	copy.hp = hp
	copy.stats = stats.duplicate()
	copy.move_range = move_range
	copy.abilities = abilities.duplicate()
	copy.uses_left = uses_left.duplicate()
	return copy
