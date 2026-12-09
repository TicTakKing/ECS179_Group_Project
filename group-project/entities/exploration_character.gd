class_name ExplorationCharacter
extends Node3D
## An exploration unit occupies a world cell. Its artwork is drawn in the 2D canvas
## at the projected foot position, with the same pixel scale as the dungeon.

enum Art { FIGHTER, ARCHER, HEALER, MAGE, MELEE_ENEMY }

## The same keyframed libraries combat plays, so exploration holds and blinks on the same timing.
const ART_LIBRARIES := {
	Art.FIGHTER: preload("res://entities/visuals/animation_libraries/hero_visuals.tres"),
	Art.ARCHER: preload("res://entities/visuals/animation_libraries/archer_visuals.tres"),
	Art.HEALER: preload("res://entities/visuals/animation_libraries/healer_visuals.tres"),
	Art.MAGE: preload("res://entities/visuals/animation_libraries/mage_visuals.tres"),
	Art.MELEE_ENEMY: preload("res://entities/visuals/animation_libraries/m_enemy_visuals.tres"),
}

const DIRECTIONS := [&"down", &"left", &"right", &"up"]
const WALL_OCCLUSION := preload("res://entities/exploration_occlusion.gdshader")
# At the fixed 45° pitch, one-cell walls can only cover the visible artwork from
# nearby cells. The square needs to include diagonal neighbours during a turn.
const WALL_SAMPLE_RADIUS := 2
const WALL_SAMPLE_WIDTH := WALL_SAMPLE_RADIUS * 2 + 1

static var _frames_by_art: Dictionary[Art, SpriteFrames] = {}

@export var art: Art = Art.ARCHER
@export var artwork_scale: float = 1.0
## The pose and the way the unit faces on the grid, named as they read with the camera
## unturned: `walk_down` is a walk toward +y. The sprite plays whichever row of the sheet
## shows that direction through the current camera, so after a quarter turn a `walk_down`
## unit plays `walk_right` and still looks like it is walking toward +y (#203).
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
			_frames_by_art[art] = _make_frames(ART_LIBRARIES[art])
		return _frames_by_art[art]

var _sprite: AnimatedSprite2D
## The clip actually on the sprite: `animation` turned through the camera.
var _shown: StringName = &""
var _measurable_art := false
var _terrain: TileController
var _occlusion: ShaderMaterial
var _wall_cells := PackedVector3Array()


func _ready() -> void:
	position = IsoMetrics.cell_to_world(cell)
	# Let the camera settle its follow position before projecting the artwork.
	process_priority = 10
	_sprite = AnimatedSprite2D.new()
	_sprite.name = &"Artwork"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.centered = false
	# Fight and conversation markers draw over the same terrain as occupants, but
	# are intentionally absent from the occupancy model used for movement.
	_terrain = get_node_or_null(^"../../TileController") as TileController
	_occlusion = ShaderMaterial.new()
	_occlusion.shader = WALL_OCCLUSION
	_occlusion.set_shader_parameter(&"half_cell", IsoMetrics.CELL * 0.5)
	_wall_cells.resize(WALL_SAMPLE_WIDTH * WALL_SAMPLE_WIDTH)
	_sprite.material = _occlusion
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
	# A camera turn changes which row shows the unit's facing, standing still included.
	if not _measurable_art and _shown_clip(camera) != _shown:
		_turn_row(camera)
	var camera_transform := camera.get_camera_transform()
	_occlusion.set_shader_parameter(&"fog_depth",
		camera_transform.basis.z.normalized().dot(camera_transform.origin - global_position))
	# Foreground feet draw over background sprites. World labels use z = 0.
	_sprite.z_index = clampi(roundi(foot.y) - roundi(viewport_size.y), -4096, -1)
	_update_occlusion(camera, foot, pixel_scale)


func _update_occlusion(camera: Camera3D, foot: Vector2, pixel_scale: float) -> void:
	var terrain := _terrain.model if _terrain != null else grid
	var count := 0
	var basis := camera.global_basis
	if terrain != null:
		var center := IsoMetrics.world_to_cell(global_position)
		for y in range(center.y - WALL_SAMPLE_RADIUS, center.y + WALL_SAMPLE_RADIUS + 1):
			for x in range(center.x - WALL_SAMPLE_RADIUS, center.x + WALL_SAMPLE_RADIUS + 1):
				var wall_cell := Vector2i(x, y)
				var height := terrain.height_at(wall_cell)
				if height <= 0:
					continue
				_wall_cells[count] = IsoMetrics.cell_to_world(wall_cell, height)
				count += 1
	_occlusion.set_shader_parameter(&"wall_count", count)
	if count == 0:
		return
	var right := basis.x.normalized()
	var down := Vector3.DOWN
	var rounding := (_sprite.position - foot) / (pixel_scale * IsoMetrics.PX_PER_UNIT)
	_occlusion.set_shader_parameter(&"anchor", global_position + right * rounding.x + down * rounding.y)
	_occlusion.set_shader_parameter(&"pixel_right", right * artwork_scale / IsoMetrics.PX_PER_UNIT)
	_occlusion.set_shader_parameter(&"pixel_down", down * artwork_scale / IsoMetrics.PX_PER_UNIT)
	_occlusion.set_shader_parameter(&"toward_camera", basis.z.normalized())
	_occlusion.set_shader_parameter(&"wall_cells", _wall_cells)


## Where a click counts as clicking this character, in viewport coordinates. A little smaller
## than the 32x32 figure, so the middle of the tile behind (32 px up) still reads as floor.
func screen_body_rect() -> Rect2:
	if _sprite == null or not _sprite.is_visible_in_tree():
		return Rect2()
	var body := Rect2(Vector2(-12.0, -28.0), Vector2(24.0, 28.0))
	return _sprite.get_global_transform_with_canvas() * body


## Higher draws in front, so the frontmost body wins a click
func draw_order() -> int:
	return _sprite.z_index if _sprite != null else -4096


func _play() -> void:
	var clip := _shown_clip(_camera())
	if not _sprite.sprite_frames.has_animation(clip):
		return
	_sprite.play(clip)
	_shown = clip
	# Offset inside the first hold, so neighbours don't blink in step.
	var phase := absi((cell.x * 73856093) ^ (cell.y * 19349663))
	_sprite.set_frame_and_progress(0, float(phase % 64) / 64.0)



## Swaps to the row the camera now shows, at the same point in the cycle, so a turn reads
## as the view moving rather than the unit restarting its animation.
func _turn_row(camera: Camera3D) -> void:
	var clip := _shown_clip(camera)
	if not _sprite.sprite_frames.has_animation(clip):
		return
	var frame := _sprite.frame
	var progress := _sprite.frame_progress
	_sprite.play(clip)
	_shown = clip
	_sprite.set_frame_and_progress(frame % _sprite.sprite_frames.get_frame_count(clip), progress)


## `animation` with its grid facing turned into the sheet row `camera` sees it as.
func _shown_clip(camera: Camera3D) -> StringName:
	var pose_and_facing := String(animation)
	var split := pose_and_facing.rfind("_")
	if split < 0:
		return animation
	var facing := StringName(pose_and_facing.substr(split + 1))
	return StringName(pose_and_facing.substr(0, split + 1)
		+ String(IsoMetrics.screen_facing(facing, camera)))


func _camera() -> Camera3D:
	return get_viewport().get_camera_3d() if is_inside_tree() else null


func use_measurable_art() -> void:
	_measurable_art = true


static func _make_frames(library: AnimationLibrary) -> SpriteFrames:
	var result := SpriteFrames.new()
	result.remove_animation(&"default")
	for prefix in ["idle", "walk"]:
		for facing: StringName in DIRECTIONS:
			var clip := StringName("%s_%s" % [prefix, facing])
			_add_clip(result, clip, library.get_animation(clip))
	return result


## One frame per `frame_coords` key, each held until the next key.
static func _add_clip(result: SpriteFrames, clip: StringName, anim: Animation) -> void:
	var sheet: Texture2D = _first_key(anim, ^"IsoSprite3D:texture")
	var columns: int = _first_key(anim, ^"IsoSprite3D:hframes")
	var rows: int = _first_key(anim, ^"IsoSprite3D:vframes")
	var frame_px := sheet.get_size() / Vector2(columns, rows)
	var track := anim.find_track(^"IsoSprite3D:frame_coords", Animation.TYPE_VALUE)
	result.add_animation(clip)
	# At 1 fps a frame's duration is its length in seconds.
	result.set_animation_speed(clip, 1.0)
	var count := anim.track_get_key_count(track)
	for key in count:
		var start := anim.track_get_key_time(track, key)
		var end := anim.track_get_key_time(track, key + 1) if key + 1 < count else anim.length
		var coords: Vector2i = anim.track_get_key_value(track, key)
		var frame := AtlasTexture.new()
		frame.atlas = sheet
		frame.region = Rect2(Vector2(coords) * frame_px, frame_px)
		frame.filter_clip = true
		result.add_frame(clip, frame, end - start)


static func _first_key(anim: Animation, path: NodePath) -> Variant:
	return anim.track_get_key_value(anim.find_track(path, Animation.TYPE_VALUE), 0)
