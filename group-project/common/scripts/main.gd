extends Node
## Root view: reacts to GameManager state. Keeps presentation out of the singleton.

@onready var world: Node = $World
@onready var combat: Node = $Combat


func _ready() -> void:
	EventBus.state_changed.connect(_on_state_changed)
	_apply_state(GameManager.current_state)
	print(
		"[Main] boot OK | state=%s | party=%s"
		% [
			String(GameManager.State.keys()[GameManager.current_state]),
			PartyManager.members[0].display_name if PartyManager.members.size() else "empty",
		]
	)


func _unhandled_input(event: InputEvent) -> void:
	# TEMP debug — remove once real InputController exists
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_C:
				GameManager.change_state(GameManager.State.COMBAT)
			KEY_E:
				GameManager.change_state(GameManager.State.EXPLORATION)
			KEY_X:
				# illegal from EXPLORATION → should error in Output
				GameManager.change_state(GameManager.State.GAME_OVER)


func _on_state_changed(new_state: int) -> void:
	_apply_state(new_state)


func _apply_state(state: int) -> void:
	var in_combat := state == GameManager.State.COMBAT
	_set_branch_active(world, not in_combat and state != GameManager.State.MAIN_MENU)
	_set_branch_active(combat, in_combat)


func _set_branch_active(node: Node, active: bool) -> void:
	# Plain Node has no `visible` — only Node3D / CanvasItem do.
	if node is Node3D:
		(node as Node3D).visible = active
	elif node is CanvasItem:
		(node as CanvasItem).visible = active
	node.process_mode = (
		Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	)
