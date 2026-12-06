class_name DayNightCycle
extends Node

const CYCLE_SECONDS := 180.0
const PREVIEW_CYCLE_SECONDS := 10.0
const LIGHT_UPDATE_SECONDS := 0.15
const SPRITE_FOG_PARAMETER := &"dungeon_sprite_fog"

# RGB temperatures apply with the Compatibility renderer's default (nonphysical) lights.
const LIGHT_COLORS := [
	Color("#ffbe87"), Color("#fff1df"), Color("#ffaf7c"), Color("#a2baff"), Color("#ffbe87"),
]
const DAY_AMBIENT := Color("#f5d9bd")
const NIGHT_AMBIENT := Color("#a9beff")
const DAY_FOG := Color("#74869c")
const NIGHT_FOG := Color("#36486e")
const TWILIGHT_FOG := Color("#846957")

static var _sprite_fog_owner: DayNightCycle

@export var world_light: DirectionalLight3D
@export var combat_light: DirectionalLight3D
@export var world_environment: WorldEnvironment
@export var combat_environment: WorldEnvironment

var elapsed := 0.0
var preview_enabled := false
var _until_light_update := 0.0
var _environment: Environment


func _ready() -> void:
	# Both branches share a per-run environment, leaving the authored resource intact.
	_environment = world_environment.environment.duplicate() as Environment
	world_environment.environment = _environment
	combat_environment.environment = _environment
	EventBus.state_changed.connect(_on_state_changed)
	_sprite_fog_owner = self
	_apply_lighting()


func _exit_tree() -> void:
	if _sprite_fog_owner == self:
		RenderingServer.global_shader_parameter_set(SPRITE_FOG_PARAMETER, Vector4.ZERO)
		_sprite_fog_owner = null


func _process(delta: float) -> void:
	match GameManager.current_state:
		GameManager.State.EXPLORATION, GameManager.State.DIALOGUE, GameManager.State.COMBAT:
			var cycle_step := delta * CYCLE_SECONDS / PREVIEW_CYCLE_SECONDS if preview_enabled else delta
			elapsed = fposmod(elapsed + cycle_step, CYCLE_SECONDS)
			_until_light_update -= cycle_step
			if _until_light_update <= 0.0:
				_until_light_update = LIGHT_UPDATE_SECONDS
				_apply_lighting()


func toggle_preview() -> void:
	preview_enabled = not preview_enabled


func _on_state_changed(state: int) -> void:
	if state == GameManager.State.MAIN_MENU:
		elapsed = 0.0
		preview_enabled = false
		_until_light_update = 0.0
		_apply_lighting()


func _apply_lighting() -> void:
	var phase := elapsed / CYCLE_SECONDS
	var daylight := 0.5 + 0.5 * sin(phase * TAU)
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
	if _sprite_fog_owner == self:
		var haze := _environment.fog_light_color
		var amount := _environment.fog_density if _environment.fog_enabled else 0.0
		RenderingServer.global_shader_parameter_set(
			SPRITE_FOG_PARAMETER, Vector4(haze.r, haze.g, haze.b, amount))


func _apply_light(
	light: DirectionalLight3D, rotation: Vector3, temperature: Color, energy: float
) -> void:
	light.rotation_degrees = rotation
	light.light_color = temperature
	light.light_energy = energy
