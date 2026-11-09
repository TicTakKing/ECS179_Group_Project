class_name PartyMemberData
extends RefCounted
## Reusable class for a single party members data

var id: StringName
var display_name: String
var max_hp: int
var hp: int
var speed: int


func _init(
	p_id: StringName = &"",
	p_name: String = "",
	p_max_hp: int = 10,
	p_speed: int = 10,
) -> void:
	id = p_id
	display_name = p_name
	max_hp = p_max_hp
	hp = p_max_hp
	speed = p_speed


func is_knocked_out() -> bool:
	return hp <= 0


func apply_damage(amount: int) -> void:
	hp = maxi(0, hp - maxi(0, amount))


func heal_full() -> void:
	hp = max_hp


func duplicate_data() -> PartyMemberData:
	var copy := PartyMemberData.new(id, display_name, max_hp, speed)
	copy.hp = hp
	return copy
