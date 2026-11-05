class_name Character
extends Node3D
## Scene actor for a fighter. Stats live on PartyMemberData; this node presents/syncs them.

signal hp_changed(current_hp: int, max_hp: int)
signal knocked_out

var data: PartyMemberData


func setup(from: PartyMemberData) -> void:
	data = from
	name = from.display_name
	hp_changed.emit(data.hp, data.max_hp)


func is_knocked_out() -> bool:
	return data == null or data.is_knocked_out()


func apply_damage(amount: int) -> void:
	if data == null:
		push_error("Character.apply_damage: call setup() first")
		return
	data.apply_damage(amount)
	hp_changed.emit(data.hp, data.max_hp)
	if data.is_knocked_out():
		knocked_out.emit()


func heal_full() -> void:
	if data == null:
		return
	data.heal_full()
	hp_changed.emit(data.hp, data.max_hp)


func get_speed() -> int:
	return data.speed if data else 0
