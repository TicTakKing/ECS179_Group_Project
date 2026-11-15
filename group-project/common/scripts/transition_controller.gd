extends CanvasLayer
## Screen transition stub (fade/wipe). Emits EventBus hooks for combat/dialogue swaps.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.transition_requested.connect(_on_transition_requested)


func play(kind: StringName = &"fade") -> void:
	EventBus.transition_requested.emit(kind)


func _on_transition_requested(kind: StringName) -> void:
	print("[Transition] play ", String(kind))
	# TODO: tween ColorRect modulate; then:
	EventBus.transition_finished.emit(kind)
