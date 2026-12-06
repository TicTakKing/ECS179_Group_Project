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


func _ready() -> void:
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
	artwork.material = flash_material
	add_child(artwork)
	visibility_changed.connect(_update_artwork)
	_update_artwork()


func _process(_delta: float) -> void:
	_update_artwork()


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
	(artwork.material as ShaderMaterial).set_shader_parameter(&"fog_depth",
		camera_transform.basis.z.normalized().dot(camera_transform.origin - global_position))
	artwork.z_index = clampi(roundi(foot.y) - roundi(viewport_size.y), -4096, -1)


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
