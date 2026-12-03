extends Node
## OPTIONAL local cheats. Keep DISABLED for normal play / CI.
## Attach to Main only when manually testing in the editor.
## See res://tests/TESTING.md for the full checklist these keys used to cover.

const ENABLED := false


func _unhandled_input(event: InputEvent) -> void:
	if not ENABLED:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_C:
				EventBus.encounter_started.emit({})
			KEY_L:
				EventBus.encounter_started.emit({
					"enemies": [{"id": &"ogre", "name": "Ogre", "stats": EncounterData.BOSS}]
				})
			KEY_T:
				var runner := get_parent().get_node_or_null("DialogueRunner")
				if runner and runner.has_method("request_talk"):
					runner.request_talk(&"rook")
			KEY_J:
				var runner_j := get_parent().get_node_or_null("DialogueRunner")
				if runner_j and runner_j.has_method("choose_recruit"):
					runner_j.choose_recruit()
			KEY_F:
				var runner_f := get_parent().get_node_or_null("DialogueRunner")
				if runner_f and runner_f.has_method("choose_fight"):
					runner_f.choose_fight()
			KEY_R:
				if get_parent().has_method("request_retry"):
					get_parent().request_retry()
			KEY_E:
				GameManager.change_state(GameManager.State.EXPLORATION)
			KEY_X:
				GameManager.change_state(GameManager.State.GAME_OVER)
