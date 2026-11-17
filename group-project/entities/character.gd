class_name Character
extends Node3D
## Scene actor for a fighter. Stats live on PartyMemberData; this node presents/syncs them.

signal hp_changed(current_hp: int, max_hp: int)
signal knocked_out

var data: PartyMemberData
## Grid cell for pathfinding / AI (stub until TileMap/GridMap wiring).
var cell: Vector2i = Vector2i.ZERO
var is_player_side: bool = true
var status_effects: Array = []


func setup(from: PartyMemberData, start_cell: Vector2i = Vector2i.ZERO, player_side: bool = true) -> void:
	data = from
	name = from.display_name
	cell = start_cell
	is_player_side = player_side
	status_effects.clear()
	hp_changed.emit(data.hp, data.max_hp)


func apply_status(effect) -> void:
	if effect == null:
		return
	status_effects.append(effect)
	print("[Character] %s gained status %s" % [name, String(effect.id)])



func tick_status_effects() -> void:
	## Call once per turn from CombatManager when status logic is filled in.
	for effect in status_effects:
		if effect.hp_per_turn != 0:
			if effect.hp_per_turn < 0:
				apply_damage(-effect.hp_per_turn)
			else:
				if data:
					data.hp = mini(data.max_hp, data.hp + effect.hp_per_turn)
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


## Lands an attack's raw damage after this unit's armor, returning what got through
func take_hit(raw: int) -> int:
	if data == null:
		push_error("Character.take_hit: call setup() first")
		return 0
	var dealt := data.stats.damage_taken(raw)
	apply_damage(dealt)
	return dealt


func heal(amount: int) -> void:
	if data == null:
		push_error("Character.heal: call setup() first")
		return
	data.heal(amount)
	hp_changed.emit(data.hp, data.max_hp)


func heal_full() -> void:
	if data == null:
		return
	data.heal_full()
	hp_changed.emit(data.hp, data.max_hp)


## Turn order key, the DEX modifier
func get_speed() -> int:
	return data.stats.dexterity if data else 0
