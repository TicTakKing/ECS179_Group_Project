extends Node
## Root view: reacts to GameManager state. Keeps presentation out of the singleton.

@onready var world: Node = $World
@onready var combat: Node = $Combat


func _ready() -> void:
	EventBus.state_changed.connect(_on_state_changed)
	_apply_state(GameManager.current_state)


func _on_state_changed(new_state: int) -> void:
	_apply_state(new_state)


func _apply_state(state: int) -> void:
	var in_combat := state == GameManager.State.COMBAT
	_set_branch_active(world, not in_combat and state != GameManager.State.MAIN_MENU)
	_set_branch_active(combat, in_combat)


func _set_branch_active(node: Node, active: bool) -> void:
	node.visible = active
	node.process_mode = (
		Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	)
