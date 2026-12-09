extends "res://combat/commands/combat_command.gd"
## Uses an AbilityData on a target (attacks, heals, potions — all abilities).
## A failed condition (range, no uses left, action already spent) does nothing and spends nothing.

var actor: Character
var target: Character
var ability: AbilityData
var cell_target: Variant
var fighters: Array[Character]
var rng := RandomNumberGenerator.new()
## Last roll made by execute, null before it runs
var roll: Roll


func _init(
	p_actor: Character,
	p_target: Character,
	p_ability: AbilityData,
	p_cell: Variant = null,
	p_fighters: Array[Character] = [],
) -> void:
	actor = p_actor
	target = p_target
	ability = p_ability
	cell_target = p_cell
	fighters = p_fighters
	rng.randomize()


func can_execute() -> bool:
	if not is_instance_valid(actor) or ability == null or actor.is_knocked_out():
		return false
	if not actor.can_pay(ability.cost) or not actor.data.can_use(ability):
		return false
	if ability.target == AbilityData.Target.CELL:
		var center: Variant = _aim_cell()
		return center is Vector2i and ability.can_aim_at_cell(actor.cell, center, Pathfinder)
	return is_instance_valid(target) and not target.is_knocked_out() \
		and ability.reaches(actor.cell, target.cell, Pathfinder)


func execute() -> void:
	if not can_execute():
		return
	var center: Variant = _aim_cell()
	var affected: Array[Character] = [target]
	if ability.target == AbilityData.Target.CELL:
		affected = _area_targets(center)
	roll = ability.roll(actor.data.stats, rng)
	EventBus.ability_rolled.emit(actor, ability, roll)
	var impacts: Array[Dictionary] = []
	for fighter in affected:
		EventBus.ability_resolving.emit(actor, fighter)
		impacts.append({"target": fighter, "amount": _apply_to(fighter)})
	actor.pay(ability.cost)
	actor.data.spend_use(ability)
	if ability.status:
		for fighter in affected:
			if rng.randi_range(1, 100) <= ability.status_chance:
				fighter.apply_status(ability.status)
	if ability.cleanses:
		for fighter in affected:
			fighter.status_effects = fighter.status_effects.filter(
				func(e: StatusEffectData) -> bool: return not e.is_harmful())
	EventBus.action_chosen.emit(actor.data.id, describe())
	if ability.target == AbilityData.Target.CELL:
		EventBus.ability_area_used.emit(actor, center, ability, impacts)
	else:
		EventBus.ability_used.emit(actor, target, ability, impacts[0]["amount"])
	for fighter in affected:
		EventBus.ability_resolved.emit(actor, fighter)


func _aim_cell() -> Variant:
	if cell_target is Vector2i:
		return cell_target
	if is_instance_valid(target) and not target.is_knocked_out():
		return target.cell
	return null


func _area_targets(center: Vector2i) -> Array[Character]:
	var candidates := fighters
	if candidates.is_empty() and is_instance_valid(target):
		candidates = [target]
	var out: Array[Character] = []
	for fighter in candidates:
		if not is_instance_valid(fighter) or fighter.is_knocked_out() \
				or not ability.area_reaches(center, fighter.cell, Pathfinder):
			continue
		var ally := fighter.is_player_side == actor.is_player_side
		match ability.affects:
			AbilityData.Affects.ENEMIES:
				if ally:
					continue
			AbilityData.Affects.ALLIES:
				if not ally:
					continue
		out.append(fighter)
	return out


func _apply_to(fighter: Character) -> int:
	if ability.effect == AbilityData.Effect.NONE:
		return 0
	var before := fighter.data.hp
	# Armor shrinks hits, never heals
	var amount: int
	if ability.effect == AbilityData.Effect.HEAL:
		fighter.heal(roll.total)
		# Heals cap at max HP, so report what actually came back rather than the raw roll
		amount = fighter.data.hp - before
	else:
		amount = fighter.take_hit(roll.total + actor.status_total(&"damage_delta"))
	var ability_name: String = ability.display_name if ability.display_name else String(ability.id)
	print(
		"[Command] ABILITY %s uses %s on %s, rolled %d for %d (hp %d→%d)"
		% [actor.name, ability_name, fighter.name, roll.total, amount, before, fighter.data.hp]
	)
	return amount


func describe() -> String:
	return "Ability(%s)" % (String(ability.id) if ability else "?")
