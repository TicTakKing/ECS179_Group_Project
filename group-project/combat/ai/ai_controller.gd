class_name AIController
extends RefCounted
## Picks a unit's turn by scoring every reachable cell, ready ability and target in range


## Turn for unit under profile, a wait in place when nothing is worth doing
## rng drives the pick among profile.top_choices, so a seeded one gives repeatable fights.
static func choose_action(
	unit: AIUnit,
	battle: AIBattle,
	profile: AIProfile,
	rng: RandomNumberGenerator,
) -> AIAction:
	var blocked := battle.blocked_for(unit)
	var reach := battle.grid.reachable(unit.cell, unit.move_range, blocked)
	var targets := battle.enemies_of(unit)
	var abilities := unit.ready_abilities()

	var options: Array[AIAction] = []
	for cell: Vector2i in reach:
		for ability in abilities:
			for target in targets:
				if ability.in_range(cell, target.cell):
					options.append(_scored_attack(unit, cell, reach[cell], ability, target, profile))

	var choice: AIAction
	if options.is_empty():
		choice = _approach(unit, battle, reach, targets, blocked)
	else:
		options.sort_custom(func(a: AIAction, b: AIAction) -> bool: return a.score > b.score)
		choice = options[rng.randi_range(0, mini(profile.top_choices, options.size()) - 1)]
	choice.path = battle.grid.path(unit.cell, choice.move_to, blocked)
	return choice


static func _scored_attack(
	unit: AIUnit,
	cell: Vector2i,
	steps: int,
	ability: AIAbility,
	target: AIUnit,
	profile: AIProfile,
) -> AIAction:
	var hit_chance := ability.accuracy / 100.0
	var damage := ability.damage(unit, target)
	var action := AIAction.new(unit, cell, ability, target)
	action.score = hit_chance * mini(damage, target.hp) * profile.damage_weight
	if damage >= target.hp:
		action.score += hit_chance * profile.knockout_bonus
	action.score += profile.focus_wounded_weight * (1.0 - float(target.hp) / target.max_hp)
	action.score -= profile.step_cost * steps
	return action


## Move as close as possible to the nearest enemy by walking distance, or wait if none can be reached
static func _approach(
	unit: AIUnit,
	battle: AIBattle,
	reach: Dictionary[Vector2i, int],
	targets: Array[AIUnit],
	blocked: Dictionary[Vector2i, bool],
) -> AIAction:
	var sources: Array[Vector2i] = []
	for target in targets:
		sources.append(target.cell)
	var to_enemy := battle.grid.steps_from(sources, blocked)
	var best := unit.cell
	for cell: Vector2i in reach:
		if not to_enemy.has(cell):
			continue
		# Ties go to the shorter move so units don't shuffle sideways
		if not to_enemy.has(best) or to_enemy[cell] < to_enemy[best] \
				or (to_enemy[cell] == to_enemy[best] and reach[cell] < reach[best]):
			best = cell
	return AIAction.new(unit, best)
