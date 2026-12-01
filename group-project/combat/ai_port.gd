extends RefCounted
## Bridge from CombatManager → turn decisions.
## Today: stub rule -- walk the Pathfinder route toward the weakest foe, as far as the move
## budget allows or until in range, then basic attack.
## Later: map Dominic AIAction (move_to, ability, target) → MoveCommand + AbilityCommand.

const MoveCommandScript := preload("res://combat/commands/move_command.gd")
const AbilityCommandScript := preload("res://combat/commands/ability_command.gd")
const WaitCommandScript := preload("res://combat/commands/wait_command.gd")
const CommandQueueScript := preload("res://combat/command_queue.gd")


## `allies` is the actor's own side. Every other living fighter's cell is blocked, because
## combat's fighters are not on the grid's occupant registry and would otherwise walk
## through each other.
static func build_turn(actor: Character, foes: Array[Character], allies: Array[Character] = []) -> RefCounted:
	var queue = CommandQueueScript.new()
	var target := _lowest_hp_living(foes)
	if target == null or actor.data.abilities.is_empty():
		queue.push(WaitCommandScript.new(actor))
		return queue

	var attack: AbilityData = actor.data.abilities[0]
	if not attack.in_range(actor.cell, target.cell):
		var blocked := _fighter_cells(foes, actor, target)
		blocked.merge(_fighter_cells(allies, actor, target))
		var dest := _approach(actor, target, attack, blocked)
		if dest != actor.cell:
			queue.push(MoveCommandScript.new(actor, dest, blocked))
	# Range is re-checked after the move; out of range = no attack, nothing spent.
	queue.push(AbilityCommandScript.new(actor, target, attack))
	return queue


## The furthest cell along the route to `target` the move budget reaches, stopping early at
## the first one in range and never on the target's own cell. The actor's cell when there
## is no route.
static func _approach(actor: Character, target: Character, attack: AbilityData, blocked: Dictionary[Vector2i, bool]) -> Vector2i:
	var path: Array[Vector2i] = Pathfinder.find_path(actor.cell, target.cell, blocked)
	# path[0] is where the actor stands and path[-1] is the target's cell.
	var last := mini(actor.moves_left, path.size() - 2)
	if last < 1:
		return actor.cell
	for i in range(1, last + 1):
		if attack.in_range(path[i], target.cell):
			return path[i]
	return path[last]


## Cells of the living fighters in `fighters`, leaving out the mover and its target.
static func _fighter_cells(fighters: Array[Character], actor: Character, target: Character) -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for fighter in fighters:
		if fighter == actor or fighter == target or not is_instance_valid(fighter) or fighter.is_knocked_out():
			continue
		cells[fighter.cell] = true
	return cells


static func _lowest_hp_living(side: Array[Character]) -> Character:
	var best: Character = null
	for actor in side:
		if actor == null or not is_instance_valid(actor) or actor.is_knocked_out():
			continue
		if best == null or actor.data.hp < best.data.hp:
			best = actor
	return best
