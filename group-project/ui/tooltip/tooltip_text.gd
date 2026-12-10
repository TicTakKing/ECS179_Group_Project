class_name TooltipText
extends RefCounted
## Composes the text of an ability tooltip from live data, every time a tooltip opens.
##
## All dynamic context and numeric figures live in tooltips rather than on the control
## faces, so the 640x480 layout is never driven by text length and the frame art never
## needs a number plate baked into it. That only works if the figures are true at the
## moment of the hover: `Control._make_custom_tooltip()` fires per hover, so these are
## built fresh from the current `AbilityData` plus the acting unit and never cached.
##
## A tooltip must never show a figure the command layer would not honour, so the numbers
## here are read from the same places `AbilityCommand` checks: `AbilityData` for dice,
## range and cost, `CharacterStats.modifier()` for the stat bonus, `PartyMemberData`'s
## `uses_left` for the uses, and `Character`'s `has_action` / `has_bonus_action` for
## whether it is payable right now.

## Returned by `for_ability()`. Three registers, separated by colour rather than by size,
## because the theme has exactly one font size.
class Lines extends RefCounted:
	## Ability name, accent colour.
	var name: String = ""
	## The figures block: dice, range, cost, uses. Dim colour, one figure per line.
	var figures: PackedStringArray = []
	## Why the command layer would refuse this ability right now, or empty if it would
	## accept it. Danger colour, so a greyed-out button says what is wrong with it.
	var unavailable: String = ""
	## Prose. Body colour.
	var description: String = ""

	func figures_text() -> String:
		return "\n".join(figures)


const COST_LABELS := {
	AbilityData.Cost.ACTION: "Action",
	AbilityData.Cost.BONUS_ACTION: "Bonus action",
	AbilityData.Cost.ACTION_AND_BONUS: "Action + bonus action",
}

## `CharacterStats.uses` leaves unlimited abilities out, so a lookup miss is what "no
## limit" looks like. Negative, because zero is a real -- if degenerate -- use count.
const UNLIMITED := -1

const TARGET_LABELS := {
	AbilityData.Target.ENEMY: "an enemy",
	AbilityData.Target.ALLY: "an ally",
	AbilityData.Target.SELF: "yourself",
	AbilityData.Target.CELL: "a cell",
}


## Tooltip for `ability` as `actor` would use it now. `actor` may be null on a screen with
## no current actor, in which case the stat modifier and the uses are left out rather than
## guessed at. When `combat` is supplied for its `current_actor`, refusal text comes from
## `CombatManager.why_not()`.
static func for_ability(ability: AbilityData, actor: Variant, combat: Variant = null) -> Lines:
	var lines := Lines.new()
	if ability == null:
		lines.name = "—"
		return lines
	var live_actor: Character = actor as Character if is_instance_valid(actor) else null
	var live_combat: Node = combat as Node if is_instance_valid(combat) else null
	lines.name = ability.display_name if ability.display_name != "" else String(ability.id)
	# The member, not its class sheet, so a +1 stat feat shows in the figures
	var stats: PartyMemberData = live_actor.data if live_actor != null and live_actor.data != null else null
	lines.figures = _figures(ability, live_actor, stats)
	lines.unavailable = refusal(ability, live_actor, live_combat)
	lines.description = _description(ability)
	return lines


static func _figures(
	ability: AbilityData, actor: Character, stats
) -> PackedStringArray:
	var out: PackedStringArray = []
	if ability.effect != AbilityData.Effect.NONE:
		out.append("%s  %s" % [_effect_word(ability), _amount(ability, stats)])
	if ability.element != Element.Type.NONE:
		out.append("Element  %s" % Element.label(ability.element))
	out.append("Range  %s" % _range(ability))
	if ability.area_radius > 0:
		var shape := String(GridModel.AreaShape.keys()[ability.area_shape]).to_lower()
		var who := {AbilityData.Affects.ENEMIES: "enemies", AbilityData.Affects.ALLIES: "allies",
			AbilityData.Affects.ALL: "everyone"}[ability.affects] as String
		out.append("Area  %s, %d cell%s, %s" % [shape, ability.area_radius,
			"" if ability.area_radius == 1 else "s", who])
	if ability.needs_clear_line:
		out.append("Needs a clear line")
	if ability.push_distance > 0:
		out.append("Pushes  %d cells away, 1d%d more if stopped short" % [ability.push_distance, AbilityData.PUSH_BLOCKED_DICE])
	if ability.teleports:
		out.append("Teleports to an empty cell")
	out.append("Cost  %s" % COST_LABELS.get(ability.cost, "—"))
	var uses := _uses_text(ability, actor)
	if uses != "":
		out.append("Uses  %s" % uses)
	if ability.status != null:
		var chance := "" if ability.status_chance >= 100 else ", %d%% chance" % ability.status_chance
		out.append("Applies  %s%s" % [ability.status.summary(), chance])
	if ability.cleanses:
		out.append("Removes harmful effects")
	if ability.revives:
		out.append("Revives a downed ally")
	return out


static func _effect_word(ability: AbilityData) -> String:
	return "Heals" if ability.effect == AbilityData.Effect.HEAL else "Damage"


## The dice spelled out, then the span they can actually roll. `AbilityData.roll()` adds
## the user's modifier for `stat`, so the span shifts with whoever is holding it -- which
## is the whole reason this is composed per hover instead of written on the button.
## stats is a PartyMemberData or a bare CharacterStats, both answer modifier()
static func _amount(ability: AbilityData, stats) -> String:
	var dice := "%dd%d" % [ability.dice_count, ability.dice_sides]
	if stats == null:
		return dice
	var modifier: int = stats.modifier(ability.stat)
	var label := String(CharacterStats.STAT_LABELS.get(ability.stat, &""))
	# Endless mode's INT passive adds to every damaging ability and never to a heal
	var passive: int = 0
	if stats is PartyMemberData and ability.effect == AbilityData.Effect.DAMAGE:
		passive = stats.damage_bonus()
	# `Roll.total` is unclamped, but `CharacterStats.damage_taken` floors a non-positive
	# total at zero, so a negative low end is a figure nothing could ever produce. The span
	# is before the target's armor either way, which is how the rules doc states damage.
	var low := maxi(0, ability.dice_count + modifier + passive)
	var high := maxi(0, ability.dice_count * ability.dice_sides + modifier + passive)
	var text := dice if modifier == 0 else "%s%+d %s" % [dice, modifier, label]
	if passive != 0:
		text += ", %+d INT bonus" % passive
	return "%s  (%d-%d)" % [text, low, high]


static func _range(ability: AbilityData) -> String:
	if ability.max_range == 0:
		return "self"
	if ability.min_range == ability.max_range:
		return "%d cell" % ability.max_range if ability.max_range == 1 else "%d cells" % ability.max_range
	return "%d-%d cells" % [ability.min_range, ability.max_range]


## Empty for an unlimited ability, so the figures block does not carry a line that says
## nothing. Limited abilities are spell slots refilled at pyres, not cooldowns, so what
## the player needs is a count left, not a timer.
static func _uses_text(ability: AbilityData, actor: Variant) -> String:
	var live_actor: Character = actor as Character if is_instance_valid(actor) else null
	if live_actor == null or live_actor.data == null or live_actor.data.stats == null:
		return ""
	# Absent from the preset means unlimited, which earns no line at all. Present and zero
	# means a limited ability nobody gave any uses, which is worth saying out loud.
	var maximum := live_actor.data.max_uses(ability)
	if maximum == UNLIMITED:
		return ""
	var left := int(live_actor.data.uses_left.get(ability, maximum))
	return "%d of %d left" % [left, maximum]


## AbilityData carries no description field yet (see SPEC, Open questions), so the prose is
## derived from the ability's own shape rather than invented. Swap this for the resource's
## text the moment the field exists -- the tooltip is already the only place prose is read.
static func _description(ability: AbilityData) -> String:
	var verb := "Restores" if ability.effect == AbilityData.Effect.HEAL else "Strikes"
	var target := String(TARGET_LABELS.get(ability.target, "a target"))
	if ability.revives:
		return "Brings a downed ally back to their feet."

	if ability.effect == AbilityData.Effect.NONE and ability.status == null and ability.cleanses:
		return "Removes harmful effects from %s." % target
	if ability.effect == AbilityData.Effect.NONE:
		var status_name := ability.status.display_name if ability.status != null else "nothing"
		if ability.area_radius > 0:
			return "Applies %s to everyone it catches around a cell." % status_name
		return "Applies %s to %s." % [status_name, target]
	if ability.target == AbilityData.Target.SELF:
		return "%s your own health." % verb if ability.effect == AbilityData.Effect.HEAL else "Used on yourself."
	if ability.area_radius > 0:
		return "%s %s and everything within %d cells of it." % [verb, target, ability.area_radius]
	return "%s %s." % [verb, target]


## Whether the command layer would accept `ability` from `actor` right now, ignoring the
## target. The ability bar greys a button out on this, and the tooltip must agree with it:
## the UI does not duplicate the rules, it reflects what `use_ability()` would return.
static func is_payable(ability: AbilityData, actor: Variant) -> bool:
	var live_actor: Character = actor as Character if is_instance_valid(actor) else null
	if ability == null or live_actor == null or live_actor.data == null:
		return false
	return live_actor.can_pay(ability.cost) and live_actor.data.can_use(ability)


## Why `use_ability()` would refuse right now, or empty if it would not. A greyed-out
## button that does not say why is the same as a button that is lying, so this is the line
## the tooltip shows in the danger colour. Delegates to `CombatManager.why_not()` when
## `combat` is passed for its `current_actor`, and falls back to standalone cost/use checks
## when called without a combat manager.
static func refusal(ability: AbilityData, actor: Variant, combat: Variant = null) -> String:
	var live_actor: Character = actor as Character if is_instance_valid(actor) else null
	var live_combat: Node = combat as Node if is_instance_valid(combat) else null
	if ability == null or live_actor == null or live_actor.data == null:
		return ""
	if (
		live_combat != null
		and live_combat.get(&"current_actor") == live_actor
		and live_combat.has_method(&"why_not")
	):
		return String(live_combat.why_not(ability))
	if is_payable(ability, live_actor):
		return ""
	if not live_actor.data.can_use(ability):
		return "No uses left"
	match ability.cost:
		AbilityData.Cost.BONUS_ACTION:
			return "Bonus action already spent"
		AbilityData.Cost.ACTION_AND_BONUS:
			return "Needs both the action and the bonus action"
		_:
			return "Action already spent"
