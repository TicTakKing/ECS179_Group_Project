extends "res://combat/commands/combat_command.gd"
## Uses an AbilityData on a target (attacks, heals, potions — all abilities).
## A failed condition (range, no uses left, action already spent) does nothing and spends nothing.

var actor: Character
var target: Character
var ability: AbilityData
var cell_target: Variant
var fighters: Array[Character]
## Cells that hold NPCs and idle hostiles in an in-place fight. A push or a teleport can't end on one
var blocked_cells: Dictionary = {}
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
		if not (center is Vector2i and ability.can_aim_at_cell(actor.cell, center, Pathfinder)):
			return false
		return not ability.teleports or not _is_occupied(center)
	# A revive wants a downed target and every other ability a standing one
	return is_instance_valid(target) and target.is_knocked_out() == ability.revives \
		and ability.reaches(actor.cell, target.cell, Pathfinder)


func execute() -> void:
	if not can_execute():
		return
	var center: Variant = _aim_cell()
	var affected: Array[Character] = [target]
	if ability.teleports:
		affected = []
	elif ability.target == AbilityData.Target.CELL:
		affected = _area_targets(center)
	# Paid first, so a feat that refunds part of the cost (Momentum) isn't undone afterwards
	actor.pay(ability.cost)
	actor.data.spend_use(ability)
	roll = ability.roll(actor.data, rng)
	EventBus.ability_rolled.emit(actor, ability, roll)
	var impacts: Array[Dictionary] = []
	var side_impacts: Array[Dictionary] = []
	# Pushes are replayed after the ability's own animation, so the swing lands before the slide
	var pushes: Array[Dictionary] = []
	var teleport_from := actor.cell
	if ability.teleports and center is Vector2i:
		actor.cell = center
	for fighter in affected:
		var ctx := _context_for(fighter)
		for feat in actor.feats():
			feat.modify_roll(ctx)
		EventBus.ability_resolving.emit(actor, fighter)
		ctx.amount = _apply_to(fighter, ctx.bonus)
		impacts.append({"target": fighter, "amount": ctx.amount})
		if ability.status and not fighter.is_knocked_out() and rng.randi_range(1, 100) <= _status_chance(ctx):
			fighter.apply_status(ability.status)
			for feat in actor.feats():
				feat.on_status_applied(ctx, ability.status)
		if ability.push_distance > 0 and not fighter.is_knocked_out():
			var path := _push(fighter, ctx)
			if path.size() > 1:
				pushes.append({"fighter": fighter, "path": path})
		if ability.cleanses:
			fighter.status_effects = fighter.status_effects.filter(
				func(e: StatusEffectData) -> bool: return not e.is_harmful())
		for feat in actor.feats():
			feat.after_hit(ctx)
		if ability.effect == AbilityData.Effect.DAMAGE and ctx.amount > 0:
			for feat in fighter.feats():
				feat.on_hit_taken(ctx)
		if fighter.is_knocked_out():
			for feat in actor.feats():
				feat.on_knockout(ctx)
			if ability.effect == AbilityData.Effect.DAMAGE and ctx.hp_before > 0:
				EventBus.killing_blow.emit(actor, fighter)
		side_impacts.append_array(ctx.side_impacts)
	EventBus.action_chosen.emit(actor.data.id, describe())
	if ability.target == AbilityData.Target.CELL:
		EventBus.ability_area_used.emit(actor, center, ability, impacts)
	else:
		EventBus.ability_used.emit(actor, target, ability, impacts[0]["amount"])
	# Right after the ability, so the animator lands a feat's splash with the hit that caused it
	if not side_impacts.is_empty():
		EventBus.ability_side_impacts.emit(actor, side_impacts)
	for push in pushes:
		EventBus.fighter_moved.emit(push["fighter"], push["path"])
	if ability.teleports and center is Vector2i:
		EventBus.fighter_teleported.emit(actor, teleport_from, center)
	for fighter in affected:
		EventBus.ability_resolved.emit(actor, fighter)
	for impact in side_impacts:
		EventBus.ability_resolved.emit(actor, impact["target"])


func _context_for(fighter: Character) -> AbilityContext:
	var ctx := AbilityContext.new()
	ctx.actor = actor
	ctx.target = fighter
	ctx.ability = ability
	ctx.roll = roll
	ctx.rng = rng
	ctx.fighters = fighters
	ctx.hp_before = fighter.data.hp
	for effect: StatusEffectData in fighter.status_effects:
		ctx.statuses_before.append(effect.id)
	return ctx


## The ability's own status chance with the owner's feats applied, capped at 100
func _status_chance(ctx: AbilityContext) -> int:
	var chance := ability.status_chance
	for feat in actor.feats():
		chance = feat.modify_status_chance(ctx, ability.status, chance)
	return mini(chance, 100)


## Shoves `fighter` up to the ability's push_distance away from the actor and returns the route, path[0] being
## the cell it left. A wall, the map's edge or any other fighter stops it, and stopping short hurts
func _push(fighter: Character, ctx: AbilityContext) -> Array[Vector2i]:
	var path: Array[Vector2i] = [fighter.cell]
	var step := ability.push_direction(actor.cell, fighter.cell)
	while step != Vector2i.ZERO and path.size() <= ability.push_distance:
		var next := path[path.size() - 1] + step
		if not Pathfinder.is_walkable(next) or _is_occupied(next):
			break
		path.append(next)
	if path.size() > 1:
		fighter.cell = path[path.size() - 1]
	if path.size() - 1 < ability.push_distance:
		ctx.hit(fighter, rng.randi_range(1, AbilityData.PUSH_BLOCKED_DICE))
	return path


## Whether a fighter, standing or downed, or a bystander holds `cell`
func _is_occupied(cell: Vector2i) -> bool:
	if blocked_cells.has(cell):
		return true
	for other in fighters:
		if is_instance_valid(other) and other.cell == cell:
			return true
	return false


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


## bonus is a feat's addition for this target alone, on top of the shared roll
func _apply_to(fighter: Character, bonus := 0) -> int:
	if ability.effect == AbilityData.Effect.NONE:
		return 0
	var before := fighter.data.hp
	# Armor shrinks hits, never heals
	var amount: int
	if ability.effect == AbilityData.Effect.HEAL:
		var healed := roll.total + bonus
		if ability.revives:
			# Back on their feet with at least 1 HP, and without whatever was still ticking on them when they fell
			healed = maxi(healed, 1)
			fighter.status_effects = fighter.status_effects.filter(
				func(e: StatusEffectData) -> bool: return not e.is_harmful())
		fighter.heal(healed)
		# Heals cap at max HP, so report what actually came back rather than the raw roll
		amount = fighter.data.hp - before
	else:
		amount = fighter.take_hit(roll.total + bonus + actor.status_total(&"damage_delta") + actor.data.damage_bonus())
	var ability_name: String = ability.display_name if ability.display_name else String(ability.id)
	print(
		"[Command] ABILITY %s uses %s on %s, rolled %d for %d (hp %d→%d)"
		% [actor.name, ability_name, fighter.name, roll.total, amount, before, fighter.data.hp]
	)
	return amount


func describe() -> String:
	return "Ability(%s)" % (String(ability.id) if ability else "?")
