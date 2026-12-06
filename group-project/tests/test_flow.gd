extends SceneTree
## Run from the repo root: godot --headless --path group-project --script res://tests/test_flow.gd


func _initialize() -> void:
	# In --script mode, the entry point compiles before project autoloads are available.
	await process_frame
	var runner_script := load("res://tests/test_flow_runner.gd") as Script
	if runner_script == null or not runner_script.can_instantiate():
		push_error("Could not load the game-flow tests")
		quit(1)
		return

	var runner = runner_script.new()
	quit(await runner.run(self))
