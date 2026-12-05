class_name CombatHud
extends Control
## The combat UI: turn order, who is acting, what they can still do, and the way out of a
## turn.
##
## It drives a turn through `CombatManager`'s three public calls -- `move_current(cell)`,
## `use_ability(ability, target)` and `end_turn()` -- and through nothing else. All three
## validate internally and return false on anything illegal, so the HUD never re-checks a
## rule: it greys out what would return false and lets the command layer have the last
## word. Where the two could disagree, the command layer wins by construction.
##
## Targeting is split in two on purpose. The bar arms an ability; the grid picks the
## target, because an ability needs a cell or a unit and a button has neither. With nothing
## armed, a picked cell is a move instead -- the same gesture, read against what the player
## has armed.
##
## That split is also what the keyboard follows for a player on a gamepad. The bar holds
## the keyboard while the question is *what* to do and gives it up once the question is
## *where*: arming releases it so the cell cursor can be stepped, a landed ability takes it
## back, and `cancel` toggles between the two ends so neither is ever unreachable with the
## turn still live. A turn ending releases it whatever happened, because `InputController`
## stands down while any Control holds it.
##
## None of that happens for a mouse and keyboard, which is why every grab asks
## `InputController.is_pad_driving()` first. A focused Button eats Space and Enter -- both
## of which are `confirm` -- and the arrow keys, so grabbing focus for a player who did not
## need it fires their first ability for them.

signal ability_armed_changed(ability: AbilityData)

## Pressing an occupied cell with nothing armed still moves, rather than refusing. Walking
## into someone is `MoveCommand`'s business to reject, not the HUD's.
@export var combat_path: NodePath = ^"../../Combat"
@export var input_path: NodePath = ^"../../InputController"

## Takes the party's turns away from the AI and gives them to this UI.
##
## Off by default, because combat has no camera of its own yet: with nothing to pick cells
## against, a player turn could only ever be ended, and the demo would stop playing itself.
## Turn it on when combat gets a view. Everything below is wired either way.
@export var drive_player_turns: bool = false

@onready var _turn_order: TurnOrderBar = $TurnOrder/Entries
@onready var _unit_info: UnitInfoPanel = $UnitInfo/Fields
@onready var _ability_bar: AbilityBar = $Actions/Bar
@onready var _hover_panel: PanelContainer = $HoverInfo
@onready var _hover_label: Label = $HoverInfo/Label

var _combat: Node = null
var _input: InputController = null
var _actor: Character = null
var _bar_actor: Character = null
var _hovered: Variant = null
var _hover_info: Dictionary = {}


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat = get_node_or_null(combat_path)
	if _combat == null:
		push_warning("CombatHud: no CombatManager at '%s'" % combat_path)
	elif drive_player_turns:
		_claim_player_turns()
	_input = get_node_or_null(input_path) as InputController
	if _input != null:
		_input.cell_selected.connect(_on_cell_selected)
		_input.cancel_pressed.connect(_on_cancel)
		_input.input_device_changed.connect(_on_input_device_changed)
	EventBus.turn_started.connect(_on_turn_started)
	EventBus.combat_state_changed.connect(_on_combat_state_changed)
	EventBus.combat_ended.connect(_on_combat_ended)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.cell_hovered.connect(_on_cell_hovered)
	EventBus.cell_hover_cleared.connect(_on_cell_hover_cleared)
	if EventBus.has_signal(&"ability_used"):
		EventBus.connect(&"ability_used", _on_ability_used)
	_ability_bar.ability_armed.connect(_on_ability_armed)
	_ability_bar.end_turn_pressed.connect(end_turn)


func armed_ability() -> AbilityData:
	return _ability_bar.armed if _ability_bar != null else null


func hover_text() -> String:
	if _hover_panel == null or not _hover_panel.visible or _hover_label == null:
		return ""
	return _hover_label.text


## Takes the party's turns off the AI. Re-asserted on entering combat as well as at
## `_ready`, so it does not matter whether a battle started before this node existed.
func _claim_player_turns() -> void:
	if _combat != null and drive_player_turns:
		_combat.auto_play_party = false


func _on_state_changed(new_state: int) -> void:
	# PAUSE keeps the fight alive underneath, so the HUD stays up with it,
	# but release bar focus so a focused button does not sit behind the pause menu.
	if new_state == GameManager.State.PAUSE:
		_ability_bar.release_keyboard()
		return
	if new_state == GameManager.State.COMBAT:
		_claim_player_turns()
	visible = new_state == GameManager.State.COMBAT
	if not visible:
		_clear()
	elif GameManager.previous_state == GameManager.State.PAUSE:
		_hand_keyboard_to_bar()


func _on_combat_ended(_won: bool) -> void:
	_clear()


func _clear() -> void:
	_actor = null
	_bar_actor = null
	_hovered = null
	_hover_info = {}
	_ability_bar.show_actor(null)
	_unit_info.show_actor(null)
	_turn_order.set_combatants([])
	_refresh_hover()


func _on_turn_started(actor: Node) -> void:
	_actor = actor as Character
	# Not only from `state_changed`: if a turn begins before this node has handled the
	# change into COMBAT, the panels would fill up behind a hidden HUD and the first turn
	# could not be played.
	if GameManager.is_state(GameManager.State.COMBAT):
		visible = true
	# Initiative is rolled once per battle, so the queue is built the first time a turn
	# begins and only re-marked after that.
	if _turn_order.is_empty():
		_turn_order.set_combatants(combatants())
	_turn_order.mark_current(_actor)
	_unit_info.show_actor(_actor)
	# The bar belongs to whoever is acting, and it is only usable when that is the player.
	var mine := _is_player_turn()
	_bar_actor = _actor if mine else null
	# The frame comes down with its contents, rather than sitting empty between turns, and
	# goes up *before* the bar is filled: the bar grabs the keyboard as it fills, and a
	# control cannot take focus while an ancestor is still hidden.
	($Actions as Control).visible = mine
	_ability_bar.show_actor(_bar_actor)
	_hand_keyboard_to_bar()
	($UnitInfo as Control).visible = _actor != null and is_instance_valid(_actor)
	_refresh_hover()


func _on_combat_state_changed() -> void:
	if not GameManager.is_state(GameManager.State.COMBAT) or _combat == null:
		return
	var next_actor := _combat.current_actor as Character
	if next_actor != _actor:
		_actor = next_actor
		_unit_info.show_actor(_actor)
		($UnitInfo as Control).visible = _actor != null and is_instance_valid(_actor)
	var mine := _is_player_turn()
	var wanted_bar := _actor if mine else null
	($Actions as Control).visible = mine
	if wanted_bar != _bar_actor:
		_bar_actor = wanted_bar
		_ability_bar.show_actor(_bar_actor)
		_hand_keyboard_to_bar()
	else:
		# Mid-turn: a refresh re-reads the rules and must not move the keyboard, or every
		# command the player gave would snatch it back off the board.
		_ability_bar.refresh()
	_unit_info.refresh()
	if _actor != null and is_instance_valid(_actor):
		_turn_order.mark_current(_actor)
	_refresh_hover()


func _on_ability_used(
	_actor_used: Node = null,
	_target: Node = null,
	_ability: Resource = null,
	_amount: int = 0,
) -> void:
	_on_combat_state_changed()


## Everyone in the fight. `CombatManager` keeps its roster private and parents each
## combatant to itself, so this reads the children; a public `turn_order()` on the manager
## would be better and is recorded in SPEC.
func combatants() -> Array[Character]:
	var all: Array[Character] = []
	if _combat == null:
		return all
	for child in _combat.get_children():
		# `_clear_fighters()` frees the previous battle's actors with `queue_free`, so they
		# are still children until the end of the frame. A battle starting in that same
		# frame would otherwise list the dying roster alongside the new one.
		if child is Character and not child.is_queued_for_deletion():
			all.append(child as Character)
	return all


## The living combatant standing on `cell`, or null. Units have no collision shapes, so a
## cell is the only handle a click has on a unit (#14).
func occupant_of(cell: Vector2i) -> Character:
	for actor in combatants():
		if actor.cell == cell and not actor.is_knocked_out():
			return actor
	return null


## Who `ability` would be used on if the player picked `cell`, or null if nothing there
## suits it.
##
## This is target *resolution*, not a rules check: `AbilityData.target` says what an
## ability is aimed at, and the UI has to honour that to turn a cell into the `Character`
## the command takes. `AbilityCommand` does not check sides at all today, so without this
## an armed sword lands on an ally and a potion meant for yourself heals an enemy. That it
## is checked here and not there is a gap, and it is in SPEC.
func _target_for(ability: AbilityData, cell: Vector2i) -> Character:
	if ability.target == AbilityData.Target.SELF:
		# Aimed at yourself whatever cell was picked, as long as it was your own.
		return _actor if _actor != null and _actor.cell == cell else null
	if _actor == null:
		return null
	var occupant := occupant_of(cell)
	if occupant == null:
		return null
	match ability.target:
		AbilityData.Target.ENEMY:
			return occupant if occupant.is_player_side != _actor.is_player_side else null
		AbilityData.Target.ALLY:
			return occupant if occupant.is_player_side == _actor.is_player_side else null
		_:
			return occupant


func _is_player_turn() -> bool:
	return (
		GameManager.is_state(GameManager.State.COMBAT)
		and drive_player_turns
		and _actor != null
		and is_instance_valid(_actor)
		and _actor.is_player_side
		and _combat != null
		and not bool(_combat.auto_play_party)
	)


## A picked cell means "use the armed ability on whoever is standing there" if something is
## armed, and "walk there" if nothing is.
func _on_cell_selected(cell: Vector2i) -> void:
	if not _is_player_turn() or _combat == null:
		return
	var armed := _ability_bar.armed
	if armed == null:
		_combat.move_current(cell)
		_after_command()
		return
	var target := _target_for(armed, cell)
	if target == null and armed.target != AbilityData.Target.CELL:
		# Nothing the ability will accept is standing there. Stay armed: the player has
		# not changed their mind, they have missed.
		return
	if _combat.use_ability(armed, target):
		_ability_bar.disarm()
	_after_command()


## Cancel disarms before it does anything else, so backing out of a mis-click never ends
## the turn by accident.
##
## On a pad it is also the way between the bar and the board, and it has to work in both
## directions. With something armed it drops the ability and the bar takes the keyboard
## back. With nothing armed it is a toggle: from the bar it hands the keyboard to the cell
## cursor, and from the board it brings it back. A one-way release is what leaves a pad
## player on the board with no way to reach End Turn and the turn still live.
func _on_cancel() -> void:
	if not visible or not GameManager.is_state(GameManager.State.COMBAT):
		return
	if _ability_bar.armed != null:
		_ability_bar.disarm()  # Hands the keyboard back through `_on_ability_armed`.
		return
	if _ability_bar.holds_keyboard():
		_ability_bar.release_keyboard()
	else:
		_hand_keyboard_to_bar()


## Arming is the handover: the target has to come off the grid, so the bar cannot still be
## holding the keyboard that moves the cell cursor. Disarming is the handover back, and it
## covers the ability that has just landed as well as the one the player changed their mind
## about -- `_on_cell_selected` disarms once a command goes through, and without this the
## pad would be left pointing at a board with nothing left to point at.
func _on_ability_armed(ability: AbilityData) -> void:
	if ability != null:
		_ability_bar.release_keyboard()
	else:
		_hand_keyboard_to_bar()
	_after_command()
	ability_armed_changed.emit(ability)


## Gives the bar the keyboard when a pad is what the player is holding, and makes sure
## nothing of ours is holding it otherwise.
func _hand_keyboard_to_bar() -> void:
	if _bar_actor != null and _is_player_turn() and _pad_driving() and _ability_bar.armed == null:
		_ability_bar.focus_first()
	else:
		_ability_bar.release_keyboard()


func _on_input_device_changed(using_pad: bool) -> void:
	if not using_pad:
		_ability_bar.release_keyboard()


func _pad_driving() -> bool:
	return _input != null and _input.is_pad_driving()


## Ends the turn through the manager. Disarms first, because an ability left armed would
## otherwise be waiting when the next turn arrives.
func end_turn() -> void:
	if not _is_player_turn() or _combat == null:
		return
	_ability_bar.disarm()
	_combat.end_turn()


func _on_cell_hovered(cell: Vector2i, info: Dictionary) -> void:
	if not GameManager.is_state(GameManager.State.COMBAT):
		return
	_hovered = cell
	_hover_info = info
	_refresh_hover()


func _on_cell_hover_cleared() -> void:
	_hovered = null
	_hover_info = {}
	_refresh_hover()


## Re-reads everything a command could have changed. The HUD holds no copy of the rules, so
## refreshing is how it stays honest rather than how it stays in sync.
func _after_command() -> void:
	_unit_info.refresh()
	_ability_bar.refresh()
	if _actor != null and is_instance_valid(_actor):
		_turn_order.mark_current(_actor)
	_refresh_hover()


func _refresh_hover() -> void:
	if _hover_panel == null or _hover_label == null:
		return
	if not visible or not _is_player_turn() or _hovered == null or _combat == null:
		_hover_panel.visible = false
		_hover_label.text = ""
		return
	var cell: Vector2i = _hovered
	var armed := _ability_bar.armed
	var result: Array = (
		_armed_hover_readout(armed, cell) if armed != null else _move_hover_readout(cell)
	)
	var text: String = result[0]
	var variation: StringName = result[1]
	_hover_label.text = text
	_hover_label.theme_type_variation = variation
	_hover_panel.visible = text != ""


func _armed_hover_readout(armed: AbilityData, cell: Vector2i) -> Array:
	var ability_name: String = armed.display_name if armed.display_name != "" else String(armed.id)
	var target := _target_for(armed, cell)
	if target != null:
		var valid: Array[Character] = _combat.targets_for(armed)
		if valid.has(target):
			return ["%s -> %s" % [ability_name, _character_label(target)], &"TooltipName"]
		return ["%s: out of range" % ability_name, &"Unavailable"]
	if occupant_of(cell) != null:
		return ["%s: invalid target" % ability_name, &"Unavailable"]
	return ["%s: pick a target" % ability_name, &"Figures"]


func _move_hover_readout(cell: Vector2i) -> Array:
	var reach: Dictionary[Vector2i, int] = _combat.reachable_cells()
	if reach.has(cell):
		var steps: int = reach[cell]
		return ["Move: %d %s" % [steps, "step" if steps == 1 else "steps"], &"TooltipName"]
	var occupant := occupant_of(cell)
	if occupant == _actor:
		return ["%s (acting)" % _character_label(_actor), &"Figures"]
	if occupant != null:
		if occupant.data != null:
			return [
				"%s  HP %d/%d" % [_character_label(occupant), occupant.data.hp, occupant.data.max_hp],
				&"Figures",
			]
		return [_character_label(occupant), &"Figures"]
	var grid := Pathfinder.get_grid()
	var walkable := grid.is_walkable(cell) if grid != null else bool(_hover_info.get("walkable", true))
	if not walkable:
		return ["Blocked", &"Unavailable"]
	if _actor.moves_left <= 0:
		return ["No moves left", &"Unavailable"]
	return ["Out of move range", &"Unavailable"]


static func _character_label(character: Character) -> String:
	if character == null:
		return ""
	if character.data != null and character.data.display_name != "":
		return character.data.display_name
	return String(character.name)
