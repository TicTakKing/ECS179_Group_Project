class_name SecondBreathFeat
extends Feat
## Once per fight, a hit that leaves the owner standing under 25% HP heals them 1d6


func on_hit_taken(ctx: AbilityContext) -> void:
	var owner := ctx.target
	if owner.is_knocked_out() or owner.feat_memory.has(id) or owner.data.hp >= owner.data.max_hp * 0.25:
		return
	owner.feat_memory[id] = true
	# Straight onto the owner, who is this hit's target, so the number shown is the hit less the heal
	owner.heal(ctx.rng.randi_range(1, 6))
