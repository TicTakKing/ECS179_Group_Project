class_name FieldMedicFeat
extends Feat
## Allies next to the owner regain 1 HP at the start of its turn


func on_turn_start(owner: Character, fighters: Array[Character]) -> void:
	for ally in neighbours(fighters, owner.cell, owner.is_player_side, owner):
		ally.heal(1)
