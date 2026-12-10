extends RefCounted
## Bridge from CombatManager to turn decisions: AIController plans the turn, this turns it into commands
## Commands re-check every rule as they run, so a step that no longer fits (its target already down) does nothing

const MoveCommandScript := preload("res://combat/commands/move_command.gd")
const AbilityCommandScript := preload("res://combat/commands/ability_command.gd")
const WaitCommandScript := preload("res://combat/commands/wait_command.gd")
const CommandQueueScript := preload("res://combat/command_queue.gd")

static var _profile := AIProfile.new()
static var _rng := RandomNumberGenerator.new()


static func _static_init() -> void:
	_rng.randomize()


## `allies` is the actor's own side. Every other living fighter's cell is blocked, because
## combat's fighters are not on the grid's occupant registry and would otherwise walk
## through each other.
## `bystanders` are the in-place fight's NPC and idle hostile cells, which no walk or push may end on
static func build_turn(actor: Character, foes: Array[Character], allies: Array[Character] = [],
		bystanders: Dictionary[Vector2i, bool] = {}) -> RefCounted:
	var queue = CommandQueueScript.new()
	var profile: AIProfile = actor.data.stats.ai_profile if actor.data.stats.ai_profile != null else _profile
	var plan := AIController.plan_turn(actor, foes, allies, profile, _rng, Pathfinder, bystanders)
	var acted := false
	var everyone: Array[Character] = []
	everyone.append_array(foes)
	everyone.append_array(allies)
	if plan.move_to != actor.cell:
		queue.push(MoveCommandScript.new(actor, plan.move_to, AIController.blocked_for(actor, foes, allies, bystanders)))
		acted = true
	# The action goes first, so a bonus planned on the same target lands after it
	if plan.action != null:
		queue.push(_ability_command(actor, plan.action_target, plan.action, everyone, bystanders))
		acted = true
	if plan.bonus != null:
		queue.push(_ability_command(actor, plan.bonus_target, plan.bonus, everyone, bystanders))
		acted = true
	if not acted:
		queue.push(WaitCommandScript.new(actor))
	return queue


static func _ability_command(actor: Character, target: Character, ability: AbilityData,
		everyone: Array[Character], bystanders: Dictionary[Vector2i, bool]) -> RefCounted:
	var command = AbilityCommandScript.new(actor, target, ability, null, everyone)
	command.blocked_cells = bystanders
	return command
