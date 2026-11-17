class_name AIBattle
extends RefCounted
## Everything the AI reads during a fight: the grid and every combatant on it

var grid: PathGrid
var units: Array[AIUnit] = []


func _init(p_grid: PathGrid, p_units: Array[AIUnit]) -> void:
	grid = p_grid
	units = p_units


## Units on the other team that are still standing
func enemies_of(unit: AIUnit) -> Array[AIUnit]:
	var found: Array[AIUnit] = []
	for other in units:
		if other.team != unit.team and not other.is_down():
			found.append(other)
	return found


## Cells unit can't enter or pass through
func blocked_for(unit: AIUnit) -> Dictionary[Vector2i, bool]:
	# Down units don't block, so a knocked out party member never walls off a corridor
	var blocked: Dictionary[Vector2i, bool] = {}
	for other in units:
		if other != unit and not other.is_down():
			blocked[other.cell] = true
	return blocked


## Resolve action with simple rules so tests and AI-vs-AI fights can play turns out
## Ticks the actor's cooldowns before setting the used one, so cooldown N means N own turns unusable.
func apply(action: AIAction, rng: RandomNumberGenerator) -> void:
	var actor := action.actor
	actor.cell = action.move_to
	for ability in actor.cooldowns.keys():
		actor.cooldowns[ability] = maxi(0, actor.cooldowns[ability] - 1)
	if action.ability == null:
		return
	if action.ability.cooldown > 0:
		actor.cooldowns[action.ability] = action.ability.cooldown
	if rng.randi_range(1, 100) <= action.ability.accuracy:
		action.target.hp = maxi(0, action.target.hp - action.ability.damage(actor, action.target))
