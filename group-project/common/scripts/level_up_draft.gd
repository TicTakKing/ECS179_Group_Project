class_name LevelUpDraft
extends RefCounted
## Draws a member's level-up offers from their class pool, and applies the one they take

## The level the next pick belongs to: 2 for the first, 3 for the second...
## Counted from what's been taken, so a late recruit owing 2 picks draws a level-2 offer, then a level-3 one
static func pick_level(member: PartyMemberData) -> int:
	return member.learned_abilities.size() + member.feats.size() + 2


## Seeded by the run, the member and the pick, so retrying or reopening the picker offers the same cards
static func rng_for(member: PartyMemberData) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([PartyManager.run_seed, member.id, pick_level(member)])
	return rng


## Up to count cards, weighted, and twice as likely per earlier pick sharing a tag
## Feats at odd levels and abilities at even ones, so the ability bar stays near 5 buttons. A pool with
## none of the wanted kind left offers the other kind rather than nothing
## `level` 0 draws for the member's next pick, and a level above 1 draws for that level instead
static func offers(member: PartyMemberData, rng: RandomNumberGenerator, count := 3, level := 0) -> Array[Unlockable]:
	if level <= 1:
		level = pick_level(member)
	var taken: Array[Resource] = []
	taken.append_array(member.learned_abilities)
	taken.append_array(member.feats)
	var tag_counts := {}
	for u: Unlockable in member.stats.level_pool():
		if taken.has(_thing(u)):
			for tag in u.tags:
				tag_counts[tag] = tag_counts.get(tag, 0) + 1
	var open: Array[Unlockable] = []
	for u: Unlockable in member.stats.level_pool():
		if _thing(u) == null or u.min_level > level or _maxed(taken, u):
			continue
		if not u.requires.all(func(r: Unlockable) -> bool: return taken.has(_thing(r))):
			continue
		if u.requires_any.is_empty() or u.requires_any.any(func(r: Unlockable) -> bool: return taken.has(_thing(r))):
			open.append(u)
	var wants_feat := level % 2 == 1
	var candidates := open.filter(func(u: Unlockable) -> bool: return (u.feat != null) == wants_feat)
	if candidates.is_empty():
		candidates = open
	var weights: Array[float] = []
	for u: Unlockable in candidates:
		var weight := u.weight
		for tag in u.tags:
			weight *= 1.0 + tag_counts.get(tag, 0)
		weights.append(weight)
	var picked: Array[Unlockable] = []
	while picked.size() < count and not candidates.is_empty():
		var i := rng.rand_weighted(PackedFloat32Array(weights))
		picked.append(candidates[i])
		candidates.remove_at(i)
		weights.remove_at(i)
	return picked


static func take(member: PartyMemberData, u: Unlockable) -> void:
	if u.ability != null:
		member.learned_abilities.append(u.ability)
		if u.uses > 0:
			member.learned_uses[u.ability] = u.uses
			member.uses_left[u.ability] = u.uses
	else:
		# A +1 STR feat raises max HP, and the new HP comes with it rather than showing as a wound
		var max_before := member.max_hp
		member.feats.append(u.feat)
		if member.hp > 0:
			member.hp += member.max_hp - max_before
	member.picks_owed = maxi(0, member.picks_owed - 1)
	EventBus.party_changed.emit()


## Whether the member already took this card as many times as it allows
static func _maxed(taken: Array[Resource], u: Unlockable) -> bool:
	return u.max_takes > 0 and taken.count(_thing(u)) >= u.max_takes


static func _thing(u: Unlockable) -> Resource:
	return u.ability if u.ability != null else u.feat
