@tool
class_name IsoSprite3D
extends Node3D
## A world-space anchor for a canvas sprite. The existing animation tracks address
## the anchor by name and set its sheet and frame properties.

const FLASH_SHADER := preload("res://entities/visuals/combat_sprite.gdshader")

@export var body_px: Rect2i
@export var texture: Texture2D
@export var hframes: int = 1
@export var vframes: int = 1
@export var frame: int:
	get:
		return frame_coords.y * hframes + frame_coords.x
	set(value):
		frame_coords = Vector2i(value % hframes, value / hframes)
@export var frame_coords: Vector2i
@export var region_enabled: bool
@export var region_rect: Rect2

var artwork: Sprite2D
var _shadow: ActorShadow
## Editor-only stand-in so the sheet and frame show while animating. Never saved, never in the game.
var _preview: Sprite3D


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		return
	ShaderLighting.subscribe(_on_lighting_changed)
	if artwork != null and artwork.material is ShaderMaterial:
		ShaderLighting.apply_to(artwork.material as ShaderMaterial)


func _ready() -> void:
	if Engine.is_editor_hint():
		_make_editor_preview()
		return
	_shadow = ActorShadow.new()
	add_child(_shadow)
	# Project after the camera and animation have updated.
	process_priority = 10
	artwork = Sprite2D.new()
	artwork.name = &"Artwork"
	artwork.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	artwork.centered = false
	var flash_material := ShaderMaterial.new()
	flash_material.shader = FLASH_SHADER
	flash_material.set_shader_parameter(&"px_per_unit", IsoMetrics.PX_PER_UNIT)
	artwork.material = flash_material
	add_child(artwork)
	ShaderLighting.apply_to(flash_material)
	visibility_changed.connect(_update_artwork)
	_update_artwork()


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	ShaderLighting.unsubscribe(_on_lighting_changed)


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		_update_editor_preview()
		return
	_update_artwork()


func _on_lighting_changed() -> void:
	if artwork != null and artwork.material is ShaderMaterial:
		ShaderLighting.apply_to(artwork.material as ShaderMaterial)


func _update_artwork() -> void:
	var camera := get_viewport().get_camera_3d()
	_shadow.visible = texture != null
	artwork.visible = texture != null and is_visible_in_tree() and camera != null \
			and not camera.is_position_behind(global_position)
	if not artwork.visible:
		return

	if artwork.texture != texture:
		artwork.texture = texture
	if artwork.hframes != hframes:
		artwork.hframes = hframes
	if artwork.vframes != vframes:
		artwork.vframes = vframes
	if artwork.region_enabled != region_enabled:
		artwork.region_enabled = region_enabled
	if artwork.region_rect != region_rect:
		artwork.region_rect = region_rect
	
	#debug to remove 
	if artwork.frame_coords != frame_coords:
		var anim_player := get_parent().get_node_or_null("AnimationPlayer") as AnimationPlayer
		var anim_name := anim_player.current_animation if anim_player else &"none"
		var anim_pos := snappedf(anim_player.current_animation_position, 0.01) if anim_player else -1.0
		print(Time.get_ticks_msec(), "ms | anim: ", anim_name, " | pos: ", anim_pos, " | coords: ", frame_coords)
		
	if artwork.frame_coords != frame_coords and frame_coords.x >= 0 and frame_coords.x < hframes \
			and frame_coords.y >= 0 and frame_coords.y < vframes:
		artwork.frame_coords = frame_coords

	var body := body_px if body_px.has_area() else Rect2i(Vector2i.ZERO, frame_size_px())
	artwork.offset = Vector2(-(body.position.x + body.size.x * 0.5), -body.end.y)
	var viewport_size := get_viewport().get_visible_rect().size
	var foot := IsoMetrics.camera_to_screen(camera.unproject_position(global_position), viewport_size)
	artwork.position = foot.round()
	artwork.scale = Vector2.ONE * viewport_size.x / (camera.size * IsoMetrics.PX_PER_UNIT)
	var camera_transform := camera.get_camera_transform()
	var view_dir := camera_transform.basis.z.normalized()
	var cam_right_xz := Vector2(camera_transform.basis.x.x, camera_transform.basis.x.z)
	var world_right := Vector3(cam_right_xz.x, 0.0, cam_right_xz.y).normalized() \
			if cam_right_xz.length_squared() > 0.0001 else Vector3.RIGHT
	var mat := artwork.material as ShaderMaterial
	mat.set_shader_parameter(&"fog_depth", view_dir.dot(camera_transform.origin - global_position))
	mat.set_shader_parameter(&"sprite_origin", global_position)
	mat.set_shader_parameter(&"world_right", world_right)
	mat.set_shader_parameter(&"view_dir", view_dir)
	mat.set_shader_parameter(&"body_size_px", Vector2(body.size))
	
	var fighter := _fighter()
	mat.set_shader_parameter(&"silhouette_color", WallOcclusion.side_color(fighter.is_player_side) \
			if fighter != null else WallOcclusion.NEUTRAL_SILHOUETTE)
	WallOcclusion.apply(mat, _terrain(fighter), global_position)

	artwork.z_index = clampi(roundi(foot.y) - roundi(viewport_size.y), -4096, -1)

## The Character this sprite draws (Character > CharacterVisuals > IsoSprite3D), null in a bare scene
func _fighter() -> Character:
	var node := get_parent()
	while node != null and not node is Character:
		node = node.get_parent()
	return node as Character


## The board the fighter stands on: its own grid when it has one, otherwise the one Pathfinder
## routes over. That's the arena battlefield, or the dungeon during an in-place fight.
func _terrain(fighter: Character) -> GridModel:
	if fighter != null and fighter.grid != null:
		return fighter.grid
	return Pathfinder.get_grid()


## Editor only: a Sprite3D that shows the current sheet and frame, so animations
## can be keyframed by eye. It is internal and has no owner, so it is never saved
## into the scene and never exists in the running game.
func _make_editor_preview() -> void:
	_preview = Sprite3D.new()
	_preview.centered = false
	_preview.pixel_size = 1.0 / IsoMetrics.PX_PER_UNIT  # same scale as the game
	_preview.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_preview.shaded = false
	_preview.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_preview.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	add_child(_preview, false, Node.INTERNAL_MODE_FRONT)
	_update_editor_preview()


func _update_editor_preview() -> void:
	if _preview == null:
		return
	_preview.visible = texture != null
	if texture == null:
		return
	if _preview.texture != texture:
		_preview.texture = texture
	if _preview.hframes != maxi(hframes, 1):
		_preview.hframes = maxi(hframes, 1)
	if _preview.vframes != maxi(vframes, 1):
		_preview.vframes = maxi(vframes, 1)
	if _preview.region_enabled != region_enabled:
		_preview.region_enabled = region_enabled
	if _preview.region_rect != region_rect:
		_preview.region_rect = region_rect
	if _preview.frame_coords != frame_coords and frame_coords.x >= 0 and frame_coords.x < hframes \
			and frame_coords.y >= 0 and frame_coords.y < vframes:
		_preview.frame_coords = frame_coords
	# Stand the body's bottom-centre on the node, as the game does. Sprite3D draws
	# upward from its offset, so the y offset is measured from the frame's bottom edge.
	var frame_px := frame_size_px()
	var body := body_px if body_px.has_area() else Rect2i(Vector2i.ZERO, frame_px)
	var wanted_offset := Vector2(-(body.position.x + body.size.x * 0.5), body.end.y - frame_px.y - 30)
	if _preview.offset != wanted_offset:
		_preview.offset = wanted_offset

func frame_size_px() -> Vector2i:
	if texture == null:
		return Vector2i.ZERO
	var base: Vector2 = region_rect.size if region_enabled else texture.get_size()
	return Vector2i(base / Vector2(hframes, vframes))


func footprint_px() -> Vector2i:
	return body_px.size if body_px.has_area() else frame_size_px()


## The selectable body in viewport coordinates, using the same transform as the
## canvas artwork. The sheet padding and attack effects are outside this rectangle.
func screen_body_rect() -> Rect2:
	if artwork == null or not artwork.is_visible_in_tree() or artwork.texture == null:
		return Rect2()
	var size := Vector2(footprint_px())
	var body := Rect2(Vector2(-size.x * 0.5, -size.y), size)
	return artwork.get_global_transform_with_canvas() * body


## Replace the sheet with the calibrated one-cell artwork used by render tests.
func use_measurable_art() -> void:
	region_enabled = false
	hframes = 1
	vframes = 1
	frame = 0
	body_px = Rect2i()
	texture = FakeArt.character()
