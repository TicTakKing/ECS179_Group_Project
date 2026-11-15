extends Control
## Review scene for DiceRoll over a stand-in battlefield: number keys roll sample abilities, space rolls a random one
## Passing -- --capture after the scene path plays every sample once and quits, for recording with --write-movie

const FLOOR_LIGHT := Color("2b2633")
const FLOOR_DARK := Color("24202b")
const TILE := 64
const SAMPLES := [
	{"name": "Sword  2d6 + STR", "count": 2, "sides": 6, "modifier": 3, "stat": &"STR"},
	{"name": "Bow  2d4 + DEX", "count": 2, "sides": 4, "modifier": 3, "stat": &"DEX"},
	{"name": "Zap  1d10 + INT", "count": 1, "sides": 10, "modifier": 3, "stat": &"INT"},
	{"name": "Fireball  8d6 + INT", "count": 8, "sides": 6, "modifier": 3, "stat": &"INT"},
	{"name": "Initiative  1d20 + DEX", "count": 1, "sides": 20, "modifier": 1, "stat": &"DEX"},
	{"name": "Health potion  2d6", "count": 2, "sides": 6, "modifier": 0, "stat": &""},
	{"name": "Slime Bash  1d6 + STR", "count": 1, "sides": 6, "modifier": 1, "stat": &"STR"},
]

var _dice := DiceRoll.new()
var _title := Label.new()
var _rng := RandomNumberGenerator.new()
var _busy := false


func _ready() -> void:
	resized.connect(queue_redraw)
	var hint := Label.new()
	hint.text = "1 Sword   2 Bow   3 Zap   4 Fireball   5 Initiative   6 Potion   7 Slime   Space random"
	hint.modulate = Color(1, 1, 1, 0.6)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -40.0
	add_child(hint)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_title.offset_bottom = 40.0
	add_child(_title)
	add_child(_dice)
	if "--capture" in OS.get_cmdline_user_args():
		_capture()


func _draw() -> void:
	for y in ceili(size.y / TILE):
		for x in ceili(size.x / TILE):
			draw_rect(Rect2(x * TILE, y * TILE, TILE, TILE), FLOOR_LIGHT if (x + y) % 2 == 0 else FLOOR_DARK)


func _unhandled_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if _busy or key_event == null or not key_event.pressed or key_event.echo:
		return
	if key_event.keycode == KEY_SPACE:
		_roll(SAMPLES[_rng.randi_range(0, SAMPLES.size() - 1)])
	elif key_event.keycode >= KEY_1 and key_event.keycode < KEY_1 + SAMPLES.size():
		_roll(SAMPLES[key_event.keycode - KEY_1])


func _roll(sample: Dictionary) -> void:
	_busy = true
	_title.text = sample.name
	var faces: Array[int] = []
	for _i in sample.count:
		faces.append(_rng.randi_range(1, sample.sides))
	await _dice.play(sample.sides, faces, sample.modifier, sample.stat)
	_busy = false


func _capture() -> void:
	_rng.seed = 179
	for sample in SAMPLES:
		await _roll(sample)
		await get_tree().create_timer(0.3).timeout
	get_tree().quit()
