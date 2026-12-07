class_name DiceOverlay
extends Control
## Full-screen dice overlay: dims the scene, tumbles dice onto a stone slab, shows modifier and total, then fades out
## Draws at art resolution inside a SubViewport scaled by the largest whole number that fits, so motion stays on the pixel grid

signal finished(total: int)

const ART_SIZE := Vector2i(272, 150)
const MAX_PER_ROW := 4
## Spacing between die centers, die images being 34x38
const PITCH := Vector2i(36, 40)
const TRAY_PADDING := Vector2i(10, 8)
const GAP := 8
## Pixels the modifier and equals sign slide in from
const SLIDE := 6.0
## Half-arcs in the throw, an odd multiple of 0.5 so the final contact lands exactly at the end of the tumble
const BOUNCES := 1.5
## Fraction of the tumble after which a die shows its real face
const SETTLE_AT := 0.8
## Die body center to the bottom corner the die rests on
const GROUND_OFFSET := 17.0
const FADE_TIME := 0.15
const STONE_LIGHT := Color("5d5466")
const STONE := Color("3d3546")
const STONE_DARK := Color("2a2431")
const STONE_OUTLINE := Color("120e16")
const SHADOW := Color(0.0, 0.0, 0.0, 0.35)
const EQUALS_COLOR := Color("8f8599")
const TOTAL_COLOR := Color("f7ebcd")

## Opacity of the black layer over the scene while dice are up
@export_range(0.0, 1.0) var dim := 0.55
## Multiplies every duration, so below 1 plays faster
@export var time_scale := 1.0
## Seconds the result stays up before the overlay fades
@export var hold_time := 0.8
## Lands the dice immediately with no tumble, squash, dust or fades
@export var reduced_motion := false
## Largest whole-number upscale allowed, 0 for whatever fits the screen
@export var max_scale := 0

var _scrim := ColorRect.new()
var _container := SubViewportContainer.new()
var _caption := Label.new()
var _has_explained_roll := false
var _stage := Node2D.new()
var _rng := RandomNumberGenerator.new()
var _playing := false
var _dice: Array[_Die] = []
## Modifier, equals sign and total in reading order, total last
var _equation: Array[Sprite2D] = []
var _dust: Array[_Dust] = []
var _specks: Array[Vector2] = []
var _tweens: Array[Tween] = []
var _tray := Rect2()
var _time := 0.0
var _landed_count := 0
var _shake_until := -1.0
var _total := 0


class _Die:
	var sprite: Sprite2D
	var sides: int
	var stat: StringName
	var result: int
	var face: int
	var slot: Vector2
	var start: Vector2
	var delay: float
	var duration: float
	## Peak height of the throw in art pixels
	var height: float
	## Current height above the slot, for the shadow
	var lift := 0.0
	var spin: float
	var next_flip: float
	var landed := false


class _Dust:
	var position: Vector2
	var velocity: Vector2
	var until: float


func _init() -> void:
	# Built here rather than in _ready so play() works on an overlay that hasn't entered the tree yet
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_scrim.color = Color(0, 0, 0, 0)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_scrim)
	_container.stretch = true
	_container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)
	_caption.name = &"RollCaption"
	_caption.theme_type_variation = &"TooltipName"
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_caption)
	var viewport := SubViewport.new()
	viewport.transparent_bg = true
	viewport.snap_2d_transforms_to_pixel = true
	viewport.snap_2d_vertices_to_pixel = true
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_container.add_child(viewport)
	_stage.draw.connect(_draw_stage)
	viewport.add_child(_stage)
	resized.connect(_fit)
	_fit()


func _ready() -> void:
	# The engine turns processing on at ready, which must not start an idle overlay
	set_process(_playing)
	_fit()


## Largest whole-number scale where the art fits the overlay, so art pixels stay square and crisp
func pixel_scale() -> int:
	var fits := floori(minf(size.x / ART_SIZE.x, size.y / ART_SIZE.y))
	if max_scale > 0:
		fits = mini(fits, max_scale)
	return maxi(fits, 1)


func _fit() -> void:
	var scale_factor := pixel_scale()
	_container.stretch_shrink = scale_factor
	_container.size = Vector2(ART_SIZE * scale_factor)
	_container.position = ((size - _container.size) / 2.0).floor()
	_caption.position = Vector2(_container.position.x, _container.position.y + 6 * scale_factor)
	_caption.size = Vector2(_container.size.x, 0.0)


## Tumbles one die per face of roll, then shows modifier and total, returning the total once the overlay has faded
## roll.sides only bounds the faces flashed during the tumble, every die is drawn as a d20
func play(roll: Roll) -> int:
	start(roll)
	return await finished


## Start playback without making the caller wait on finished.
func start(roll: Roll, caption: String = "") -> void:
	clear()
	_total = roll.total
	_build(roll.sides, roll.faces, roll.modifier, roll.stat)
	_caption.text = caption
	if not caption.is_empty() and not _has_explained_roll:
		_caption.text += "\nDice + stat bonus = roll total"
		_has_explained_roll = true
	_caption.visible = not _caption.text.is_empty()
	_playing = true
	visible = true
	set_process(true)
	_fit()
	if reduced_motion:
		_scrim.color.a = dim
		_container.modulate.a = 1.0
	else:
		_scrim.color.a = 0.0
		_container.modulate.a = 0.0
		var fade_in := _new_tween()
		fade_in.tween_property(_scrim, "color:a", dim, FADE_TIME)
		fade_in.parallel().tween_property(_container, "modulate:a", 1.0, FADE_TIME)


func is_playing() -> bool:
	return _playing


## Removes the current roll and hides the overlay
func clear() -> void:
	for tween in _tweens:
		if tween.is_valid():
			tween.kill()
	_tweens.clear()
	for child in _stage.get_children():
		_stage.remove_child(child)
		child.queue_free()
	_dice.clear()
	_equation.clear()
	_dust.clear()
	_specks.clear()
	_tray = Rect2()
	_time = 0.0
	_landed_count = 0
	_shake_until = -1.0
	_stage.position = Vector2.ZERO
	_caption.text = ""
	_caption.visible = false
	_playing = false
	visible = false
	set_process(false)
	_stage.queue_redraw()


func _build(sides: int, faces: Array[int], modifier: int, stat: StringName) -> void:
	var count := faces.size()
	var columns := mini(count, MAX_PER_ROW)
	var rows := ceili(count / float(MAX_PER_ROW))
	var dice_size := Vector2(columns * PITCH.x - 2, rows * PITCH.y - 2)

	# One die with nothing added is its own total, so the equation only shows when it says something new
	if count > 1 or modifier != 0:
		var palette := DieArt.palette(stat)
		if modifier != 0:
			var lines: Array = ["%+d" % modifier]
			if stat != &"":
				lines.append(String(stat))
			_equation.append(_label(lines, [palette.light, palette.base], [3, 2]))
		_equation.append(_label(["="], [EQUALS_COLOR], [3]))
		_equation.append(_label([str(_total)], [TOTAL_COLOR], [4]))

	var content := dice_size
	for part in _equation:
		content.x += GAP + part.texture.get_width()
		content.y = maxf(content.y, part.texture.get_height())
	# 2 extra rows at the bottom for the slab's front lip
	var tray_size := content + Vector2(TRAY_PADDING * 2) + Vector2(0, 2)
	_tray = Rect2(((Vector2(ART_SIZE) - tray_size) / 2.0 + Vector2(0, 12)).floor(), tray_size)
	var origin := _tray.position + Vector2(TRAY_PADDING)
	for _i in 16:
		_specks.append(_tray.position + Vector2(
			_rng.randi_range(2, int(_tray.size.x) - 3), _rng.randi_range(2, int(_tray.size.y) - 4)))

	var dice_origin := origin + Vector2(0, floorf((content.y - dice_size.y) / 2.0))
	for i in count:
		var die := _Die.new()
		die.sides = sides
		die.stat = stat
		die.result = faces[i]
		die.face = _rng.randi_range(1, sides)
		die.slot = dice_origin + Vector2(i % MAX_PER_ROW * PITCH.x + 17, floori(float(i) / MAX_PER_ROW) * PITCH.y + 18)
		# Each die comes in from just up-left of its own slot, so a big handful lands in reading order without crossing
		die.start = die.slot - Vector2(44 + _rng.randf() * 10, 0)
		die.delay = 0.0 if reduced_motion else FADE_TIME + i * 0.07
		die.duration = 0.0 if reduced_motion else 0.72 + _rng.randf() * 0.12
		die.height = 28.0 + _rng.randf() * 6.0
		die.spin = TAU * (1.25 + _rng.randf() * 0.75) * (1.0 if _rng.randf() < 0.5 else -1.0)
		die.next_flip = die.delay
		die.sprite = Sprite2D.new()
		# Shift the 34x38 image so the sprite origin is the body center, which keeps rotation on the body
		die.sprite.offset = Vector2(0, 1)
		die.sprite.texture = DieArt.texture(die.face, stat)
		die.sprite.visible = false
		_stage.add_child(die.sprite)
		_dice.append(die)

	var x := origin.x + dice_size.x
	for part in _equation:
		var width := part.texture.get_width()
		x += GAP
		part.position = Vector2(x + width / 2.0, origin.y + content.y / 2.0).floor()
		x += width
		if part != _equation[-1] and not reduced_motion:
			part.position.x += SLIDE
	if not _equation.is_empty() and not reduced_motion:
		_equation[-1].scale = Vector2(1.6, 1.6)


func _label(lines: Array, colors: Array, scales: Array) -> Sprite2D:
	var typed_colors: Array[Color] = []
	typed_colors.assign(colors)
	var sprite := Sprite2D.new()
	sprite.texture = PixelFont.label(PackedStringArray(lines), typed_colors, PackedInt32Array(scales), STONE_OUTLINE)
	sprite.visible = false
	_stage.add_child(sprite)
	return sprite


func _process(delta: float) -> void:
	var step := delta / time_scale
	_time += step
	for die in _dice:
		_update_die(die)
	for i in range(_dust.size() - 1, -1, -1):
		_dust[i].position += _dust[i].velocity * step
		if _time >= _dust[i].until:
			_dust.remove_at(i)
	_stage.position.y = 1.0 if _time < _shake_until else 0.0
	_stage.queue_redraw()


func _update_die(die: _Die) -> void:
	if die.landed or _time < die.delay:
		return
	die.sprite.visible = true
	var progress := 1.0 if die.duration <= 0.0 else clampf((_time - die.delay) / die.duration, 0.0, 1.0)
	var eased := 1.0 - pow(1.0 - progress, 3.0)
	# Starts at full height, hits the slab a third of the way in, then one smaller hop lands at progress 1
	die.lift = die.height * absf(sin(PI * (BOUNCES * progress + 0.5))) * pow(1.0 - progress, 1.5)
	die.sprite.position = Vector2(lerpf(die.start.x, die.slot.x, eased), die.slot.y - die.lift)
	# Eighth-turn steps read as pixel-art rotation frames instead of a smooth spin
	die.sprite.rotation = snappedf(die.spin * (1.0 - eased), PI / 8.0)
	if progress < SETTLE_AT:
		if _time >= die.next_flip:
			die.face = _other_face(die)
			die.next_flip = _time + lerpf(0.035, 0.11, progress)
			die.sprite.texture = DieArt.texture(die.face, die.stat)
	elif die.face != die.result:
		die.face = die.result
		die.sprite.texture = DieArt.texture(die.face, die.stat)
	if progress >= 1.0:
		_land(die)


func _other_face(die: _Die) -> int:
	if die.sides < 2:
		return die.face
	var face := _rng.randi_range(1, die.sides - 1)
	return face + 1 if face >= die.face else face


func _land(die: _Die) -> void:
	die.landed = true
	die.lift = 0.0
	die.sprite.position = die.slot
	die.sprite.rotation = 0.0
	_landed_count += 1
	if not reduced_motion:
		_shake_until = _time + 0.05
		_spawn_dust(die.slot)
		die.sprite.texture = DieArt.texture(die.result, die.stat, true)
		# Squash anchored at the ground: the center starts low and rises back as the die regains height
		die.sprite.scale = Vector2(1.3, 0.75)
		die.sprite.position.y += GROUND_OFFSET * 0.25
		var unflash := func() -> void: die.sprite.texture = DieArt.texture(die.result, die.stat)
		var tween := _new_tween()
		tween.tween_property(die.sprite, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(die.sprite, "position:y", die.slot.y, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_callback(unflash).set_delay(0.05)
	if _landed_count == _dice.size():
		_reveal()


func _spawn_dust(slot: Vector2) -> void:
	var ground := slot + Vector2(0, GROUND_OFFSET)
	for side in [-1.0, 1.0]:
		for speed in [28.0, 46.0]:
			var dust := _Dust.new()
			dust.position = ground + Vector2(side * 6.0, 0.0)
			dust.velocity = Vector2(side * speed, -speed * 0.3)
			dust.until = _time + 0.2
			_dust.append(dust)


func _reveal() -> void:
	var tween := _new_tween()
	tween.tween_interval(0.12)
	for part in _equation:
		tween.tween_callback(part.show)
		if reduced_motion:
			continue
		if part == _equation[-1]:
			tween.tween_property(part, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		else:
			tween.tween_property(part, "position:x", part.position.x - SLIDE, 0.08).set_ease(Tween.EASE_OUT)
			tween.tween_interval(0.05)
	tween.tween_interval(hold_time)
	if not reduced_motion:
		tween.tween_property(_scrim, "color:a", 0.0, FADE_TIME)
		tween.parallel().tween_property(_container, "modulate:a", 0.0, FADE_TIME)
	tween.tween_callback(_finish)


func _finish() -> void:
	clear()
	finished.emit(_total)


func _new_tween() -> Tween:
	var tween := create_tween().set_speed_scale(1.0 / time_scale)
	_tweens.append(tween)
	return tween


func _draw_stage() -> void:
	if _tray.size == Vector2.ZERO:
		return
	_chipped_rect(_tray.grow(1.0), STONE_OUTLINE)
	_chipped_rect(_tray, STONE)
	_stage.draw_rect(Rect2(_tray.position.x + 1, _tray.position.y, _tray.size.x - 2, 1), STONE_LIGHT)
	_stage.draw_rect(Rect2(_tray.position.x + 1, _tray.end.y - 2, _tray.size.x - 2, 2), STONE_DARK)
	for speck in _specks:
		_stage.draw_rect(Rect2(speck, Vector2.ONE), STONE_DARK)
	for die in _dice:
		if die.sprite.visible:
			_draw_shadow(die)
	for dust in _dust:
		_stage.draw_rect(Rect2(dust.position.round(), Vector2.ONE), STONE_LIGHT)


## Rect with its four corner pixels cut, the slab's chipped-stone silhouette
func _chipped_rect(rect: Rect2, color: Color) -> void:
	_stage.draw_rect(Rect2(rect.position.x + 1, rect.position.y, rect.size.x - 2, rect.size.y), color)
	_stage.draw_rect(Rect2(rect.position.x, rect.position.y + 1, rect.size.x, rect.size.y - 2), color)


## Shadow cast down and right of the die's bottom corner, shrinking as the die rises
func _draw_shadow(die: _Die) -> void:
	var lift_ratio := clampf(die.lift / die.height, 0.0, 1.0)
	var half := roundi(lerpf(11.0, 4.0, lift_ratio))
	var x := roundi(die.sprite.position.x) + 2
	var y := roundi(die.slot.y + GROUND_OFFSET)
	_stage.draw_rect(Rect2(x - half, y, half * 2, 1), SHADOW)
	_stage.draw_rect(Rect2(x - half + 3, y + 1, half * 2 - 6, 1), SHADOW)
