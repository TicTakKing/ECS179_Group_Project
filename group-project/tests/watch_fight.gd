extends SceneTree
## Plays one fight through the real game and prints each step, both sides AI-driven
## Run: godot --headless --path group-project --script res://tests/watch_fight.gd -- <matchup>
## matchup indexes FightStage.MATCHUPS: 0 Hero v monsters, 1 Party v monsters, 2 Party v boss (default), 3 Hero v boss

## Frames to wait for the fight to end before giving up, about a minute at 60 fps
const MAX_FRAMES := 3600


func _initialize() -> void:
	# Loaded at runtime, since --script mode registers the autoloads only after compiling this
	var stage_script: GDScript = load("res://tests/fight_stage.gd")
	change_scene_to_file("res://common/scenes/main.tscn")
	await process_frame
	await process_frame
	var args := OS.get_cmdline_user_args()
	var index := int(args[0]) if not args.is_empty() and args[0].is_valid_int() else 2
	var bus := root.get_node("EventBus")
	var game := root.get_node("GameManager")
	game.change_state(game.State.EXPLORATION)
	var stage = stage_script.new(bus, current_scene, false)
	var ended := []
	stage.stepped.connect(func(step: Dictionary) -> void:
		print(stage_script.describe(step))
		if step.kind == "end":
			ended.append(step.won)
	)
	stage_script.set_party(index, root.get_node("PartyManager"))
	bus.encounter_started.emit(stage_script.encounter(index))
	for _frame in MAX_FRAMES:
		if not ended.is_empty():
			break
		await process_frame
	quit(0 if not ended.is_empty() else 1)
