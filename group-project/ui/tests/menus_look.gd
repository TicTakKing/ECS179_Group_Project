## Saves a frame of the pause menu over the real game, for the parts no assertion can
## judge: whether the scrim separates the menu from the world without hiding it, and
## whether the frame art and the Gothic font read at 640x480.
##
## Needs a window -- `--headless` never reaches `frame_post_draw`:
##     godot --path . ui/tests/menus_look.tscn
##
## It writes `user://menus_look.png` and prints where that is. The game-over and victory
## menus use the same frame and the same column, so this one shot covers all three.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")
const OUT := "user://menus_look.png"


func _ready() -> void:
	add_child(MAIN.instantiate())
	await get_tree().process_frame
	GameManager.request_pause()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var error := get_viewport().get_texture().get_image().save_png(OUT)
	if error != OK:
		printerr("menus look: could not save %s (error %d)" % [OUT, error])
		get_tree().quit(1)
		return
	print("menus look: wrote %s" % ProjectSettings.globalize_path(OUT))
	get_tree().quit(0)
