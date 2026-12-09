class_name AbilityButton
extends Button
## One ability on the bar. It reflects the rules, it does not keep its own copy of them:
## whether it is greyed out comes from `TooltipText.is_payable()`, which is the pair of
## checks `use_ability()` itself makes.
##
## The face stays static: a name and a pip row. Every figure -- dice, range, cost, uses,
## status -- is in the tooltip, which keeps the 640x480 layout off text length and the
## frame art off number plates.

## The ability this button arms. Armed, not fired: the target comes from the grid.
var ability: AbilityData = null
## Whose turn it is. The same ability reads differently in different hands, so the tooltip
## needs the actor as much as it needs the ability.
var actor: Character = null
## Optional `CombatManager` node so live tooltips read `why_not()` directly.
var combat: Node = null

var _pips: UsesPips = null


func _ready() -> void:
	# Godot only asks for a tooltip when there is text to replace, so a control with a
	# custom tooltip still needs a non-empty `tooltip_text`.
	tooltip_text = " "
	_pips = UsesPips.new()
	_pips.name = "Pips"
	add_child(_pips)


func setup(p_ability: AbilityData, p_actor: Character, p_combat: Node = null) -> void:
	ability = p_ability
	actor = p_actor
	combat = p_combat
	text = ability.display_name if ability != null and ability.display_name != "" else "—"
	refresh()


func _live_actor() -> Character:
	var raw: Variant = actor
	return raw as Character if is_instance_valid(raw) else null


func _live_combat() -> Node:
	var raw: Variant = combat
	return raw as Node if is_instance_valid(raw) else null


## Re-reads the rules. Called after anything that could have spent a resource, because the
## bar must never offer what the command layer would refuse.
func refresh() -> void:
	var live_actor := _live_actor()
	disabled = not TooltipText.is_payable(ability, live_actor)
	if _pips == null:
		return
	if (
		ability == null
		or live_actor == null
		or live_actor.data == null
		or live_actor.data.stats == null
	):
		_pips.set_uses(0, 0)
		return
	# max_uses() covers learned abilities too, whose count lives on the member rather than the class sheet.
	# An unlimited ability answers UNLIMITED, which is no pips at all
	var maximum := maxi(0, live_actor.data.max_uses(ability))
	_pips.set_uses(int(live_actor.data.uses_left.get(ability, maximum)), maximum)


## Composed per hover, and kept fresh while it is open: a tooltip that outlives the figure
## it is quoting is a tooltip that lies.
func _make_custom_tooltip(_for_text: String) -> Object:
	var tooltip := GameTooltip.build(
		TooltipText.for_ability(ability, _live_actor(), _live_combat())
	)
	tooltip.refresh = func() -> TooltipText.Lines:
		return TooltipText.for_ability(ability, _live_actor(), _live_combat())
	return tooltip
