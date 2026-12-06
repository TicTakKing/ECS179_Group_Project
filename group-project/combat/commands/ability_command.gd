extends "res://combat/commands/combat_command.gd"
## Uses an AbilityData on a target (attacks, heals, potions — all abilities).
## A failed condition (range, no uses left, action already spent) does nothing and spends nothing.

var actor: Character
var target: Character
var ability: AbilityData
var rng := RandomNumberGenerator.new()
## Last roll made by execute, null before it runs
var roll: Roll


func _init(p_actor: Character, p_target: Character, p_ability: AbilityData) -> void:
	actor = p_actor
	target = p_target
	ability = p_ability
	rng.randomize()


func can_execute() -> bool:
	return (
		actor != null
		and target != null
		and ability != null
		and is_instance_valid(actor)
		and is_instance_valid(target)
		and not actor.is_knocked_out()
		and not target.is_knocked_out()
		and actor.can_pay(ability.cost)
		and actor.data.can_use(ability)
		and ability.reaches(actor.cell, target.cell, Pathfinder)
	)


func execute() -> void:
	if not can_execute():
		return
	var before := target.data.hp
	var previous_impact_hp := target.ability_impact_hp_before
	EventBus.ability_resolving.emit(actor, target)
	roll = ability.roll(actor.data.stats, rng)
	# Armor shrinks hits, never heals
	var amount: int
	if ability.effect == AbilityData.Effect.HEAL:
		target.heal(roll.total)
		# Heals cap at max HP, so report what actually came back rather than the raw roll
		amount = target.data.hp - before
	else:
		amount = target.take_hit(roll.total)
	actor.pay(ability.cost)
	actor.data.spend_use(ability)
	if ability.status:
		target.apply_status(ability.status)
	var ability_name: String = ability.display_name if ability.display_name else String(ability.id)
	print(
		"[Command] ABILITY %s uses %s on %s, rolled %d for %d (hp %d→%d)"
		% [actor.name, ability_name, target.name, roll.total, amount, before, target.data.hp]
	)
	EventBus.action_chosen.emit(actor.data.id, describe())
	EventBus.ability_used.emit(actor, target, ability, amount)
	target.ability_impact_hp_before = previous_impact_hp


func describe() -> String:
	return "Ability(%s)" % (String(ability.id) if ability else "?")
