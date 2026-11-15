extends RefCounted
## Command pattern base for one combat action (move, attack, wait, ability…).


func can_execute() -> bool:
	return true


func execute() -> void:
	pass


func describe() -> String:
	return "CombatCommand"
