extends RefCounted
## Bridge from CombatManager → turn decisions.
## Today: stub rule (walk toward weakest foe within move budget, basic attack when in range).
## Later: map Dominic AIAction (move_to, ability, target) → MoveCommand + AbilityCommand.

const MoveCommandScript := preload("res://combat/commands/move_command.gd")
const AbilityCommandScript := preload("res://combat/commands/ability_command.gd")
const WaitCommandScript := preload("res://combat/commands/wait_command.gd")
const CommandQueueScript := preload("res://combat/command_queue.gd")


static func build_turn(actor: Character, foes: Array[Character]) -> RefCounted:
	var queue = CommandQueueScript.new()
	var target := _lowest_hp_living(foes)
	if target == null or actor.data.abilities.is_empty():
		queue.push(WaitCommandScript.new(actor))
		return queue

	var attack: AbilityData = actor.data.abilities[0]
	if not attack.in_range(actor.cell, target.cell):
		var dest := actor.cell
		for i in actor.moves_left:
			if attack.in_range(dest, target.cell):
				break
			dest = _step_toward(dest, target.cell)
		queue.push(MoveCommandScript.new(actor, dest))
	# Range is re-checked after the move; out of range = no attack, nothing spent.
	queue.push(AbilityCommandScript.new(actor, target, attack))
	return queue


## shortcut: ignores walls and other fighters' tiles; replace with real grid queries (Dominic AI).
static func _step_toward(from: Vector2i, to: Vector2i) -> Vector2i:
	var d := to - from
	if absi(d.x) >= absi(d.y):
		return from + Vector2i(signi(d.x), 0)
	return from + Vector2i(0, signi(d.y))


static func _lowest_hp_living(side: Array[Character]) -> Character:
	var best: Character = null
	for actor in side:
		if actor == null or not is_instance_valid(actor) or actor.is_knocked_out():
			continue
		if best == null or actor.data.hp < best.data.hp:
			best = actor
	return best
