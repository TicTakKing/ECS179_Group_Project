class_name DayNightCycle
extends Node

const CYCLE_SECONDS := 240.0
const PREVIEW_CYCLE_SECONDS := 10.0
const LIGHT_UPDATE_SECONDS := 0.15
const FOG_COLOR_PARAMETER := &"dungeon_fog_color"
const FOG_RANGE_PARAMETER := &"dungeon_fog_range"
const SKY_SUN_HEIGHT_PARAMETER := &"dungeon_sky_sun_height"
const SKY_SUN_DIRECTION_PARAMETER := &"dungeon_sky_sun_direction"
const SKY_SUN_LIGHT_PARAMETER := &"dungeon_sky_sun_light"
const SKY_AMBIENT_PARAMETER := &"dungeon_sky_ambient"
## Cycle phase the daylight warp maps to sunrise, so elapsed 0 stays dawn
## 0.739... solves x = cos(x), where phase - cos(phase * TAU) / TAU reaches 0
const SUNRISE_PHASE := 0.7390851332151607 / TAU

# RGB temperatures apply with the Compatibility renderer's default (nonphysical) lights.
const LIGHT_COLORS := [
	Color("#ffbe87"), Color("#fff1df"), Color("#ffaf7c"), Color("#a2baff"), Color("#ffbe87"),
]
const DAY_AMBIENT := Color("#f5d9bd")
const NIGHT_AMBIENT := Color("#a9beff")
const DAY_FOG := Color("#74869c")
const NIGHT_FOG := Color("#36486e")
const TWILIGHT_FOG := Color("#846957")

static var _fog_owner: DayNightCycle
static var _applied_globals: Dictionary[StringName, Variant] = {}

@export var world_light: DirectionalLight3D
@export var combat_light: DirectionalLight3D
@export var world_environment: WorldEnvironment
@export var combat_environment: WorldEnvironment
@export_range(0.0, 1.0, 0.01) var far_fog_opacity := 0.38

var elapsed := 0.0
var preview_enabled := false
var _until_light_update := 0.0
var _environment: Environment
var _fog_range := Vector2.ZERO


func _ready() -> void:
	# Both branches share a per-run environment, leaving the authored resource intact.
	_environment = world_environment.environment.duplicate() as Environment
	world_environment.environment = _environment
	combat_environment.environment = _environment
	EventBus.state_changed.connect(_on_state_changed)
	_fog_owner = self
	_apply_lighting()
	_sync_fog_range()


func _exit_tree() -> void:
	if _fog_owner == self:
		_set_shader_global(FOG_COLOR_PARAMETER, Vector4.ZERO)
		_set_shader_global(FOG_RANGE_PARAMETER, Vector2(0.0, 1.0))
		_set_shader_global(SKY_SUN_HEIGHT_PARAMETER, 0.0)
		_set_shader_global(SKY_SUN_DIRECTION_PARAMETER, Vector3.UP)
		_set_shader_global(SKY_SUN_LIGHT_PARAMETER, Vector4.ZERO)
		_set_shader_global(SKY_AMBIENT_PARAMETER, Vector3.ONE)
		_fog_owner = null


func _process(delta: float) -> void:
	_sync_fog_range()
	match GameManager.current_state:
		GameManager.State.MAIN_MENU, GameManager.State.EXPLORATION, GameManager.State.DIALOGUE, GameManager.State.COMBAT:
			var cycle_step := delta * CYCLE_SECONDS / PREVIEW_CYCLE_SECONDS if preview_enabled else delta
			elapsed = fposmod(elapsed + cycle_step, CYCLE_SECONDS)
			_until_light_update -= cycle_step
			if _until_light_update <= 0.0:
				_until_light_update = LIGHT_UPDATE_SECONDS
				_apply_lighting()


func toggle_preview() -> void:
	preview_enabled = not preview_enabled


func set_in_place_combat(active: bool) -> void:
	combat_light.visible = not active
	# A WorldEnvironment contributes even when its scene branch is hidden.
	var arena_environment: Environment = null if active else _environment
	if combat_environment.environment != arena_environment:
		combat_environment.environment = arena_environment


func _on_state_changed(state: int) -> void:
	if state == GameManager.State.MAIN_MENU:
		elapsed = 0.0
		preview_enabled = false
		_until_light_update = 0.0
		_apply_lighting()


func _apply_lighting() -> void:
	# Warped phase then runs 0 to 1 from sunrise, so the color table and wrap stay seamless
	var phase := elapsed / CYCLE_SECONDS + SUNRISE_PHASE
	# mess with the phase to give a briefer daylight period
	phase -= cos(phase * TAU) / TAU
	var sun_height := sin(phase * TAU)
	var daylight := 0.5 + 0.5 * sun_height
	var color_position := phase * 4.0
	var color_index := mini(floori(color_position), 3)
	var blend := smoothstep(0.0, 1.0, color_position - color_index)
	var temperature: Color = LIGHT_COLORS[color_index].lerp(LIGHT_COLORS[color_index + 1], blend)
	var rotation := Vector3(lerpf(-31.0, -58.0, daylight), 35.0 + phase * 360.0, 0.0)
	var energy := lerpf(0.36, 1.03, daylight)
	_apply_light(world_light, rotation, temperature, energy)
	_apply_light(combat_light, rotation, temperature, energy)
	_environment.ambient_light_color = NIGHT_AMBIENT.lerp(DAY_AMBIENT, daylight)
	_environment.ambient_light_energy = lerpf(0.16, 0.25, daylight)
	# Approximate the warmer horizon and cooler skylight with one depth-fog tint.
	var twilight := 1.0 - absf(daylight * 2.0 - 1.0)
	_environment.fog_light_color = NIGHT_FOG.lerp(DAY_FOG, daylight).lerp(
		TWILIGHT_FOG, twilight * twilight)
	if _fog_owner == self:
		_set_shader_global(SKY_SUN_HEIGHT_PARAMETER, sun_height)
		# Directional lights emit along -Z, so +Z points toward the source.
		_set_shader_global(
			SKY_SUN_DIRECTION_PARAMETER, world_light.global_basis.z.normalized())
		var sun_color := world_light.light_color.srgb_to_linear()
		_set_shader_global(SKY_SUN_LIGHT_PARAMETER,
			Vector4(sun_color.r, sun_color.g, sun_color.b, world_light.light_energy))
		var ambient_color := _environment.ambient_light_color.srgb_to_linear()
		_set_shader_global(SKY_AMBIENT_PARAMETER,
			Vector3(ambient_color.r, ambient_color.g, ambient_color.b))
		var haze := _environment.fog_light_color.srgb_to_linear()
		var amount := far_fog_opacity if _environment.fog_enabled else 0.0
		_set_shader_global(
			FOG_COLOR_PARAMETER, Vector4(haze.r, haze.g, haze.b, amount))


func _sync_fog_range() -> void:
	var camera := get_viewport().get_camera_3d()
	if _fog_owner != self or camera == null:
		return
	var depth_range := visible_floor_fog_range(camera)
	if not depth_range.is_equal_approx(_fog_range):
		_fog_range = depth_range
		_set_shader_global(FOG_RANGE_PARAMETER, _fog_range)


static func applied_shader_global(param: StringName) -> Variant:
	return _applied_globals.get(param)


func _set_shader_global(param: StringName, value: Variant) -> void:
	RenderingServer.global_shader_parameter_set(param, value)
	_applied_globals[param] = value


static func visible_floor_fog_range(camera: Camera3D) -> Vector2:
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var transform := camera.get_camera_transform()
	var back := transform.basis.z.normalized()
	if absf(back.y) < 0.001:
		return Vector2(camera.near, camera.far)

	# Intersect the top and bottom of the stretched view with the dungeon floor.
	var screen_x := viewport_size.x * 0.5
	var top := camera.project_ray_origin(
		IsoMetrics.screen_to_camera(Vector2(screen_x, 0.0), viewport_size))
	var bottom := camera.project_ray_origin(
		IsoMetrics.screen_to_camera(Vector2(screen_x, viewport_size.y), viewport_size))
	var top_depth := back.dot(transform.origin - top) + top.y / back.y
	var bottom_depth := back.dot(transform.origin - bottom) + bottom.y / back.y
	var near_depth := clampf(minf(top_depth, bottom_depth), camera.near, camera.far - 0.01)
	var far_depth := clampf(maxf(top_depth, bottom_depth), near_depth + 0.01, camera.far)
	return Vector2(lerpf(near_depth, far_depth, 0.12), lerpf(near_depth, far_depth, 0.98))


func _apply_light(
	light: DirectionalLight3D, rotation: Vector3, temperature: Color, energy: float
) -> void:
	light.rotation_degrees = rotation
	light.light_color = temperature
	light.light_energy = energy
