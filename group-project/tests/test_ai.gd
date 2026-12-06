extends SceneTree
## Headless checks for the AI's turn planning on the real rules, exiting 1 when a check fails or can't load
## Run from the repo root: godot --headless --path group-project --script res://tests/test_ai.gd


func _initialize() -> void:
	# The checks load after startup, since --script compiles this file before the project autoloads exist
	await process_frame
	var runner_script := load("res://tests/test_ai_runner.gd") as Script
	if runner_script == null or not runner_script.can_instantiate():
		push_error("Could not load the AI tests")
		quit(1)
		return
	var runner = runner_script.new()
	quit(await runner.run(self))
