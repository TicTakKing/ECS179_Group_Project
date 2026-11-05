extends "res://combat/commands/combat_command.gd"
## Deal damage to a target. Abilities can wrap/replace this later.

var actor: Character
var target: Character
var damage: int = 5


func _init(p_actor: Character, p_target: Character, p_damage: int = 5) -> void:
	actor = p_actor
	target = p_target
	damage = p_damage


func can_execute() -> bool:
	return (
		actor != null
		and target != null
		and is_instance_valid(actor)
		and is_instance_valid(target)
		and not actor.is_knocked_out()
		and not target.is_knocked_out()
	)


func execute() -> void:
	if not can_execute():
		return
	var before := target.data.hp
	target.apply_damage(damage)
	print(
		"[Command] ATTACK %s -> %s for %d (hp %d→%d)"
		% [actor.name, target.name, damage, before, target.data.hp]
	)


func describe() -> String:
	return "Attack(%s -> %s)" % [
		actor.name if actor else "?",
		target.name if target else "?",
	]
