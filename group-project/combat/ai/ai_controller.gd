class_name AIController
extends RefCounted
## Plans a fighter's turn by scoring what it could use, and on whom, from every cell it can reach
## Reads the rules the commands check (range, cost, uses, dice, armor), so every plan is one they accept


## One ability on one target, valued before any cell is picked
class Option:
	var ability: AbilityData
	var target: Character
	var value: float
	## Target's HP once this lands, on average, for valuing a second ability on the same target
	var hp_after: float


## Best turn for actor under profile, a wait in place when nothing is worth doing
## foes and allies may hold knocked out fighters and the actor itself, which are skipped
## paths is the Pathfinder autoload or a stand-in, passed in so tests can route on their own grid
## rng picks among profile.top_choices, so a seeded one gives repeatable fights
## bystanders are cells no fighter may cross or stand on, the NPCs and idle hostiles around an in-place fight
static func plan_turn(
	actor: Character,
	foes: Array[Character],
	allies: Array[Character],
	profile: AIProfile,
	rng: RandomNumberGenerator,
	paths,
	bystanders: Dictionary[Vector2i, bool] = {},
) -> AITurn:
	var living_foes := _living(foes, actor)
	var living_allies := _living(allies, actor)
	var blocked := blocked_for(actor, foes, allies, bystanders)
	var reach: Dictionary[Vector2i, int] = paths.reachable(actor.cell, actor.moves_left, blocked)
	var actions := _options(actor, false, living_foes, living_allies, profile)
	var bonuses := _options(actor, true, living_foes, living_allies, profile)

	var turns: Array[AITurn] = []
	for action in actions:
		for b in range(-1, bonuses.size()):
			var bonus: Option = bonuses[b] if b >= 0 else null
			var value := action.value
			if bonus != null:
				if action.ability.cost == AbilityData.Cost.ACTION_AND_BONUS:
					continue
				var bonus_value := _follow_up_value(actor, action, bonus, profile)
				if bonus_value <= 0.0:
					continue
				value += bonus_value
			var cell: Variant = _best_cell(actor, reach, action, bonus, paths, living_foes, profile)
			if cell == null:
				continue
			var turn := AITurn.new(actor, cell)
			turn.action = action.ability
			turn.action_target = action.target
			if bonus != null:
				turn.bonus = bonus.ability
				turn.bonus_target = bonus.target
			turn.score = value - _cell_cost(cell, reach, living_foes, profile)
			turns.append(turn)

	if turns.is_empty():
		return _approach(actor, living_foes, blocked, reach, bonuses, paths)
	_sort_by_score(turns)
	return turns[rng.randi_range(0, mini(profile.top_choices, turns.size()) - 1)]


## Cells of every living fighter but actor, plus any bystanders, which it can't walk through or stop on
static func blocked_for(
	actor: Character,
	foes: Array[Character],
	allies: Array[Character],
	bystanders: Dictionary[Vector2i, bool] = {},
) -> Dictionary[Vector2i, bool]:
	var blocked: Dictionary[Vector2i, bool] = bystanders.duplicate()
	for fighter in _living(foes, actor) + _living(allies, actor):
		blocked[fighter.cell] = true
	return blocked


static func _living(fighters: Array[Character], actor: Character) -> Array[Character]:
	var found: Array[Character] = []
	for fighter in fighters:
		if fighter != actor and is_instance_valid(fighter) and not fighter.is_knocked_out():
			found.append(fighter)
	return found


## Worthwhile uses of actor's abilities for one slot, bonus_slot picking the bonus action over the action
static func _options(
	actor: Character,
	bonus_slot: bool,
	foes: Array[Character],
	allies: Array[Character],
	profile: AIProfile,
) -> Array[Option]:
	var options: Array[Option] = []
	for ability in actor.data.abilities:
		if (ability.cost == AbilityData.Cost.BONUS_ACTION) != bonus_slot:
			continue
		if not actor.can_pay(ability.cost) or not actor.data.can_use(ability):
			continue
		# The AI aims cell abilities at a fighter's cell, which a warp can't land on
		if ability.teleports or ability.revives:
			continue
		for target in _targets(actor, ability, foes, allies):
			var option := _value(actor, ability, target, target.data.hp, profile)
			if option.value > 0.0:
				options.append(option)
	return options


## Who ability can sensibly go on: heals on the actor or its side, damage on the other side
static func _targets(
	actor: Character,
	ability: AbilityData,
	foes: Array[Character],
	allies: Array[Character],
) -> Array[Character]:
	var targets: Array[Character] = []
	match ability.target:
		AbilityData.Target.SELF:
			targets.append(actor)
		AbilityData.Target.ALLY:
			targets.append(actor)
			targets.append_array(allies)
		AbilityData.Target.ENEMY:
			targets.append_array(foes)
		AbilityData.Target.CELL:
			# Aimed at one fighter's cell. Ally areas (Bless, Mass Healing) aim at an ally
			targets.append_array(allies if ability.affects == AbilityData.Affects.ALLIES else foes)
	return targets


## Score for actor using ability on target while the target has hp, from the exact odds of every dice total
## Damage goes through the target's armor the same way take_hit applies it
static func _value(actor: Character, ability: AbilityData, target: Character, hp: float, profile: AIProfile) -> Option:
	var option := Option.new()
	option.ability = ability
	option.target = target
	var max_hp := float(target.data.max_hp)
	if ability.effect == AbilityData.Effect.NONE:
		# Nothing is rolled, so the whole value is the status
		option.hp_after = hp
		option.value = _status_value(actor, ability, target, profile)
		if actor.data.uses_left.has(ability):
			option.value -= profile.limited_use_cost
		return option
	var heals := ability.effect == AbilityData.Effect.HEAL
	var lowest := ability.dice_count + actor.data.modifier(ability.stat)
	var chances := Roll.distribution(ability.dice_count, ability.dice_sides)
	var bonus := actor.status_total(&"damage_delta") + actor.data.damage_bonus()
	var expected := 0.0
	var knockout := 0.0
	for i in chances.size():
		var total := lowest + i
		if heals:
			expected += chances[i] * clampf(total, 0.0, max_hp - hp)
		else:
			# Through the target's armor effects as well as its sheet, as take_hit applies it
			var dealt := target.damage_from(total + bonus)
			expected += chances[i] * minf(dealt, hp)
			if dealt >= hp:
				knockout += chances[i]

	if heals:
		option.value = expected * profile.heal_weight if hp <= max_hp * profile.heal_below else 0.0
		option.hp_after = hp + expected
	else:
		option.value = expected * profile.damage_weight + knockout * profile.knockout_bonus
		option.value += profile.focus_wounded_weight * (1.0 - hp / max_hp)
		option.hp_after = hp - expected
	option.value += _status_value(actor, ability, target, profile)
	if actor.data.uses_left.has(ability):
		option.value -= profile.limited_use_cost
	return option


## What ability's status is worth on target: harm on a foe or help on an ally, over its turns
static func _status_value(actor: Character, ability: AbilityData, target: Character, profile: AIProfile) -> float:
	var s := ability.status
	if s == null or ability.status_chance <= 0:
		return 0.0
	if not s.stacks and target.has_status(s.id):
		return 0.0  # reapplying only refreshes it
	var turns := float(s.duration_turns)
	# Positive is good for whoever carries it
	var help := (s.hp_per_turn + s.damage_delta * 2.0 + s.armor_delta + s.move_delta * 0.5) * turns
	if s.skip_turn:
		help -= profile.knockout_bonus * 0.5
	var on_foe := target.is_player_side != actor.is_player_side
	return (-help if on_foe else help) * profile.status_weight * ability.status_chance / 100.0


## Value of second when it follows first, revalued on the HP first leaves behind when both share a target
static func _follow_up_value(actor: Character, first: Option, second: Option, profile: AIProfile) -> float:
	if second.target != first.target:
		return second.value
	var heals := second.ability.effect == AbilityData.Effect.HEAL
	if not heals and first.hp_after <= 0.0:
		return 0.0
	return _value(actor, second.ability, second.target, first.hp_after, profile).value


## Cheapest cell in reach that action and bonus (if any) both reach their targets from, null when none does
## Ties go to fewer steps
static func _best_cell(
	actor: Character,
	reach: Dictionary[Vector2i, int],
	action: Option,
	bonus: Option,
	paths,
	foes: Array[Character],
	profile: AIProfile,
) -> Variant:
	var best: Variant = null
	var best_cost := 0.0
	for cell: Vector2i in reach:
		if not _in_range(actor, action, cell, paths) or (bonus != null and not _in_range(actor, bonus, cell, paths)):
			continue
		var cost := _cell_cost(cell, reach, foes, profile)
		if best == null or cost < best_cost or (cost == best_cost and reach[cell] < reach[best]):
			best = cell
			best_cost = cost
	return best


## What ending the turn on cell costs: the steps there, less the distance kept from the nearest foe
static func _cell_cost(
	cell: Vector2i,
	reach: Dictionary[Vector2i, int],
	foes: Array[Character],
	profile: AIProfile,
) -> float:
	var cost := profile.step_cost * reach[cell]
	if profile.keep_away_weight != 0.0 and not foes.is_empty():
		# Straight-line steps rather than routes, so it's cheap and walls don't make a foe look farther than it is
		var nearest := PathGrid.distance(cell, foes[0].cell)
		for foe in foes:
			nearest = mini(nearest, PathGrid.distance(cell, foe.cell))
		cost -= profile.keep_away_weight * nearest
	return cost


## Whether option reaches its target from cell, by range and clear line, a self-target always standing on cell
## Asks the same AbilityData.reaches() the command does, so the AI never plans a use the rules refuse
static func _in_range(actor: Character, option: Option, cell: Vector2i, paths) -> bool:
	var aim := cell if option.target == actor else option.target.cell
	return option.ability.reaches(cell, aim, paths)


## Walk the route toward the nearest foe as far as reach allows, using a bonus action that fits on the way
## Stays put when no foe can be reached at all
static func _approach(
	actor: Character,
	foes: Array[Character],
	blocked: Dictionary[Vector2i, bool],
	reach: Dictionary[Vector2i, int],
	bonuses: Array[Option],
	paths,
) -> AITurn:
	var route: Array[Vector2i] = []
	var nearest: Character = null
	for foe in foes:
		var path: Array[Vector2i] = paths.find_path(actor.cell, foe.cell, blocked)
		if path.size() < 2:
			continue
		# Ties go to the more wounded foe
		if nearest == null or path.size() < route.size() \
				or (path.size() == route.size() and foe.data.hp < nearest.data.hp):
			route = path
			nearest = foe

	var turn := AITurn.new(actor, actor.cell)
	# route ends on the foe's own cell, so the walk stops at least one short of it
	for i in range(mini(actor.moves_left, route.size() - 2), 0, -1):
		if reach.has(route[i]):
			turn.move_to = route[i]
			break

	var best: Option = null
	for bonus in bonuses:
		if _in_range(actor, bonus, turn.move_to, paths) and (best == null or bonus.value > best.value):
			best = bonus
	if best != null:
		turn.bonus = best.ability
		turn.bonus_target = best.target
		turn.score = best.value
	return turn


## Highest score first, keeping the order turns were found in on ties so picks are repeatable
static func _sort_by_score(turns: Array[AITurn]) -> void:
	var found_at: Dictionary[AITurn, int] = {}
	for i in turns.size():
		found_at[turns[i]] = i
	turns.sort_custom(func(a: AITurn, b: AITurn) -> bool:
		if a.score != b.score:
			return a.score > b.score
		return found_at[a] < found_at[b]
	)
