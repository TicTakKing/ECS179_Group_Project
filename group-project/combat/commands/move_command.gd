extends "res://combat/commands/combat_command.gd"
## Move actor along Pathfinder route, spending one move per step. Real tween/animation plugs in later.

var actor: Character
var to_cell: Vector2i
var blocked: Dictionary[Vector2i, bool] = {}


func _init(p_actor: Character, p_to: Vector2i, p_blocked: Dictionary[Vector2i, bool] = {}) -> void:
	actor = p_actor
	to_cell = p_to
	blocked = p_blocked


func can_execute() -> bool:
	if actor == null or not is_instance_valid(actor) or actor.is_knocked_out():
		return false
	# Pathfinder lets a route end on a blocked cell (so you can path up to a target), so
	# refusing to stop on someone is this command's job.
	if not Pathfinder.is_walkable(to_cell) or blocked.has(to_cell):
		return false
	var steps := _path().size() - 1
	return steps > 0 and steps <= actor.moves_left


func execute() -> void:
	if not can_execute():
		return
	var path := _path()
	var steps := path.size() - 1
	actor.moves_left -= steps
	actor.cell = to_cell
	print("[Command] MOVE %s -> %s (%d steps, %d left)" % [actor.name, to_cell, steps, actor.moves_left])
	EventBus.fighter_moved.emit(actor, path)


func _path() -> Array[Vector2i]:
	return Pathfinder.find_path(actor.cell, to_cell, blocked)


func describe() -> String:
	return "Move(%s -> %s)" % [actor.name if actor else "?", to_cell]
