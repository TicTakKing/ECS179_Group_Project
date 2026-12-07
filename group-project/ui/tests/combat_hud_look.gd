## Saves a frame of the combat HUD waiting on a player turn, for the parts no assertion can
## judge: whether three panels round the edge of a 640x480 screen leave room for the fight,
## whether a pip row is legible at 3px, and whether a greyed-out button reads as unavailable
## rather than as missing.
##
## Needs a window -- `--headless` never reaches `frame_post_draw`:
##     godot --path . ui/tests/combat_hud_look.tscn
##
## It writes `user://combat_hud_look.png` and prints where that is. Combat has no camera of
## its own yet, so the fight behind the HUD is empty; this is for the panels.
extends Node

const MAIN := preload("res://common/scenes/main.tscn")
const OUT := "user://combat_hud_look.png"
const PATIENCE_SEC := 10.0

var _main: Node = null
var _hud: CombatHud = null


func _ready() -> void:
	_main = MAIN.instantiate()
	_hud = _main.get_node("UI/CombatHud")
	# Set before `_ready`: the HUD takes the party's turns off the AI in its own, and the
	# battle loop reads the flag once.
	_hud.drive_player_turns = true
	add_child(_main)
	await get_tree().process_frame
	var combat: Node = _main.get_node("Combat")
	GameManager.change_state(GameManager.State.EXPLORATION)
	EventBus.encounter_started.emit({})
	var deadline := Time.get_ticks_msec() + int(PATIENCE_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var actor := combat.current_actor as Character
		if actor != null and actor.is_player_side:
			break
	# Arm one ability, so the shot carries a pressed button next to an idle one.
	var bar := _hud.get_node("Actions/Bar") as AbilityBar
	for child in bar.get_children():
		if child is AbilityButton:
			(child as AbilityButton).emit_signal("pressed")
			break
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var error := image.save_png(OUT)
	if error != OK:
		printerr("combat HUD look: could not save %s (error %d)" % [OUT, error])
		get_tree().quit(1)
		return
	print("combat HUD look: wrote %s" % ProjectSettings.globalize_path(OUT))
	get_tree().quit(0)
