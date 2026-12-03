extends Node
## Root view: state visibility + combat/dialogue entry points for other systems/UI.

@onready var world: Node = $World
@onready var combat: Node = $Combat
@onready var dialogue_runner: Node = $DialogueRunner
@onready var input_controller: InputController = $InputController

## Re-sent on retry so you re-fight the same enemies.
var _last_encounter: Dictionary = {}


func _ready() -> void:
	# Main owns both the world and the input, so it is the one place that joins them.
	var cursor := world.get_node_or_null(^"CellCursor") as CellCursor
	if cursor != null:
		cursor.bind_input(input_controller)
	# The mover reads its cells off `EventBus.cell_clicked` like everything else; the
	# input controller is only so it can hold input still while a walk is tweening.
	var mover := world.get_node_or_null(^"UnitMover") as UnitMover
	if mover != null:
		mover.bind_input(input_controller)
	var dialogue_box := get_node_or_null(^"UI/DialogueBox") as DialogueBox
	if dialogue_box != null:
		dialogue_box.runner = dialogue_runner
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.encounter_started.connect(_on_encounter_started)
	EventBus.combat_ended.connect(_on_combat_ended)
	_apply_state(GameManager.current_state)
	print(
		"[Main] boot OK | state=%s | party=%s"
		% [
			String(GameManager.State.keys()[GameManager.current_state]),
			PartyManager.members[0].display_name if PartyManager.members.size() else "empty",
		]
	)


func _on_encounter_started(encounter_data: Dictionary) -> void:
	if not GameManager.change_state(GameManager.State.COMBAT):
		return
	_last_encounter = encounter_data
	if combat.has_method("start_battle"):
		combat.start_battle(encounter_data)


func _on_combat_ended(won: bool) -> void:
	if not won:
		print("[Main] GAME OVER — UI should call Main.request_retry()")


## Public API for Game Over UI / tests.
func request_retry() -> void:
	if not GameManager.is_state(GameManager.State.GAME_OVER):
		return
	if not PartyManager.has_snapshot():
		push_error("Main: cannot retry — no party snapshot")
		return
	PartyManager.restore_snapshot()
	print("[Main] retry — snapshot restored | %s" % _party_hp_summary())
	EventBus.encounter_started.emit(_last_encounter)


func _party_hp_summary() -> String:
	var parts: PackedStringArray = []
	for member in PartyManager.members:
		parts.append("%s %d/%d" % [member.display_name, member.hp, member.max_hp])
	return ", ".join(parts)


func _on_state_changed(new_state: int) -> void:
	_apply_state(new_state)


func _apply_state(state: int) -> void:
	if state == GameManager.State.PAUSE:
		return  # keep the current view under the pause menu
	var in_combat := state == GameManager.State.COMBAT
	_set_branch_active(world, not in_combat and state != GameManager.State.MAIN_MENU)
	_set_branch_active(combat, in_combat)


func _set_branch_active(node: Node, active: bool) -> void:
	if node is Node3D:
		(node as Node3D).visible = active
	elif node is CanvasItem:
		(node as CanvasItem).visible = active
	node.process_mode = (
		Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	)
