## Checks every dialogue/*.json against what DialogueRunner can play, and that the Dialogue editor
## reads and writes each one without changing it.
##
## Run it from the project root:
##     godot --headless --path . common/tests/dialogue_files_contract.tscn
extends Node

const DialogueEditorPanel := preload("res://addons/dialogue_editor/dialogue_editor_panel.gd")
const Validator := preload("res://addons/dialogue_editor/dialogue_validator.gd")

var _failures := 0


func _ready() -> void:
	var panel := DialogueEditorPanel.new()
	add_child(panel)
	await get_tree().process_frame
	var files := 0
	for file in DirAccess.get_files_at("res://dialogue/"):
		if file.get_extension() != "json":
			continue
		files += 1
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://dialogue/" + file))
		var problems := Validator.check(data, file)
		_expect(problems.is_empty(), "%s passes the dialogue checks %s" % [file, problems])
		if not data is Dictionary:
			continue
		panel.load_data(data)
		var saved: Dictionary = panel.to_data()
		saved.erase(Validator.EDITOR_KEY)
		var original: Dictionary = data.duplicate(true)
		original.erase(Validator.EDITOR_KEY)
		_expect(JSON.stringify(saved, "", true) == JSON.stringify(original, "", true),
			"%s comes back unchanged from the editor" % file)
	_expect(files > 0, "found dialogue files to check")
	_expect(not Validator.check({"start": [{"goto": "nowhere"}]}).is_empty(), "a goto to a missing section is caught")
	_expect(not Validator.check({"start": [{"ask": "?", "choices": [{"label": "a"}, {"label": "b"}, {"label": "c"}]}]}).is_empty(),
		"a third choice is caught")
	var broken := {"start": [{"goto": "nowhere"}, {"do": "dance"}]}
	panel.load_data(broken)
	_expect(panel.to_data()["start"] == broken["start"], "the editor keeps a bad goto or action instead of dropping it")
	if _failures == 0:
		print("dialogue files contract: all checks passed")
	else:
		printerr("dialogue files contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_failures += 1
		printerr("  FAIL: %s" % message)