extends Node

const MAIN_SCENE := preload("res://common/scenes/main.tscn")
const CYCLE_SCRIPT := preload("res://common/scripts/day_night_cycle.gd")

var failures := 0


func _ready() -> void:
	await get_tree().process_frame
	GameManager.next_dungeon_seed = 11
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var cycle := main.get_node(^"DayNightCycle") as CYCLE_SCRIPT
	var world_light := main.get_node(^"World/SunLight") as DirectionalLight3D
	var combat_light := main.get_node(^"Combat/SunLight") as DirectionalLight3D
	var world_environment := main.get_node(^"World/WorldLighting") as WorldEnvironment
	var combat_environment := main.get_node(^"Combat/CombatLighting") as WorldEnvironment
	var dawn_color := world_light.light_color
	var dawn_rotation := world_light.rotation_degrees
	var dawn_ambient := world_environment.environment.ambient_light_color
	var dawn_fog := world_environment.environment.fog_light_color
	await get_tree().process_frame
	_expect(is_zero_approx(cycle.elapsed), "title screen holds the dawn phase")
	_expect(GameManager.change_state(GameManager.State.EXPLORATION), "run enters exploration")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(cycle.elapsed > 0.0, "clock advances during normal gameplay")
	cycle.set_process(false)

	cycle._process(45.0 - cycle.elapsed)
	var noon_color := world_light.light_color
	var noon_energy := world_light.light_energy
	var noon_fog := world_environment.environment.fog_light_color
	_expect(noon_color != dawn_color and world_light.rotation_degrees != dawn_rotation,
		"noon moves the sun and changes color temperature")
	_expect(GameManager.change_state(GameManager.State.COMBAT), "exploration enters combat")
	_expect(is_equal_approx(cycle.elapsed, 45.0), "combat starts at the same phase")
	cycle._process(90.0)
	var night_color := world_light.light_color
	_expect(night_color.b > night_color.r and world_light.light_energy < noon_energy,
		"night light is cooler and dimmer than midday")
	_expect(world_light.rotation_degrees.is_equal_approx(combat_light.rotation_degrees)
		and world_light.light_color.is_equal_approx(combat_light.light_color),
		"both branches get the same light direction and color")
	_expect(world_environment.environment == combat_environment.environment
		and world_environment.environment.ambient_light_color != dawn_ambient,
		"both branches share the changing ambient light")
	var night_fog := world_environment.environment.fog_light_color
	_expect(dawn_fog.r > dawn_fog.b and night_fog.b > night_fog.r
		and not night_fog.is_equal_approx(noon_fog)
		and combat_environment.environment.fog_light_color.is_equal_approx(night_fog),
		"fog shifts from warm twilight to cool night in both branches")
	var can_read_shader_globals := DisplayServer.get_name() != "headless"
	_expect(ProjectSettings.has_setting("shader_globals/dungeon_sprite_fog"),
		"projected actors declare a shared fog parameter")
	if can_read_shader_globals:
		var night_haze: Variant = RenderingServer.global_shader_parameter_get(CYCLE_SCRIPT.SPRITE_FOG_PARAMETER)
		_expect(night_haze is Vector4 and night_haze.is_equal_approx(
			Vector4(night_fog.r, night_fog.g, night_fog.b, world_environment.environment.fog_density)),
			"projected actors receive the dungeon's fog tint and strength")
	_expect(GameManager.request_pause(), "combat pauses")
	cycle._process(30.0)
	_expect(is_equal_approx(cycle.elapsed, 135.0), "pause holds the clock still")
	_expect(GameManager.resume_from_pause(), "combat resumes")
	cycle._process(45.0)
	_expect(is_zero_approx(cycle.elapsed) and world_light.light_color.is_equal_approx(dawn_color)
		and world_light.rotation_degrees.is_equal_approx(dawn_rotation),
		"180 seconds wraps back to dawn")
	_expect(world_environment.environment.fog_light_color.is_equal_approx(dawn_fog),
		"fog color wraps back with the dawn lighting")
	GameManager.change_state(GameManager.State.EXPLORATION)
	cycle._process(15.0)
	await _press_preview()
	_expect(cycle.preview_enabled and is_equal_approx(cycle.elapsed, 15.0),
		"F6 switches to preview without changing the phase")
	await _press_preview(true)
	_expect(cycle.preview_enabled, "held F6 does not toggle repeatedly")
	cycle._process(2.5)
	_expect(is_equal_approx(cycle.elapsed, 60.0), "preview advances a quarter cycle in 2.5 seconds")
	cycle._process(7.5)
	_expect(is_equal_approx(cycle.elapsed, 15.0), "preview loops in ten seconds")
	await _release_preview()
	await _press_preview()
	_expect(not cycle.preview_enabled and is_equal_approx(cycle.elapsed, 15.0),
		"F6 restores normal speed without changing the phase")
	cycle._process(3.0)
	_expect(is_equal_approx(cycle.elapsed, 18.0), "normal speed advances in real seconds")
	await _release_preview()
	await _press_preview()
	GameManager.change_state(GameManager.State.MAIN_MENU)
	_expect(is_zero_approx(cycle.elapsed) and not cycle.preview_enabled,
		"returning to title resets the clock and preview")
	main.queue_free()
	await get_tree().process_frame
	if can_read_shader_globals:
		_expect(RenderingServer.global_shader_parameter_get(CYCLE_SCRIPT.SPRITE_FOG_PARAMETER)
			== Vector4.ZERO, "freeing the current run clears the shared sprite fog")

	print("day/night contract: %d failures" % failures)
	get_tree().quit(1 if failures else 0)


func _press_preview(echo := false) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F6
	key.pressed = true
	key.echo = echo
	Input.parse_input_event(key)
	await get_tree().process_frame


func _release_preview() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F6
	Input.parse_input_event(key)
	await get_tree().process_frame


func _expect(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		printerr("  FAIL: %s" % description)
