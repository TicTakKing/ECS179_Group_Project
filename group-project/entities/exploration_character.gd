class_name ExplorationCharacter
extends Node3D
## An exploration unit occupies a world cell. Its artwork is drawn in the 2D canvas
## at the projected foot position, with the same pixel scale as the dungeon.

enum Art { FIGHTER, ARCHER, HEALER, MAGE, MELEE_ENEMY }

const ART_SHEETS := {
	Art.FIGHTER: [
		preload("res://common/assets/characters/hero/sprite_sheets/hero_idle.png"),
		preload("res://common/assets/characters/hero/sprite_sheets/hero_walk.png"),
	],
	Art.ARCHER: [
		preload("res://common/assets/characters/archer/sprite_sheets/archer_idle.png"),
		preload("res://common/assets/characters/archer/sprite_sheets/archer_walk.png"),
	],
	Art.HEALER: [
		preload("res://common/assets/characters/healer/sprite_sheets/healer_idle.png"),
		preload("res://common/assets/characters/healer/sprite_sheets/healer_walk.png"),
	],
	Art.MAGE: [
		preload("res://common/assets/characters/mage/sprite_sheets/mage_idle.png"),
		preload("res://common/assets/characters/mage/sprite_sheets/mage_walk.png"),
	],
	Art.MELEE_ENEMY: [
		preload("res://common/assets/characters/melee_enemy/sprite_sheets/m_enemy_idle.png"),
		preload("res://common/assets/characters/melee_enemy/sprite_sheets/m_enemy_walk.png"),
	],
}
const DIRECTIONS := [&"down", &"left", &"right", &"up"]
const FRAME_PX := 64

static var _frames_by_art: Dictionary[Art, SpriteFrames] = {}

@export var art: Art = Art.ARCHER
@export var artwork_scale: float = 1.0
@export var animation: StringName = &"idle_down":
	set(value):
		animation = value
		if _sprite != null:
			_play()
@export var cell := Vector2i.ZERO:
	set(value):
		cell = value
		if grid != null:
			grid.move_occupant(self, value)
		if is_inside_tree():
			position = IsoMetrics.cell_to_world(cell)

var grid: GridModel
var frames: SpriteFrames:
	get:
		if not _frames_by_art.has(art):
			_frames_by_art[art] = _make_frames(ART_SHEETS[art])
		return _frames_by_art[art]

var _sprite: AnimatedSprite2D
var _measurable_art := false


func _ready() -> void:
	position = IsoMetrics.cell_to_world(cell)
	# Let the camera settle its follow position before projecting the artwork.
	process_priority = 10
	_sprite = AnimatedSprite2D.new()
	_sprite.name = &"Artwork"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.centered = false
	if _measurable_art:
		_sprite.sprite_frames = SpriteFrames.new()
		_sprite.sprite_frames.add_frame(&"default", FakeArt.character())
		_sprite.offset = Vector2(-16, -32)
	else:
		_sprite.sprite_frames = frames
		# Match the foot offsets of the same actors in the combat scenes.
		_sprite.offset = Vector2(-31, -48) if art == Art.FIGHTER else Vector2(-32, -47)
		_play()
	_sprite.hide()
	add_child(_sprite)
	visibility_changed.connect(_update_projection)
	_update_projection()


func _process(_delta: float) -> void:
	_update_projection()


func _update_projection() -> void:
	var camera := get_viewport().get_camera_3d()
	_sprite.visible = is_visible_in_tree() and camera != null \
			and not camera.is_position_behind(global_position)
	if not _sprite.visible:
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var foot := IsoMetrics.camera_to_screen(camera.unproject_position(global_position), viewport_size)
	var pixel_scale := viewport_size.x / (camera.size * IsoMetrics.PX_PER_UNIT)
	_sprite.position = foot.round()
	_sprite.scale = Vector2.ONE * pixel_scale * artwork_scale
	# Foreground feet draw over background sprites. World labels use z = 0.
	_sprite.z_index = clampi(roundi(foot.y) - roundi(viewport_size.y), -4096, -1)


func _play() -> void:
	if not _sprite.sprite_frames.has_animation(animation):
		return
	_sprite.play(animation)
	var frame_count := _sprite.sprite_frames.get_frame_count(animation)
	if frame_count > 1:
		var phase := absi((cell.x * 73856093) ^ (cell.y * 19349663))
		_sprite.set_frame_and_progress(phase % frame_count, 0.0)


func use_measurable_art() -> void:
	_measurable_art = true


static func _make_frames(sheets: Array) -> SpriteFrames:
	var result := SpriteFrames.new()
	result.remove_animation(&"default")
	for state in [0, 1]:
		var sheet: Texture2D = sheets[state]
		var prefix := "idle" if state == 0 else "walk"
		for row in DIRECTIONS.size():
			var clip := StringName("%s_%s" % [prefix, DIRECTIONS[row]])
			result.add_animation(clip)
			result.set_animation_speed(clip, 8.0 if state == 0 else 10.0)
			# The idle up row ends after four frames. Its remaining cells are transparent padding.
			var frame_count := 4 if state == 0 and DIRECTIONS[row] == &"up" else sheet.get_width() / FRAME_PX
			for column in frame_count:
				var frame := AtlasTexture.new()
				frame.atlas = sheet
				frame.region = Rect2(column * FRAME_PX, row * FRAME_PX, FRAME_PX, FRAME_PX)
				frame.filter_clip = true
				result.add_frame(clip, frame)
	return result
