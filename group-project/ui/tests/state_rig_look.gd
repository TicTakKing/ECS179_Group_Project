## Saves a frame of `ui/tests/state_rig.tscn` in each of its modes, for the parts no
## assertion can judge: whether the drawer leaves room for the game, whether a boxed
## region sits over the art it names, and whether a 640-wide sheet reads at 1x.
##
## Needs a window -- `--headless` never reaches `frame_post_draw`:
##     godot --path . ui/tests/state_rig_look.tscn
##
## Writes `user://state_rig_<shot>.png` and prints where they are.
extends Node

const RIG := preload("res://ui/tests/state_rig.tscn")
const SETTLE_FRAMES := 4

var _rig: Node = null


func _ready() -> void:
	_rig = RIG.instantiate()
	add_child(_rig)
	await _settle()

	# Every state, by the rig's own routing, so the shot set proves each one is reachable
	# and shows what is actually on screen there.
	for state in GameManager.State.values():
		if state == GameManager.State.COMBAT:
			# Entering COMBAT starts no battle; the HUD needs a fight to show anything.
			_rig._start_encounter(false)
		else:
			await _rig._go_to(state)
		await _settle()
		await _settle()
		await _shot("state_%s" % _rig.state_name(state).to_lower())
	await _rig._go_to(GameManager.State.EXPLORATION)
	await _settle()

	# Each UI surface, including the two that belong to no state and had no way to be
	# seen before: the theme board and the dice overlay.
	_rig._set_mode(_rig.Mode.SURFACES)
	for key in ["hud", "tooltip", "theme", "dice", "menus"]:
		await _rig._show_surface(StringName(key))
		await _settle()
		await _settle()
		# The dice take their own time to tumble and be held up; a shot taken four frames
		# in catches an empty tray.
		if key == "dice":
			await get_tree().create_timer(2.0).timeout
		await _shot("ui_%s" % key)
	_rig._set_mode(_rig.Mode.STATES)
	await _rig._go_to(GameManager.State.EXPLORATION)
	await _settle()

	_rig._set_mode(_rig.Mode.SHEETS)
	for sheet in _rig.SHEETS:
		var key: StringName = sheet[&"key"]
		if _rig._resolve_sheet(sheet) == "":
			print("state rig look: skipping %s, not on this branch" % key)
			continue
		_rig._show_sheet(key)
		await _settle()
		await _shot("sheet_%s" % key)
		# Again with the drawer out of the way, which is how a sheet is actually read.
		_rig._toggle_collapsed()
		await _settle()
		await _shot("sheet_%s_wide" % key)
		_rig._toggle_collapsed()
		await _settle()

	get_tree().quit(0)


func _settle() -> void:
	for i in SETTLE_FRAMES:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "user://state_rig_%s.png" % name
	var image := get_viewport().get_texture().get_image()
	var error := image.save_png(path)
	if error != OK:
		printerr("state rig look: could not save %s (error %d)" % [path, error])
		get_tree().quit(1)
		return
	print("state rig look: wrote %s" % ProjectSettings.globalize_path(path))
