extends "res://combat/commands/combat_command.gd"
## Uses an AbilityData on a target (attacks, heals, potions — all abilities).
## A failed condition (range, no uses left, action already spent) does nothing and spends nothing.

var actor: Character
var target: Character
var ability: AbilityData


func _init(p_actor: Character, p_target: Character, p_ability: AbilityData) -> void:
	actor = p_actor
	target = p_target
	ability = p_ability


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
		and ability.in_range(actor.cell, target.cell)
	)


func execute() -> void:
	if not can_execute():
		return
	var before := target.data.hp
	var amount := ability.roll(actor.data.stats)
	if ability.heals:
		target.heal(amount)
	else:
		target.apply_damage(amount)
	actor.pay(ability.cost)
	actor.data.spend_use(ability)
	if ability.status:
		target.apply_status(ability.status)
	print(
		"[Command] %s uses %s on %s for %d (hp %d→%d)"
		% [actor.name, ability.display_name, target.name, amount, before, target.data.hp]
	)


func describe() -> String:
	return "Ability(%s)" % (String(ability.id) if ability else "?")
