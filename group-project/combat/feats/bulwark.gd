class_name BulwarkFeat
extends Feat
## Allies next to the owner at the start of its turn gain Shield

const SHIELD := preload("res://combat/status_effects/shield.tres")


func on_turn_start(owner: Character, fighters: Array[Character]) -> void:
	for ally in neighbours(fighters, owner.cell, owner.is_player_side, owner):
		ally.apply_status(SHIELD)
