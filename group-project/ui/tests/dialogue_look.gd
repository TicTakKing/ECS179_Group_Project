## Saves a frame of the dialogue box over the real game, for the parts of it no assertion
## can judge: whether the corner brackets read as a frame, whether the speaker tab sits in
## the top edge convincingly, and whether a 10px font in a 640x480 viewport is legible.
##
## Needs a window -- `--headless` never reaches `frame_post_draw`:
##     godot --path . ui/tests/dialogue_look.tscn
##
## It writes `user://dialogue_look.png` and prints where that is. The box is drawn with its
## placeholder frames and no portrait art, so what this is good for is proportion and
## legibility, not final looks.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")
const OUT := "user://dialogue_look.png"
## Long enough for the reveal to finish and the choice rows to appear.
const SETTLE_SEC := 2.0

var _main: Node = null


func _ready() -> void:
	_main = MAIN.instantiate()
	add_child(_main)
	await get_tree().process_frame
	# Through the runner, not by poking the box: this is also a check that the real path
	# from an exploration NPC to an open dialogue box works.
	var runner: Node = _main.get_node("DialogueRunner")
	runner.request_talk(&"rook")
	await get_tree().create_timer(SETTLE_SEC).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var error := image.save_png(OUT)
	if error != OK:
		printerr("dialogue look: could not save %s (error %d)" % [OUT, error])
		get_tree().quit(1)
		return
	print("dialogue look: wrote %s" % ProjectSettings.globalize_path(OUT))
	print("  viewport %dx%d" % [image.get_width(), image.get_height()])
	get_tree().quit(0)
