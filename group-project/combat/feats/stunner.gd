class_name StunnerFeat
extends Feat
## A Stun or Root that isn't certain lands 30 percentage points more often

const BONUS_PERCENT := 30


func modify_status_chance(_ctx: AbilityContext, effect: StatusEffectData, chance: int) -> int:
	# "Can't move" is what Rooted is: its move_delta is -99, far past any Slow
	var locks_down := effect.skip_turn or effect.move_delta <= -20
	if locks_down and chance < 100:
		return chance + BONUS_PERCENT
	return chance
