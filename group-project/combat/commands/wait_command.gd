extends "res://combat/commands/combat_command.gd"
## End turn with no action.

var actor: Character


func _init(p_actor: Character = null) -> void:
	actor = p_actor


func execute() -> void:
	print("[Command] WAIT %s" % (actor.name if actor else "?"))


func describe() -> String:
	return "Wait(%s)" % (actor.name if actor else "?")
