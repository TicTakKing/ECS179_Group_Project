extends Node
## Singleton audio facade. Reacts to game state; real tracks come later (issue #15).

func _ready() -> void:
	EventBus.state_changed.connect(_on_state_changed)
	_on_state_changed(GameManager.current_state)


func _on_state_changed(new_state: int) -> void:
	var label: String = String(GameManager.State.keys()[new_state])
	print("[AudioManager] would play music for state: ", label)
	# TODO: swap BGM / SFX buses when assets exist
