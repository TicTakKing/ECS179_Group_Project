class_name ScavengerFeat
extends Feat
## Knocking out an enemy has a 1 in 8 chance to give back a use of the limited ability with the fewest uses left

const REFUND_CHANCE := 0.125


func on_knockout(ctx: AbilityContext) -> void:
	if ctx.target.is_player_side == ctx.actor.is_player_side or ctx.rng.randf() >= REFUND_CHANCE:
		return
	var member := ctx.actor.data
	var pick: AbilityData = null
	var fewest := 0
	for ability in member.abilities:
		var most := member.max_uses(ability)
		if most == PartyMemberData.UNLIMITED:
			continue
		var left: int = member.uses_left.get(ability, most)
		# Only a spent one can take a use back, and the lowest wins, the earlier on the sheet on a tie
		if left < most and (pick == null or left < fewest):
			pick = ability
			fewest = left
	if pick != null:
		member.uses_left[pick] = fewest + 1
