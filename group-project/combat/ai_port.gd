extends RefCounted
## Bridge from CombatManager → enemy decisions.
## Today: dumb stub commands. Later: map Dominic AIAction → MoveCommand + AttackCommand.
##
## Expected merge shape (origin/Dominic):
##   AIController.choose_action(unit, battle, profile, rng) -> AIAction
##   AIAction has move_to, path, ability, target
## Convert that into CommandQueue.push(MoveCommand) + AttackCommand.

const MoveCommandScript := preload("res://combat/commands/move_command.gd")
const AttackCommandScript := preload("res://combat/commands/attack_command.gd")
const WaitCommandScript := preload("res://combat/commands/wait_command.gd")
const CommandQueueScript := preload("res://combat/command_queue.gd")

const MELEE_DAMAGE := 5


static func build_turn(
	actor: Character,
	allies: Array[Character],
	foes: Array[Character],
) -> RefCounted:
	var queue = CommandQueueScript.new()
	var target := _lowest_hp_living(foes)
	if target == null:
		queue.push(WaitCommandScript.new(actor))
		return queue

	# Stub "AI": step toward target via Pathfinder, then melee if adjacent (or always for v0).
	var next_cell := _step_toward(actor.cell, target.cell)
	if next_cell != actor.cell:
		queue.push(MoveCommandScript.new(actor, next_cell))
	queue.push(AttackCommandScript.new(actor, target, MELEE_DAMAGE))
	return queue


## Player/auto-ally stub until UI picks actions — same shape as enemy so one executor.
static func build_player_auto_turn(
	actor: Character,
	foes: Array[Character],
) -> RefCounted:
	return build_turn(actor, [], foes)


static func _step_toward(from: Vector2i, to: Vector2i) -> Vector2i:
	if from == to:
		return from
	var path: Array[Vector2i] = Pathfinder.find_path(from, to)
	if path.size() >= 2:
		return path[1]
	return from


static func _lowest_hp_living(side: Array[Character]) -> Character:
	var best: Character = null
	for actor in side:
		if actor == null or not is_instance_valid(actor) or actor.is_knocked_out():
			continue
		if best == null or actor.data.hp < best.data.hp:
			best = actor
	return best
