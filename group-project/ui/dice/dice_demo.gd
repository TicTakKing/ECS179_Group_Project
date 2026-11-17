extends Control
## Review scene for DiceOverlay over a stand-in battlefield, rolling the real presets' abilities
## Number keys roll each sample, space rolls a random one. Passing -- --capture plays every sample once and quits.

const FLOOR_LIGHT := Color("2b2633")
const FLOOR_DARK := Color("24202b")
const TILE := 64
const FIGHTER := preload("res://entities/stats/fighter.tres")
const ARCHER := preload("res://entities/stats/archer.tres")
const MAGE := preload("res://entities/stats/mage.tres")
const SLIME := preload("res://entities/stats/slime.tres")
## A null ability rolls initiative, d20 plus DEX
const SAMPLES := [
	{"user": FIGHTER, "ability": preload("res://combat/abilities/sword.tres")},
	{"user": ARCHER, "ability": preload("res://combat/abilities/bow.tres")},
	{"user": MAGE, "ability": preload("res://combat/abilities/zap.tres")},
	{"user": MAGE, "ability": preload("res://combat/abilities/fireball.tres")},
	{"user": MAGE, "ability": null},
	{"user": FIGHTER, "ability": preload("res://combat/abilities/health_potion.tres")},
	{"user": SLIME, "ability": preload("res://combat/abilities/slime_bash.tres")},
]

var _dice := DiceOverlay.new()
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
	var user: CharacterStats = sample.user
	var ability: AbilityData = sample.ability
	if ability == null:
		_title.text = "%s  Initiative" % user.display_name
		await _dice.play(Roll.of(1, 20, user.dexterity, &"DEX", _rng))
	else:
		_title.text = "%s  %s" % [user.display_name, ability.display_name]
		await _dice.play(ability.roll(user, _rng))
	_busy = false


func _capture() -> void:
	_rng.seed = 179
	for sample in SAMPLES:
		await _roll(sample)
		await get_tree().create_timer(0.3).timeout
	get_tree().quit()
