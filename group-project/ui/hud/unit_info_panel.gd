class_name UnitInfoPanel
extends VBoxContainer
## Who is acting, what is left of them, and what they have left to spend this turn.
##
## Everything here is read from the actor on demand rather than mirrored into fields of its
## own: `Character` owns `has_action` / `has_bonus_action` / `moves_left`, `PartyMemberData`
## owns the HP, and a panel keeping its own copy is a panel that will eventually disagree
## with the fight.

@onready var _name: Label = $Name
@onready var _hp: Label = $Hp
@onready var _resources: Label = $Resources
@onready var _status: Label = $Status

var _actor: Character = null


func _get_tooltip(at_position: Vector2) -> String:
	for row: Label in [_hp, _resources, _status]:
		if row.visible and row.get_rect().has_point(at_position):
			return String(row.name)
	return ""


func _make_custom_tooltip(field: String) -> Object:
	var compose := _tooltip_lines.bind(field)
	var tooltip := GameTooltip.build(compose.call())
	tooltip.refresh = compose
	return tooltip


func _tooltip_lines(field: String) -> TooltipText.Lines:
	var lines := TooltipText.Lines.new()
	if not is_instance_valid(_actor) or _actor.data == null:
		return lines
	match field:
		"Hp":
			lines.name = "Health"
			lines.figures = ["%d / %d HP" % [_actor.data.hp, _actor.data.max_hp]]
		"Resources":
			lines.name = "Turn resources"
			lines.figures = [
				"Action available" if _actor.has_action else "Action spent",
				"Bonus action available" if _actor.has_bonus_action else "Bonus action spent",
				"%d / %d movement left" % [_actor.moves_left, _actor.data.move_range],
			]
		"Status":
			lines.name = "Status effects"
			for effect in _actor.status_effects:
				var title := String(effect.display_name)
				if title.is_empty():
					title = String(effect.id).capitalize()
				lines.figures.append(
					"%s (%d turn%s left)" % [
						title, effect.duration_turns, "" if effect.duration_turns == 1 else "s",
					]
				)
	return lines


## Follows `actor` until the next call. Reconnects `hp_changed` so a hit lands on the panel
## without anything polling.
func show_actor(actor: Character) -> void:
	var previous: Variant = _actor
	if is_instance_valid(previous) and (previous as Character).hp_changed.is_connected(_on_hp_changed):
		(previous as Character).hp_changed.disconnect(_on_hp_changed)
	_actor = actor
	if _actor != null and not _actor.hp_changed.is_connected(_on_hp_changed):
		_actor.hp_changed.connect(_on_hp_changed)
	refresh()


## Re-reads everything. Called after any command, because a move or an ability changes what
## is left to spend without changing HP.
func refresh() -> void:
	var known := _actor != null and is_instance_valid(_actor) and _actor.data != null
	visible = known
	if not known:
		return
	_name.text = "%s  (%s)" % [_actor.name, _actor.data.stats.display_name]
	_hp.text = "HP %d/%d" % [_actor.data.hp, _actor.data.max_hp]
	_hp.theme_type_variation = &"Unavailable" if _is_hurt_badly() else &"Figures"
	_resources.text = _resources_text()
	var statuses := _status_text()
	_status.text = statuses
	_status.visible = statuses != ""


func _is_hurt_badly() -> bool:
	return _actor.data.hp * 4 <= _actor.data.max_hp


## The three things a turn is spent on, named rather than numbered where they are a yes or
## a no. Spent ones are kept in the line instead of dropped, so the row does not reflow
## mid-turn and the player can see what has gone.
func _resources_text() -> String:
	var parts: PackedStringArray = []
	parts.append("Action" if _actor.has_action else "(action spent)")
	parts.append("Bonus" if _actor.has_bonus_action else "(bonus spent)")
	parts.append("Move %d/%d" % [_actor.moves_left, _actor.data.move_range])
	return "  ".join(parts)


func _status_text() -> String:
	var parts: PackedStringArray = []
	for effect in _actor.status_effects:
		var title := String(effect.display_name) if effect.display_name != "" else String(effect.id).capitalize()
		parts.append("%s %d" % [title, effect.duration_turns])
	return "  ".join(parts)


func _on_hp_changed(_current: int, _maximum: int) -> void:
	refresh()
