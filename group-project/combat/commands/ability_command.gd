extends "res://combat/commands/combat_command.gd"
## Uses an AbilityData resource on a target. Stub until ability VFX/UI exist.

const AbilityDataScript := preload("res://common/scripts/ability_data.gd")

var actor: Character
var target: Character
var ability


func _init(p_actor: Character, p_target: Character, p_ability) -> void:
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
	)


func execute() -> void:
	if not can_execute():
		return
	var before := target.data.hp
	target.apply_damage(ability.damage)
	var ability_name: String = ability.display_name if ability.display_name else String(ability.id)
	print(
		"[Command] ABILITY %s uses %s on %s for %d (hp %d→%d)"
		% [actor.name, ability_name, target.name, ability.damage, before, target.data.hp]
	)
	EventBus.action_chosen.emit(
		actor.data.id if actor.data else &"",
		describe()
	)


func describe() -> String:
	return "Ability(%s)" % (String(ability.id) if ability else "?")
