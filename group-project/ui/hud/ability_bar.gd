class_name AbilityBar
extends HBoxContainer
## The current actor's abilities, one button each, plus the button that ends the turn.
##
## The bar arms an ability; it does not fire one. A target comes from the grid, because an
## ability needs a cell or a unit and the bar has neither. Arming is a radio group: at most
## one ability is armed, and arming a second replaces the first.
##
## Nothing here duplicates the rules. A button is greyed out exactly when
## `TooltipText.is_payable()` says the command layer would refuse it, which is the pair of
## checks `AbilityCommand` itself makes.

## Emitted when the player arms an ability, or disarms with null.
signal ability_armed(ability: AbilityData)
signal end_turn_pressed()

@onready var _end_turn: Button = $EndTurn

var armed: AbilityData = null
var _actor: Character = null
var _buttons: Array[AbilityButton] = []


func _ready() -> void:
	_end_turn.pressed.connect(func() -> void: end_turn_pressed.emit())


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


## Re-reads what each button would cost and whether it could be paid. Called after every
## command, since spending an action changes what the rest of the bar will accept.
func refresh() -> void:
	# An armed ability whose cost has since been spent -- by a move, by the other action,
	# by its last use -- must not stay armed: its button is greyed out and so cannot be
	# clicked off, and a picked cell would go on taking the ability branch and failing.
	if armed != null and not TooltipText.is_payable(armed, _actor):
		armed = null
		ability_armed.emit(null)
	for button in _buttons:
		button.refresh()
		button.button_pressed = button.ability == armed
	# Ending the turn is the one thing that is always allowed while it is yours, so it
	# never greys out -- a player who has spent everything still needs the way out.
	_end_turn.disabled = _actor == null


## Disarms without firing anything, for a cancel or a turn ending.
func disarm() -> void:
	if armed == null:
		return
	armed = null
	refresh()
	ability_armed.emit(null)


func _build_button(ability: AbilityData, actor: Character, index: int) -> AbilityButton:
	var button := AbilityButton.new()
	button.name = "Ability%d" % index
	button.toggle_mode = true
	# Added before setup: the pip row is built in `_ready`, which only runs once the
	# button is in the tree.
	add_child(button)
	move_child(button, index)
	button.setup(ability, actor)
	button.pressed.connect(func() -> void: _toggle(ability))
	return button


func _toggle(ability: AbilityData) -> void:
	armed = null if armed == ability else ability
	refresh()
	ability_armed.emit(armed)
