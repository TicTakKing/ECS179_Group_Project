extends Control
## Sound board: a button for every action that makes a sound, played the way the game plays it.
## Run: godot --path group-project res://tests/sfx_board.tscn
## Abilities play their start sound, then their impact at the attack's hit frame. Sounds go through
## SfxDirector, so levels, pitch spread and the ability mapping are the real ones.

## Seconds from an attack's start to its hit frame, read off emit_hit in the attack animations
const HIT_DELAY := 0.63
const COLUMNS := 3
const PAD := 8

var _status: Label
var _dice: DiceOverlay
var _rng := RandomNumberGenerator.new()
## Bumped to stop a running sequence, such as Play everything
var _run := 0


func _ready() -> void:
	AudioManager.stop_bgm()
	theme = Theme.new()
	theme.default_font_size = 10
	var bg := ColorRect.new()
	bg.color = Color("181a20")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = PAD
	scroll.offset_top = PAD
	scroll.offset_right = -PAD
	scroll.offset_bottom = -PAD
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	var top := HBoxContainer.new()
	box.add_child(top)
	_status = Label.new()
	_status.text = "Click anything to hear it."
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_status)
	top.add_child(_button("Play everything", _play_everything))
	top.add_child(_button("Stop", _stop))
	var music := CheckButton.new()
	music.set_meta(SfxDirector.SILENT_META, true)
	music.text = "Fight music under it"
	music.toggled.connect(func(on: bool) -> void:
		if on:
			AudioManager.play_bgm(&"combat")
		else:
			AudioManager.stop_bgm())
	top.add_child(music)

	_section(box, "Abilities (start sound, then the hit at the hit frame)", _ability_entries())
	_section(box, "Combat", [
		["Fight starts", [[0.0, &"encounter"]]],
		["Your turn starts", [[0.0, &"turn"]]],
		["Walk 4 cells", _repeat(&"step", 4, CellStep.SECONDS_PER_STEP)],
		["Poison / bleed tick", [[0.0, &"hurt"]]],
		["Regen tick", [[0.0, &"heal"]]],
		["Stunned, turn skipped", [[0.0, &"stunned"]]],
		["Enemy knocked out", [[0.0, &"swing"], [HIT_DELAY, &"slash"], [HIT_DELAY + 0.02, &"death_enemy"]]],
		["Party member knocked out", [[0.0, &"swing"], [HIT_DELAY, &"slash"], [HIT_DELAY + 0.02, &"death_ally"]]],
		["Fireball on 4 enemies (one boom)", [[0.0, &"cast"], [HIT_DELAY, &"explosion"], [HIT_DELAY, &"explosion"],
				[HIT_DELAY, &"explosion"], [HIT_DELAY, &"explosion"]]],
	])
	var dice_row := _section(box, "Dice", [])
	for count in [1, 3, 8]:
		var roll := _button("Roll %d %s" % [count, "die" if count == 1 else "dice"], _roll.bind(count))
		roll.custom_minimum_size = Vector2(200, 0)
		dice_row.add_child(roll)
	_section(box, "Exploring and flow", [
		["Walk 6 cells", _repeat(&"step", 6, CellStep.SECONDS_PER_STEP)],
		["No clear route", [[0.0, &"ui_error"]]],
		["Down the stairs", [[0.0, &"stairs"]]],
		["Win: XP, then level up", [[0.0, &"xp"], [SfxDirector.LEVEL_UP_DELAY_SEC, &"level_up"]]],
		["Pause", [[0.0, &"pause_in"]]],
		["Resume", [[0.0, &"pause_out"]]],
		["Three dialogue lines", _repeat(&"dialogue", 3, 0.6)],
	])
	_section(box, "Menus", [
		["Button press", [[0.0, &"ui_click"]]],
		["Move focus with keys or pad", [[0.0, &"ui_move"]]],
		["Arrow down a menu", _repeat(&"ui_move", 4, 0.15)],
	])

	var layer := CanvasLayer.new()
	add_child(layer)
	_dice = DiceOverlay.new()
	_dice.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dice.visible = false
	_dice.dim = 0.42
	_dice.time_scale = 0.65
	_dice.hold_time = 0.5
	layer.add_child(_dice)


## One entry per ability file: [label, [[delay, key], ...]]
func _ability_entries() -> Array:
	var entries := []
	var dir := DirAccess.open("res://combat/abilities")
	var files := Array(dir.get_files())
	files.sort()
	for file: String in files:
		if not file.ends_with(".tres"):
			continue
		var ability := load("res://combat/abilities/" + file) as AbilityData
		if ability == null:
			continue
		var pair: Array = SfxDirector.sounds_for(ability)
		var steps := []
		var label := ability.display_name if not ability.display_name.is_empty() else String(ability.id)
		if not (pair[0] as StringName).is_empty():
			steps.append([0.0, pair[0]])
		if not (pair[1] as StringName).is_empty():
			steps.append([HIT_DELAY if not steps.is_empty() else 0.0, pair[1]])
		var names := steps.map(func(step: Array) -> String: return String(step[1]))
		entries.append(["%s  (%s)" % [label, " > ".join(names)], steps])
	return entries


func _repeat(key: StringName, count: int, gap: float) -> Array:
	var steps := []
	for i in count:
		steps.append([i * gap, key])
	return steps


## A header and a grid of buttons, returning the grid so more can be added
func _section(box: VBoxContainer, title: String, entries: Array) -> GridContainer:
	var header := Label.new()
	header.text = title
	header.add_theme_color_override(&"font_color", Color("f2c14e"))
	box.add_child(header)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	box.add_child(grid)
	for entry: Array in entries:
		var button := _button(entry[0], _play_steps.bind(entry[0], entry[1]))
		button.custom_minimum_size = Vector2(200, 0)
		grid.add_child(button)
	return grid


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.set_meta(SfxDirector.SILENT_META, true)
	button.text = text
	button.pressed.connect(action)
	return button


func _say(text: String) -> void:
	_status.text = text
	print("[SfxBoard] ", text)


## Plays [[delay, key], ...] from now, delays counted from the first sound
func _play_steps(label: String, steps: Array) -> void:
	var run := _run
	_say("%s:  %s" % [label, ", ".join(steps.map(func(step: Array) -> String: return String(step[1])))])
	var at := 0.0
	for step: Array in steps:
		var wait: float = step[0] - at
		if wait > 0.0:
			await get_tree().create_timer(wait).timeout
			at = step[0]
		if run != _run:
			return
		SfxDirector.play(step[1])


func _stop() -> void:
	_run += 1
	_say("Stopped.")


func _roll(count: int) -> void:
	_say("Rolling %d d20 (dice_land per die, dice_total on the result)" % count)
	_dice.start(Roll.of(count, 20, 2, &"STR", _rng))


## Every button on the board in turn, with a pause between, until Stop
func _play_everything() -> void:
	_run += 1
	var run := _run
	for button in _all_entry_buttons():
		if run != _run:
			return
		_status.text = ""
		button.grab_focus()
		button.pressed.emit()
		await get_tree().create_timer(1.6).timeout
	_say("Played everything.")


func _all_entry_buttons() -> Array[Button]:
	var out: Array[Button] = []
	for grid in find_children("*", "GridContainer", true, false):
		for child in grid.get_children():
			if child is Button and not (child as Button).text.begins_with("Roll 8"):
				out.append(child)
	return out
