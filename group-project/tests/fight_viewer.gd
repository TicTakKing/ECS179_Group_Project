extends Node
## Plays a fight through the real game and draws it on the grid at a watchable pace, open fight_viewer.tscn and press F6
## Combat resolves a whole turn in one frame, so steps are recorded as they happen and replayed here at their own pace
## Both sides are AI-driven. A test tool only: the real game draws fights in the world.

const FightStage := preload("res://tests/fight_stage.gd")
const MAIN_SCENE := preload("res://common/scenes/main.tscn")

## Seconds each kind of step holds the screen at 1x
const TURN_SEC := 0.35
const STEP_SEC := 0.15
const HIT_SEC := 0.7
const SPEEDS: Array[float] = [1.0, 2.0, 4.0]
const TOP_BAR := 30
const LOG_WIDTH := 220
const PAD := 8
const MAX_CELL := 44.0
const FONT_SIZE := 12

const BACKGROUND := Color("181a20")
const PANEL := Color("20232b")
const FLOOR := Color("2c313c")
const WALL := Color("0e1014")
const PARTY := Color("4f8cff")
const ENEMY := Color("e5534b")
const ACTIVE := Color("ffd166")
const DAMAGE := Color("ff6b6b")
const HEALED := Color("7bd88f")

var _stage: FightStage
var _board: Control
var _log: RichTextLabel
var _speed_button: Button
var _speed := 0
## Bumped per fight, so playback from an abandoned fight stops at its next await
var _run := 0
var _steps: Array[Dictionary] = []
## What the board shows by fighter instance id: name, player, pos (cell as Vector2), hp, max_hp
var _shown: Dictionary[int, Dictionary] = {}
var _bounds := Rect2i()
var _active := -1
var _outcome := ""
## Damage and heal pop-ups still on screen: from, to, text, color, started (seconds)
var _hits: Array[Dictionary] = []


func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	GameManager.change_state(GameManager.State.EXPLORATION)
	_build_ui()
	_stage = FightStage.new(EventBus, main)
	_stage.stepped.connect(func(step: Dictionary) -> void: _steps.append(step))
	_start.call_deferred(2)


func _process(_delta: float) -> void:
	_board.queue_redraw()


func _start(index: int) -> void:
	_run += 1
	var run := _run
	if GameManager.is_state(GameManager.State.COMBAT):
		# Leaving combat aborts the fight and frees its fighters at the end of the frame
		GameManager.change_state(GameManager.State.EXPLORATION)
		await get_tree().process_frame
		if run != _run:
			return
	_steps.clear()
	_shown.clear()
	_hits.clear()
	_active = -1
	_outcome = ""
	_log.clear()
	_stage.reset()
	FightStage.set_party(index, PartyManager)
	_play(run)
	EventBus.encounter_started.emit(FightStage.encounter(index))


func _play(run: int) -> void:
	while run == _run:
		if _steps.is_empty():
			await get_tree().process_frame
			continue
		var step: Dictionary = _steps.pop_front()
		_write(step)
		match step.kind:
			"start":
				_set_up(step.fighters)
			"join":
				_join(step.fighters)
				await _hold(TURN_SEC)
			"form":
				_shown[step.who].hp = step.hp
				_shown[step.who].max_hp = step.max_hp
				await _hold(TURN_SEC)
			"turn":
				_active = step.who
				await _hold(TURN_SEC)
			"move":
				await _walk(step.who, step.path, run)
			"ability":
				_shown[step.target].hp = step.hp_after
				_hits.append({
					"from": step.who,
					"to": step.target,
					"text": ("+%d" if step.heal else "-%d") % step.amount,
					"color": HEALED if step.heal else DAMAGE,
					"started": _now(),
				})
				await _hold(HIT_SEC)
			"end":
				_active = -1
				_outcome = "Party won" if step.won else "Party lost"


func _set_up(fighters: Dictionary) -> void:
	var low := Vector2i(1 << 20, 1 << 20)
	var high := -low
	for id: int in fighters:
		low = low.min(fighters[id].cell)
		high = high.max(fighters[id].cell)
	# Room around the fighters to walk into, since moves aren't known yet
	_bounds = Rect2i(low - Vector2i(3, 3), high - low + Vector2i(7, 7))
	_join(fighters)


## Adds fighters arriving partway through, such as a boss's adds, growing the board to fit them
func _join(fighters: Dictionary) -> void:
	for id: int in fighters:
		var fighter: Dictionary = fighters[id]
		_shown[id] = {
			"name": fighter.name,
			"player": fighter.player,
			"pos": Vector2(fighter.cell),
			"hp": fighter.hp,
			"max_hp": fighter.max_hp,
		}
		_bounds = _bounds.expand(fighter.cell).expand(fighter.cell + Vector2i.ONE)


func _walk(id: int, path: Array, run: int) -> void:
	for cell: Vector2i in path:
		_bounds = _bounds.expand(cell).expand(cell + Vector2i.ONE)
	for i in range(1, path.size()):
		var from := Vector2(path[i - 1])
		var to := Vector2(path[i])
		var t := 0.0
		while t < 1.0:
			await get_tree().process_frame
			if run != _run:
				return
			t = minf(1.0, t + get_process_delta_time() * SPEEDS[_speed] / STEP_SEC)
			_shown[id].pos = from.lerp(to, t)


func _hold(seconds: float) -> void:
	await get_tree().create_timer(seconds / SPEEDS[_speed]).timeout


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _write(step: Dictionary) -> void:
	var line := FightStage.describe(step)
	if line.is_empty():
		return
	match step.kind:
		"round", "end":
			_log.push_color(ACTIVE)
		"turn":
			_log.push_color(PARTY if _shown.get(step.who, {}).get("player", true) else ENEMY)
		_:
			_log.push_color(Color(0.85, 0.87, 0.9))
	_log.add_text(line + "\n")
	_log.pop()


func _draw_board() -> void:
	_board.draw_rect(Rect2(Vector2.ZERO, _board.size), BACKGROUND)
	if _shown.is_empty():
		return
	var cell_size := minf(MAX_CELL, minf(
		(_board.size.x - 2 * PAD) / _bounds.size.x,
		(_board.size.y - 2 * PAD) / _bounds.size.y,
	))
	var origin := (_board.size - Vector2(_bounds.size) * cell_size) / 2.0
	var font := ThemeDB.fallback_font
	for y in range(_bounds.position.y, _bounds.end.y):
		for x in range(_bounds.position.x, _bounds.end.x):
			var corner := origin + Vector2(Vector2i(x, y) - _bounds.position) * cell_size
			var walkable := Pathfinder.is_walkable(Vector2i(x, y))
			_board.draw_rect(Rect2(corner, Vector2.ONE * cell_size).grow(-1), FLOOR if walkable else WALL)

	var centers: Dictionary[int, Vector2] = {}
	for id: int in _shown:
		centers[id] = origin + (_shown[id].pos - Vector2(_bounds.position) + Vector2(0.5, 0.5)) * cell_size
	for id: int in _shown:
		_draw_fighter(_shown[id], centers[id], cell_size, id == _active, font)

	var now := _now()
	_hits = _hits.filter(func(hit: Dictionary) -> bool: return now - hit.started < HIT_SEC / SPEEDS[_speed])
	for hit in _hits:
		var progress: float = (now - hit.started) / (HIT_SEC / SPEEDS[_speed])
		if hit.from != hit.to:
			_board.draw_line(centers[hit.from], centers[hit.to], Color(1, 1, 1, 1.0 - progress), 2.0)
		# Up and to the right of the target, clear of an attacker standing directly above it
		var rise := Vector2(cell_size * 0.45, -cell_size * 0.3 - progress * 14.0)
		var color: Color = hit.color
		color.a = 1.0 - progress * 0.7
		_board.draw_string(font, centers[hit.to] + rise - Vector2(cell_size / 2.0, 0), hit.text,
				HORIZONTAL_ALIGNMENT_CENTER, cell_size, 14, color)

	if not _outcome.is_empty():
		_board.draw_string(font, Vector2(0, _board.size.y - 14), _outcome, HORIZONTAL_ALIGNMENT_CENTER,
				_board.size.x, 18, ACTIVE)


func _draw_fighter(fighter: Dictionary, center: Vector2, cell_size: float, active: bool, font: Font) -> void:
	var down: bool = fighter.hp <= 0
	var color: Color = PARTY if fighter.player else ENEMY
	if down:
		color = color.darkened(0.6)
	_board.draw_circle(center, cell_size * 0.36, color)
	if active:
		_board.draw_arc(center, cell_size * 0.44, 0.0, TAU, 32, ACTIVE, 2.0)
	_board.draw_string(font, center + Vector2(-cell_size / 2.0, FONT_SIZE * 0.35), _short_name(fighter.name),
			HORIZONTAL_ALIGNMENT_CENTER, cell_size, FONT_SIZE, Color.WHITE)
	var bar := Rect2(center + Vector2(-cell_size * 0.38, cell_size * 0.4), Vector2(cell_size * 0.76, 3))
	_board.draw_rect(bar, Color(0, 0, 0, 0.6))
	bar.size.x *= clampf(float(fighter.hp) / fighter.max_hp, 0.0, 1.0)
	_board.draw_rect(bar, HEALED)


## Two letters to fit inside a token: "Hero" reads He, a numbered "Slime2" reads S2
func _short_name(full: String) -> String:
	if full.length() > 1 and full[-1].is_valid_int():
		return full[0] + full[-1]
	return full.substr(0, 2)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	# Above Main's UI and transition layers, so menus and fades never cover the board
	layer.layer = 10
	add_child(layer)

	var screen := ColorRect.new()
	screen.color = PANEL
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(screen)

	_board = Control.new()
	_board.position = Vector2(0, TOP_BAR)
	_board.size = Vector2(640 - LOG_WIDTH, 480 - TOP_BAR)
	_board.draw.connect(_draw_board)
	layer.add_child(_board)

	_log = RichTextLabel.new()
	_log.position = Vector2(640 - LOG_WIDTH + PAD / 2.0, TOP_BAR)
	_log.size = Vector2(LOG_WIDTH - PAD, 480 - TOP_BAR - PAD / 2.0)
	_log.scroll_following = true
	_log.add_theme_font_override(&"normal_font", ThemeDB.fallback_font)
	_log.add_theme_font_size_override(&"normal_font_size", 11)
	layer.add_child(_log)

	var bar := HBoxContainer.new()
	bar.position = Vector2(PAD / 2.0, 4)
	bar.add_theme_constant_override(&"separation", 4)
	layer.add_child(bar)
	for i in FightStage.MATCHUPS.size():
		bar.add_child(_button(FightStage.MATCHUPS[i], _start.bind(i)))
	_speed_button = _button("Speed 1x", _cycle_speed)
	bar.add_child(_speed_button)


func _button(text: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override(&"font", ThemeDB.fallback_font)
	button.add_theme_font_size_override(&"font_size", 12)
	button.pressed.connect(pressed)
	return button


func _cycle_speed() -> void:
	_speed = (_speed + 1) % SPEEDS.size()
	_speed_button.text = "Speed %dx" % SPEEDS[_speed]
