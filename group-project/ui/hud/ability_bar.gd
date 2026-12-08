class_name AbilityBar
extends HFlowContainer
## The current actor's abilities, one button each, plus the button that ends the turn.
##
## It wraps. An `HBoxContainer` here held two abilities plus End turn only because the
## panel around it grows leftward past its authored width when its contents do not fit, so
## the fit was emergent rather than designed: four abilities reached within 18px of the unit
## info panel in the bottom-left corner, and a fifth would have sat on top of it. An
## `HFlowContainer` instead wraps a row that will not fit, and `Actions` has
## `grow_vertical = 0`, so the extra row grows upward into empty screen rather than sideways
## into another panel. The panel's authored width is now what decides where the bar wraps,
## and the widest single button is all the flow container ever demands of it.
##
## The bar arms an ability; it does not fire one. A target comes from the grid, because an
## ability needs a cell or a unit and the bar has neither. Arming is a radio group: at most
## one ability is armed, and arming a second replaces the first.
##
## Nothing here duplicates the rules. A button is greyed out exactly when
## `TooltipText.is_payable()` says the command layer would refuse it, which is the pair of
## checks `AbilityCommand` itself makes.
##
## The bar can be driven without a mouse: its buttons carry a declared focus ring and the
## first usable one takes the keyboard when a player turn starts. It gives the keyboard
## back the moment the turn's decision leaves the bar, because `InputController` stands
## down while any Control holds it -- a button left focused is a player who cannot move
## the cell cursor, with nothing on screen to explain why. The menus hit this first.

## Emitted when the player arms an ability, or disarms with null.
signal ability_armed(ability: AbilityData)
signal end_turn_pressed()

@onready var _end_turn: Button = $EndTurn

var armed: AbilityData = null
var _actor: Character = null
var _combat: Node = null
var _buttons: Array[AbilityButton] = []


func _ready() -> void:
	_end_turn.pressed.connect(func() -> void: end_turn_pressed.emit())


func set_combat(combat: Node) -> void:
	_combat = combat
	for button in _buttons:
		button.combat = combat


## Rebuilds the bar for `actor`. Null clears it, which is the state between turns and
## during an enemy's.
func show_actor(actor: Character) -> void:
	_actor = actor
	armed = null
	for button in _buttons:
		remove_child(button)
		button.queue_free()
	_buttons.clear()
	# Typed on purpose, and assigned only from the typed source: a ternary with a bare `[]`
	# on one side is an untyped Array, which this would refuse at runtime.
	if actor != null and actor.data != null:
		var abilities: Array[AbilityData] = actor.data.abilities
		for i in abilities.size():
			_buttons.append(_build_button(abilities[i], actor, i))
	# Driven by whether there is an actor, not by whether it has abilities: a unit with an
	# empty loadout still needs the way out of its turn, which lives on this bar.
	visible = actor != null
	refresh()
	_link_focus_ring()
	# Whether anything should then *take* the keyboard depends on which device the player
	# is holding, which the HUD asks `InputController`. The one half that is not a choice
	# is the release: a bar with no actor has no button worth focusing, and focus left on a
	# freed one stands the world's input down for the rest of the fight.
	if actor == null:
		release_keyboard()


## Puts the keyboard on the first thing the actor can actually do. Greyed-out buttons are
## skipped: Godot will not focus a disabled Button at all, so a turn whose first ability
## is unaffordable would otherwise start with the focus nowhere, which reads as the bar
## ignoring the pad.
func focus_first() -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	for button in _buttons:
		if not button.disabled:
			button.grab_focus()
			return
	if _end_turn != null and not _end_turn.disabled:
		_end_turn.grab_focus()


## Hands the keyboard back to the world, so `InputController` starts accepting again. Only
## ever releases focus this bar holds -- a menu that opened over the fight owns it instead,
## and stealing it from there would leave that menu undriveable.
func release_keyboard() -> void:
	var holder := _keyboard_holder()
	if holder != null:
		holder.release_focus()


## Whether one of this bar's own buttons currently has the keyboard. The caller needs this
## to tell "the player is choosing an action" from "the player is pointing at the board",
## which are the two halves of a turn and the two ends of the cancel toggle.
func holds_keyboard() -> bool:
	return _keyboard_holder() != null


func _keyboard_holder() -> Control:
	if not is_inside_tree():
		return null
	var holder := get_viewport().gui_get_focus_owner()
	return holder if holder != null and is_ancestor_of(holder) else null


## Every button gets its neighbours named rather than inheriting tree order. Two reasons:
## the end-turn button is authored in the scene while the abilities are added in front of
## it at runtime, so tree order is only accidentally the row order; and the ring wraps, so
## holding a direction cannot walk focus off the end of the bar and out of the HUD.
##
## All four directions are named, not just left and right, because the bar wraps: once
## there are two rows, up and down are directions a pad player will press, and a direction
## Godot has no neighbour for falls back to a geometric search that can land on a control
## outside the bar. Up and down walk the same linear order as left and right rather than
## the row above and below. On a two-row bar that is the row above and below for most of
## the buttons anyway, and it is the only mapping available here: `_link_focus_ring()` runs
## inside `show_actor()`, before the flow container has laid anything out, so there are no
## rects yet to work real rows out from.
func _link_focus_ring() -> void:
	var ring: Array[Button] = []
	for button in _buttons:
		ring.append(button)
	if _end_turn != null:
		ring.append(_end_turn)
	for i in ring.size():
		var previous := ring[(i - 1 + ring.size()) % ring.size()]
		var next := ring[(i + 1) % ring.size()]
		var back := ring[i].get_path_to(previous)
		var forward := ring[i].get_path_to(next)
		ring[i].focus_mode = Control.FOCUS_ALL
		ring[i].focus_neighbor_left = back
		ring[i].focus_neighbor_right = forward
		ring[i].focus_neighbor_top = back
		ring[i].focus_neighbor_bottom = forward
		ring[i].focus_previous = back
		ring[i].focus_next = forward


## Re-reads what each button would cost and whether it could be paid. Called after every
## command, since spending an action changes what the rest of the bar will accept.
func refresh() -> void:
	# An armed ability whose cost has since been spent -- by a move, by the other action,
	# by its last use -- must not stay armed: its button is greyed out and so cannot be
	# clicked off, and a picked cell would go on taking the ability branch and failing.
	var auto_disarmed := armed != null and not TooltipText.is_payable(armed, _actor)
	if auto_disarmed:
		armed = null
	for button in _buttons:
		button.refresh()
		button.button_pressed = button.ability == armed
	# Ending the turn is the one thing that is always allowed while it is yours, so it
	# never greys out -- a player who has spent everything still needs the way out.
	_end_turn.disabled = _actor == null
	# Emit only after button disabled states are current, because listeners may grab focus
	# onto the first non-disabled button when an ability disarms.
	if auto_disarmed:
		ability_armed.emit(null)
	elif visible and _actor != null:
		var holder := _keyboard_holder() as BaseButton
		if holder != null and holder.disabled:
			focus_first()


## Disarms without firing anything, for a cancel or a turn ending.
func disarm() -> void:
	if armed == null:
		return
	armed = null
	refresh()
	ability_armed.emit(null)


## Short explanation for the first greyed-out action. Detailed hover tooltips still
## explain each action separately.
func unavailable_hint() -> String:
	for button in _buttons:
		if button.disabled:
			var reason := TooltipText.refusal(button.ability, _actor, _combat)
			if not reason.is_empty():
				return "%s: %s" % [button.text, reason]
	return ""


func _build_button(ability: AbilityData, actor: Character, index: int) -> AbilityButton:
	var button := AbilityButton.new()
	button.name = "Ability%d" % index
	button.toggle_mode = true
	# Added before setup: the pip row is built in `_ready`, which only runs once the
	# button is in the tree.
	add_child(button)
	move_child(button, index)
	button.setup(ability, actor, _combat)
	button.pressed.connect(func() -> void: _toggle(ability))
	return button


func _toggle(ability: AbilityData) -> void:
	armed = null if armed == ability else ability
	refresh()
	ability_armed.emit(armed)
