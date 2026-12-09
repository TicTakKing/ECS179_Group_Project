class_name TacticianFeat
extends Feat
## +1 move every turn


func on_turn_start(owner: Character, _fighters: Array[Character]) -> void:
	owner.moves_left += 1
	owner.turn_moves += 1
