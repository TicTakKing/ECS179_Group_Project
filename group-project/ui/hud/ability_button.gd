class_name AbilityButton
extends Button
## One ability on the bar. It reflects the rules, it does not keep its own copy of them:
## whether it is greyed out comes from `TooltipText.is_payable()`, which is the pair of
## checks `use_ability()` itself makes.
##
## The face stays static: a name and a pip row. Every figure -- dice, range, cost, uses,
## accuracy -- is in the tooltip, which keeps the 640x480 layout off text length and the
## frame art off number plates.

## The ability this button arms. Armed, not fired: the target comes from the grid.
var ability: AbilityData = null
## Whose turn it is. The same ability reads differently in different hands, so the tooltip
## needs the actor as much as it needs the ability.
var actor: Character = null

var _pips: UsesPips = null


func _ready() -> void:
	# Godot only asks for a tooltip when there is text to replace, so a control with a
	# custom tooltip still needs a non-empty `tooltip_text`.
	tooltip_text = " "
	_pips = UsesPips.new()
	_pips.name = "Pips"
	add_child(_pips)


func setup(p_ability: AbilityData, p_actor: Character) -> void:
	ability = p_ability
	actor = p_actor
	text = ability.display_name if ability != null and ability.display_name != "" else "—"
	refresh()


## Re-reads the rules. Called after anything that could have spent a resource, because the
## bar must never offer what the command layer would refuse.
func refresh() -> void:
	disabled = not TooltipText.is_payable(ability, actor)
	if _pips == null:
		return
	if ability == null or actor == null or actor.data == null or actor.data.stats == null:
		_pips.set_uses(0, 0)
		return
	var maximum := int(actor.data.stats.uses.get(ability, 0))
	_pips.set_uses(int(actor.data.uses_left.get(ability, maximum)), maximum)


## Composed per hover, and kept fresh while it is open: a tooltip that outlives the figure
## it is quoting is a tooltip that lies.
func _make_custom_tooltip(_for_text: String) -> Object:
	var tooltip := GameTooltip.build(TooltipText.for_ability(ability, actor))
	tooltip.refresh = func() -> TooltipText.Lines:
		return TooltipText.for_ability(ability, actor)
	return tooltip
