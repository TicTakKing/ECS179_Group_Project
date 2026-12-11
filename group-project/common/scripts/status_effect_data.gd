class_name StatusEffectData
extends Resource
## A timed effect on one fighter: HP each turn, armor, damage, movement or a lost turn.
## Lasts through duration_turns of its carrier's turns, counted down at the end of each.

@export var id: StringName = &""
@export var display_name: String = ""
@export var duration_turns: int = 1
@export var hp_per_turn: int = 0
## Added to the carrier's armor: Shield +2, Marked −2
@export var armor_delta := 0
## Added to each hit the carrier deals: Bless +1, Bane −1
@export var damage_delta := 0
## Added to the carrier's moves each turn: Slow −2, Haste +2, Rooted −99
@export var move_delta := 0
## The carrier loses its turns while this lasts: Stun
@export var skip_turn := false
## Reapplying refreshes the duration unless this is true
@export var stacks := false
## The first hit that would knock the carrier out leaves them on 1 HP instead, and ends the
## status: Saving Grace
@export var prevents_knockout := false
## Colour of the name that pops up over the carrier when this lands. Leave it see-through
## (the default) and the pop-up falls back to red for harmful statuses, green for helpful ones
@export var color := Color(0, 0, 0, 0)
## What this is made of, for synergies. Burning is fire, Freezing ice. NONE for utility statuses
@export var element := Element.Type.NONE


## Bad for whoever carries it, for Cleanse
func is_harmful() -> bool:
	return hp_per_turn < 0 or armor_delta < 0 or damage_delta < 0 or move_delta < 0 or skip_turn


## The colour the status pop-up is drawn in: `color` if one was picked, else red or green
func popup_color() -> Color:
	if color.a > 0.0:
		return color
	if element != Element.Type.NONE:
		return Element.color(element)
	return UiDesign.DANGER if is_harmful() else UiDesign.GOOD


## The name a player reads, falling back to the id for a status nobody named
func shown_name() -> String:
	return display_name if not display_name.is_empty() else String(id).capitalize()


## For tooltips, like "Slow: -2 move, 2 turns"
func summary() -> String:
	var parts: PackedStringArray = []
	if hp_per_turn != 0:
		parts.append("%+d HP/turn" % hp_per_turn)
	if armor_delta != 0:
		parts.append("%+d armor" % armor_delta)
	if damage_delta != 0:
		parts.append("%+d damage" % damage_delta)
	if move_delta != 0:
		parts.append("no movement" if move_delta <= -20 else "%+d move" % move_delta)
	if skip_turn:
		parts.append("loses a turn")
	if prevents_knockout:
		parts.append("survives one knockout on 1 HP")
	parts.append("%d turn%s" % [duration_turns, "" if duration_turns == 1 else "s"])
	return "%s: %s" % [display_name, ", ".join(parts)]
