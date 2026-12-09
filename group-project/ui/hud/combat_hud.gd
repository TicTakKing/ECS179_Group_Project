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

## The live HUD claims manual party turns and lets the player opt into autoplay.
## Standalone displays can leave this off to observe AI-controlled combat.
@export var drive_player_turns: bool = false

@onready var _turn_order: TurnOrderBar = $TurnOrder/Entries
@onready var _unit_info: UnitInfoPanel = $UnitInfo/Fields
@onready var _ability_bar: AbilityBar = $Actions/Bar
@onready var _hover_panel: PanelContainer = $HoverInfo
@onready var _hover_label: Label = $HoverInfo/Label
@onready var _unavailable_action: Label = $UnitInfo/Fields/UnavailableAction

## What autoplay would say if anything displayed it. There is no control for it any more:
## handing the party to the AI is a developer action on F8, not something a player at a
## public demo can reach (#200). Kept as text rather than dropped so the state is still
## reportable -- `autoplay_status()` is what the HUD contract reads, and it is the obvious
## thing to bind a debug overlay to if one ever wants it back on screen.
var _autoplay_status: String = "Auto: off"

var _combat: Node = null
var _input: InputController = null
var _actor: Character = null
var _bar_actor: Character = null
var _hovered: Variant = null
var _hover_info: Dictionary = {}
var _turn_notice_timer: SceneTreeTimer


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat = get_node_or_null(combat_path)
	if _combat == null:
		push_warning("CombatHud: no CombatManager at '%s'" % combat_path)
	else:
		if drive_player_turns:
			_claim_player_turns()
		if _combat.has_method(&"turn_status"):
			_turn_order.status_query = Callable(_combat, &"turn_status")
		if _combat.has_signal(&"manual_turn_exhausted"):
			_combat.connect(&"manual_turn_exhausted", _on_manual_turn_exhausted)
		_ability_bar.set_combat(_combat)
	_input = get_node_or_null(input_path) as InputController
	if _input != null:
		_input.combat_pointer_picker = _fighter_cell_at_pointer
		_input.cell_selected.connect(_on_cell_selected)
		_input.cancel_pressed.connect(_on_cancel)
		_input.input_device_changed.connect(_on_input_device_changed)
		if drive_player_turns:
			_input.party_autoplay_toggle_requested.connect(_toggle_autoplay)
	EventBus.turn_started.connect(_on_turn_started)
	EventBus.combat_state_changed.connect(_on_combat_state_changed)
	EventBus.combat_ended.connect(_on_combat_ended)
	EventBus.fighters_joined.connect(_on_fighters_joined)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.cell_hovered.connect(_on_cell_hovered)
	EventBus.cell_hover_cleared.connect(_on_cell_hover_cleared)
	if EventBus.has_signal(&"ability_used"):
		EventBus.connect(&"ability_used", _on_ability_used)
	_ability_bar.ability_armed.connect(_on_ability_armed)
	_ability_bar.end_turn_pressed.connect(end_turn)
	_refresh_autoplay()


func _exit_tree() -> void:
	if is_instance_valid(_input) and _input.combat_pointer_picker == _fighter_cell_at_pointer:
		_input.combat_pointer_picker = Callable()


func armed_ability() -> AbilityData:
	return _ability_bar.armed if _ability_bar != null else null


func hover_text() -> String:
	if _hover_panel == null or not _hover_panel.visible or _hover_label == null:
		return ""
	return _hover_label.text


## Fighters joining partway through, such as a boss's adds, take their places on a bar built when the fight began
func _on_fighters_joined(fighters: Array) -> void:
	var combat := _live_combat()
	if combat == null or _turn_order.is_empty():
		return
	var joined: Array[Character] = []
	for raw: Variant in fighters:
		var fighter: Character = raw as Character if is_instance_valid(raw) else null
		if fighter != null:
			joined.append(fighter)
	# All are already queued, so inserting earliest first makes each position count only fighters on the bar
	joined.sort_custom(func(a: Character, b: Character) -> bool:
		return combat.turn_position(a) < combat.turn_position(b)
	)
	for fighter in joined:
		_turn_order.add_combatant(fighter, combat.turn_position(fighter))
	_turn_order.mark_current(_live_actor())


func _live_combat() -> Node:
	var raw: Variant = _combat
	return raw as Node if is_instance_valid(raw) else null


func _live_actor() -> Character:
	var raw: Variant = _actor
	return raw as Character if is_instance_valid(raw) else null


## Reset the default when entering a new fight. Resuming from pause keeps the selected mode.
func _claim_player_turns() -> void:
	var combat := _live_combat()
	if combat != null and drive_player_turns:
		combat.auto_play_party = false


func _on_state_changed(new_state: int) -> void:
	# PAUSE keeps the fight alive underneath, so the HUD stays up with it,
	# but release bar focus so a focused button does not sit behind the pause menu.
	if new_state == GameManager.State.PAUSE:
		_ability_bar.release_keyboard()
		return
	if new_state == GameManager.State.COMBAT and GameManager.previous_state != GameManager.State.PAUSE:
		_claim_player_turns()
		_refresh_autoplay()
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
	_turn_notice_timer = null
	_ability_bar.show_actor(null)
	_unit_info.show_actor(null)
	_turn_order.set_combatants([])
	_refresh_hover()


func _on_turn_started(actor: Variant) -> void:
	_actor = actor as Character if is_instance_valid(actor) else null
	# Not only from `state_changed`: if a turn begins before this node has handled the
	# change into COMBAT, the panels would fill up behind a hidden HUD and the first turn
	# could not be played.
	if GameManager.is_state(GameManager.State.COMBAT):
		visible = true
	# Initiative is rolled once per battle, so the queue is built the first time a turn
	# begins and only re-marked after that.
	var combat := _live_combat()
	if _turn_order.is_empty():
		var order: Array[Character] = []
		if combat != null:
			order = combat.turn_order()
		_turn_order.set_combatants(order)
	var live_actor := _live_actor()
	_turn_order.mark_current(live_actor)
	_unit_info.show_actor(live_actor)
	# The bar belongs to whoever is acting, and it is only usable when that is the player.
	var mine := _is_player_turn()
	_bar_actor = live_actor if mine else null
	# The frame comes down with its contents, rather than sitting empty between turns, and
	# goes up *before* the bar is filled: the bar grabs the keyboard as it fills, and a
	# control cannot take focus while an ancestor is still hidden.
	($Actions as Control).visible = mine
	_ability_bar.show_actor(_bar_actor)
	_hand_keyboard_to_bar()
	($UnitInfo as Control).visible = live_actor != null
	_refresh_hover()


func _on_combat_state_changed() -> void:
	var combat := _live_combat()
	if not GameManager.is_state(GameManager.State.COMBAT) or combat == null:
		return
	_refresh_autoplay()
	var raw_actor: Variant = combat.current_actor
	var next_actor: Character = raw_actor as Character if is_instance_valid(raw_actor) else null
	var had_invalid_actor := _actor != null and not is_instance_valid(_actor)
	if had_invalid_actor or next_actor != _actor:
		_actor = next_actor
		_unit_info.show_actor(_actor)
		($UnitInfo as Control).visible = _actor != null
	var mine := _is_player_turn()
	var wanted_bar := _actor if mine else null
	($Actions as Control).visible = mine
	if (_bar_actor != null and not is_instance_valid(_bar_actor)) or wanted_bar != _bar_actor:
		_bar_actor = wanted_bar
		_ability_bar.show_actor(_bar_actor)
		_hand_keyboard_to_bar()
	else:
		# Mid-turn: a refresh re-reads the rules and must not move the keyboard, or every
		# command the player gave would snatch it back off the board.
		_ability_bar.refresh()
	_unit_info.refresh()
	_turn_order.mark_current(_live_actor())
	_refresh_hover()


func _on_ability_used(
	_actor_used: Node = null,
	_target: Node = null,
	_ability: Resource = null,
	_amount: int = 0,
) -> void:
	_on_combat_state_changed()


## The living combatant standing on `cell`, or null.
func occupant_of(cell: Vector2i) -> Character:
	var combat := _live_combat()
	if combat == null:
		return null
	for raw: Variant in combat.turn_order():
		if not is_instance_valid(raw):
			continue
		var actor := raw as Character
		if actor != null and actor.cell == cell and not actor.is_knocked_out():
			return actor
	return null


## A floor cell the current action can use wins, even under someone's sprite: a valid target
## for the armed ability, or a reachable cell with nothing armed, so the acting fighter's own
## head never blocks a move. Otherwise the frontmost visible body, so hovering or clicking a
## fighter's upper body means that fighter. Abilities aimed at a cell always read the floor.
func _fighter_cell_at_pointer(screen: Vector2) -> Variant:
	var combat := _live_combat()
	if combat == null:
		return null
	var ability := _ability_bar.armed
	if ability != null and ability.target == AbilityData.Target.CELL:
		return null
	var floor_cell: Variant = _input._cell_at_screen(screen) if is_instance_valid(_input) else null
	if floor_cell is Vector2i and _is_player_turn():
		var usable := false
		if ability != null:
			usable = _target_for(ability, floor_cell) != null
		else:
			usable = combat.reachable_cells().has(floor_cell)
		if usable:
			return floor_cell
	var highest_order := -INF
	var closest_distance := INF
	var picked: Variant = null
	for fighter: Character in combat.turn_order():
		if not is_instance_valid(fighter) or fighter.is_knocked_out() or fighter.visuals == null:
			continue
		var sprite := fighter.visuals.sprite
		if sprite == null:
			continue
		var body := sprite.screen_body_rect()
		if not body.has_point(screen):
			continue
		var order := sprite.artwork.z_index
		var distance := screen.distance_squared_to(body.get_center())
		if order > highest_order or (order == highest_order and distance < closest_distance):
			picked = fighter.cell
			highest_order = order
			closest_distance = distance
	return picked


## Who `ability` would be used on if the player picked `cell`, or null if nothing there
## suits it. Delegates side, range, and usability filtering to `CombatManager.targets_for()`.
func _target_for(ability: AbilityData, cell: Vector2i) -> Character:
	var combat := _live_combat()
	if combat == null or ability == null:
		return null
	var candidates: Array = combat.targets_for(ability)
	if combat.has_method(&"approach_targets_for"):
		candidates.append_array(combat.approach_targets_for(ability))
	for raw: Variant in candidates:
		if not is_instance_valid(raw):
			continue
		var target := raw as Character
		if target != null and target.cell == cell:
			return target
	return null

## Steps the fighter would walk before using `ability` on `target`, 0 when it reaches already
func _walk_steps(ability: AbilityData, target: Character) -> int:
	var combat := _live_combat()
	if combat == null or not combat.has_method(&"approach_cell"):
		return 0
	var stand: Variant = combat.approach_cell(ability, target)
	if not (stand is Vector2i):
		return 0
	return combat.reachable_cells().get(stand, 0)

func _is_player_turn() -> bool:
	var combat := _live_combat()
	var actor := _live_actor()
	return (
		GameManager.is_state(GameManager.State.COMBAT)
		and drive_player_turns
		and actor != null
		and actor.is_player_side
		and combat != null
		and combat.current_actor == actor
		and not bool(combat.auto_play_party)
		and (not combat.has_method(&"has_manual_turn") or combat.has_manual_turn())
	)


## A picked cell means "use the armed ability on whoever is standing there" if something is
## armed, and "walk there" if nothing is.
func _on_cell_selected(cell: Vector2i) -> void:
	var combat := _live_combat()
	if not _is_player_turn() or combat == null:
		return
	var armed := _ability_bar.armed
	if armed == null:
		combat.move_current(cell)
		_after_command()
		return
	if armed.target == AbilityData.Target.CELL:
		if combat.use_ability_at(armed, cell):
			_ability_bar.disarm()
			_on_combat_state_changed()
		else:
			_hovered = cell
			_hover_info = {}
			_refresh_hover()
		return
	var target := _target_for(armed, cell)
	if target == null:
		_hovered = cell
		_hover_info = {}
		_refresh_hover()
		return
	if combat.walk_and_use(armed, target):
		_ability_bar.disarm()
	_on_combat_state_changed()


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
	if (
		is_instance_valid(_bar_actor)
		and _is_player_turn()
		and _pad_driving()
		and _ability_bar.armed == null
	):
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
	var combat := _live_combat()
	if not _is_player_turn() or combat == null:
		return
	_ability_bar.disarm()
	combat.end_turn()
	_on_combat_state_changed()


## Where autoplay stands: "Auto: off", "Auto: on", or "Auto: stopping" while a turn the AI
## already owns plays out before control comes back.
func autoplay_status() -> String:
	return _autoplay_status


## F8, through `InputController.party_autoplay_toggle_requested`. Unchanged otherwise: it
## still goes through `CombatManager.request_party_autoplay`, which is what decides when the
## handover actually happens.
func _toggle_autoplay() -> void:
	var combat := _live_combat()
	if not drive_player_turns or combat == null or not GameManager.is_state(GameManager.State.COMBAT):
		return
	if _input != null and _input.is_locked():
		return
	_ability_bar.disarm()
	combat.request_party_autoplay(not combat.party_autoplay_requested())
	_refresh_autoplay()


func _refresh_autoplay() -> void:
	var combat := _live_combat()
	if not drive_player_turns or combat == null:
		return
	if combat.party_autoplay_requested():
		_autoplay_status = "Auto: on"
	elif combat.auto_play_party:
		_autoplay_status = "Auto: stopping"
	else:
		_autoplay_status = "Auto: off"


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
	var actor := _live_actor()
	if actor != null:
		_turn_order.mark_current(actor)
	_refresh_hover()


func _on_manual_turn_exhausted() -> void:
	var timer := get_tree().create_timer(1.6, false)
	_turn_notice_timer = timer
	_refresh_hover()
	await timer.timeout
	if _turn_notice_timer == timer:
		_turn_notice_timer = null
		_refresh_hover()


func _refresh_hover() -> void:
	if _hover_panel == null or _hover_label == null:
		return
	var mine := visible and _is_player_turn()
	var armed := _ability_bar.armed if mine else null
	($UnitInfo as Control).visible = _live_actor() != null and armed == null
	($TurnOrder as Control).visible = armed == null
	_unavailable_action.text = _ability_bar.unavailable_hint() if mine and armed == null else ""
	_unavailable_action.visible = not _unavailable_action.text.is_empty()
	var text := ""
	var variation := &"Figures"
	if visible and _turn_notice_timer != null and armed == null:
		text = "Turn ended: movement and actions spent"
	elif mine and _hovered is Vector2i:
		var cell: Vector2i = _hovered
		var result := _armed_hover_readout(armed, cell) if armed != null else _move_hover_readout(cell)
		text = result[0]
		variation = result[1]
	elif armed != null:
		var refusal := TooltipText.refusal(armed, _live_actor(), _live_combat())
		var name := armed.display_name if not armed.display_name.is_empty() else String(armed.id)
		text = "%s: %s" % [name, refusal if not refusal.is_empty() else "choose a target"]
		if not refusal.is_empty():
			variation = &"Unavailable"
	_hover_label.text = text
	_hover_label.theme_type_variation = variation
	_hover_panel.visible = text != ""


func _armed_hover_readout(armed: AbilityData, cell: Vector2i) -> Array:
	var ability_name: String = armed.display_name if armed.display_name != "" else String(armed.id)
	if armed.target == AbilityData.Target.CELL:
		var actor := _live_actor()
		if actor == null or not Pathfinder.is_walkable(cell):
			return ["%s: choose a floor cell" % ability_name, &"Unavailable"]
		if not armed.in_range(actor.cell, cell):
			return ["%s: out of range" % ability_name, &"Unavailable"]
		if not armed.reaches(actor.cell, cell, Pathfinder):
			return ["%s: line of sight blocked" % ability_name, &"Unavailable"]
		var combat := _live_combat()
		if combat != null and combat.can_target_cell(armed, cell):
			return ["%s: cast here" % ability_name, &"TooltipName"]
		return ["%s: unavailable" % ability_name, &"Unavailable"]
	var target := _target_for(armed, cell)
	if target != null:
		var walk := _walk_steps(armed, target)
		if walk > 0:
			return ["%s -> %s (walk %d)" % [ability_name, _character_label(target), walk], &"TooltipName"]
		return ["%s -> %s" % [ability_name, _character_label(target)], &"TooltipName"]
	var occupant := occupant_of(cell)
	if occupant != null:
		var actor := _live_actor()
		if actor != null:
			var same_side := actor.is_player_side == occupant.is_player_side
			match armed.target:
				AbilityData.Target.ENEMY:
					if same_side:
						return ["%s: choose an enemy" % ability_name, &"Unavailable"]
				AbilityData.Target.ALLY:
					if not same_side:
						return ["%s: choose an ally" % ability_name, &"Unavailable"]
				AbilityData.Target.SELF:
					if actor != occupant:
						return ["%s: choose yourself" % ability_name, &"Unavailable"]
			if not armed.in_range(actor.cell, cell):
				return ["%s: out of range" % ability_name, &"Unavailable"]
			if not armed.reaches(actor.cell, cell, Pathfinder):
				return ["%s: line of sight blocked" % ability_name, &"Unavailable"]
		return ["%s: invalid target" % ability_name, &"Unavailable"]
	return ["%s: no fighter here" % ability_name, &"Figures"]


func _move_hover_readout(cell: Vector2i) -> Array:
	var combat := _live_combat()
	if combat == null:
		return ["", &"Figures"]
	var actor := _live_actor()
	var reach: Dictionary[Vector2i, int] = combat.reachable_cells()
	if reach.has(cell):
		var steps: int = reach[cell]
		return ["Move: %d %s" % [steps, "step" if steps == 1 else "steps"], &"TooltipName"]
	var occupant := occupant_of(cell)
	if occupant != null and occupant == actor:
		return ["%s (acting)" % _character_label(actor), &"Figures"]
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
	if actor != null and actor.moves_left <= 0:
		return ["No moves left", &"Unavailable"]
	return ["Out of move range", &"Unavailable"]


static func _character_label(character: Variant) -> String:
	var live_character: Character = character as Character if is_instance_valid(character) else null
	if live_character == null:
		return ""
	if live_character.data != null and live_character.data.display_name != "":
		return live_character.data.display_name
	return String(live_character.name)
