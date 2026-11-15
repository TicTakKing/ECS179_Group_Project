extends "res://combat/commands/combat_command.gd"
## Move actor along Pathfinder route. Real tween/animation plugs in later.

var actor: Character
var to_cell: Vector2i
var blocked: Dictionary = {}


func _init(p_actor: Character, p_to: Vector2i, p_blocked: Dictionary = {}) -> void:
	actor = p_actor
	to_cell = p_to
	blocked = p_blocked


func can_execute() -> bool:
	return (
		actor != null
		and is_instance_valid(actor)
		and not actor.is_knocked_out()
		and Pathfinder.is_walkable(to_cell)
	)


func execute() -> void:
	if not can_execute():
		return
	var path: Array[Vector2i] = Pathfinder.find_path(actor.cell, to_cell, blocked)
	if path.is_empty():
		push_warning("MoveCommand: no path %s -> %s" % [actor.cell, to_cell])
		return
	actor.cell = to_cell
	print("[Command] MOVE %s -> %s (path len %d)" % [actor.name, to_cell, path.size()])


func describe() -> String:
	return "Move(%s -> %s)" % [actor.name if actor else "?", to_cell]
