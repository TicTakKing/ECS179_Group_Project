## Free-flying inspection view for the placeholder grid: a plain perspective camera you
## can orbit the geometry with, to check that raised cells really are 1x1x1 boxes and
## that the wall tile sits upright on all four sides.
##
## Run it from the project root:
##     godot --path . common/tests/free_look.tscn
##
## This is a debug harness, not the game camera. It deliberately drops both halves of
## the camera contract -- the 45-degree orthographic rig and the clip-space stretch from
## `iso_stretch.gdshaderinc` -- because a stretched image is exactly what you cannot
## judge geometry from. The grid is re-materialled with a stock unshaded
## `StandardMaterial3D` over the same atlas, so UVs read as authored while the vertex
## stretch stays out of the way. Nothing here is what the game renders; use
## `camera_contract.tscn` for that.
extends Node3D

const MOVE_SPEED: float = 8.0
const SPRINT_MULTIPLIER: float = 4.0
const LOOK_SENSITIVITY: float = 0.003
const PITCH_LIMIT: float = 1.5

## Starting vantage: off to one side of the first raised region, high enough to see the
## top faces and two of the four walls at once.
const START_POSITION := Vector3(2.0, 7.0, 14.0)
const START_TARGET := Vector3(6.5, 1.0, 6.5)

var _camera: Camera3D
var _yaw: float = 0.0
var _pitch: float = 0.0
var _captured: bool = false


func _ready() -> void:
	var grid := GridRenderer.new()
	grid.name = "GridRenderer"
	add_child(grid)
	grid.model = TileController.placeholder_layout()
	grid.material_override = _debug_material()

	_camera = Camera3D.new()
	_camera.name = "FreeCamera"
	_camera.far = 256.0
	add_child(_camera)

	# Derive the look angles from the start framing, so flying continues from it
	# instead of snapping on the first mouse move.
	_camera.position = START_POSITION
	_camera.look_at(START_TARGET, Vector3.UP)
	_yaw = _camera.rotation.y
	_pitch = _camera.rotation.x

	_set_captured(true)
	print("free look: WASD move, Q/E down/up, Shift sprint, mouse look, Tab release mouse, Esc quit")


## Stock material over the floor atlas: no `iso_clip()`, so what you see is the
## mesh's real shape. `filter_nearest` keeps the 32px tiles crisp.
func _debug_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = TileAtlas.build()
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _captured:
		var motion := event as InputEventMouseMotion
		_yaw -= motion.relative.x * LOOK_SENSITIVITY
		_pitch = clampf(_pitch - motion.relative.y * LOOK_SENSITIVITY, -PITCH_LIMIT, PITCH_LIMIT)
		_camera.rotation = Vector3(_pitch, _yaw, 0.0)
	elif event is InputEventMouseButton and not _captured:
		if (event as InputEventMouseButton).pressed:
			_set_captured(true)
	elif event is InputEventKey and (event as InputEventKey).pressed:
		match (event as InputEventKey).physical_keycode:
			KEY_ESCAPE:
				get_tree().quit()
			KEY_TAB:
				_set_captured(not _captured)


func _process(delta: float) -> void:
	var input := Vector3(
		_axis(KEY_D, KEY_A),
		_axis(KEY_E, KEY_Q),
		_axis(KEY_S, KEY_W),
	)
	if input == Vector3.ZERO:
		return

	var speed: float = MOVE_SPEED
	if Input.is_physical_key_pressed(KEY_SHIFT):
		speed *= SPRINT_MULTIPLIER
	# Horizontal movement follows where the camera looks; vertical stays world-aligned.
	var basis := _camera.global_transform.basis
	var direction: Vector3 = basis.x * input.x + Vector3.UP * input.y + basis.z * input.z
	_camera.position += direction.normalized() * speed * delta


static func _axis(positive: Key, negative: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))


func _set_captured(captured: bool) -> void:
	_captured = captured
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
