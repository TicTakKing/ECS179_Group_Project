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
	var can_read_shader_globals := DisplayServer.get_name() != "headless"
	_expect(ProjectSettings.has_setting("shader_globals/dungeon_sky_sun_height")
		and ProjectSettings.has_setting("shader_globals/dungeon_sky_sun_direction")
		and ProjectSettings.has_setting("shader_globals/dungeon_sky_sun_light")
		and ProjectSettings.has_setting("shader_globals/dungeon_sky_ambient"),
		"the sky backdrop receives the shared phase, key light and ambient tint")
	await get_tree().process_frame
	_expect(is_zero_approx(cycle.elapsed), "title screen holds the dawn phase")
	_expect(GameManager.change_state(GameManager.State.EXPLORATION), "run enters exploration")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(cycle.elapsed > 0.0, "clock advances during normal gameplay")
	cycle.set_process(false)
	_check_fog_range(main)

	cycle._process(60.0 - cycle.elapsed)
	var noon_color := world_light.light_color
	var noon_energy := world_light.light_energy
	var noon_fog := world_environment.environment.fog_light_color
	_expect(noon_color != dawn_color and world_light.rotation_degrees != dawn_rotation,
		"noon moves the sun and changes color temperature")
	if can_read_shader_globals:
		_expect(is_equal_approx(_sky_sun_height(), 1.0), "noon sets the backdrop to full daylight")
		_check_sky_light(world_light, world_environment.environment)
	_expect(GameManager.change_state(GameManager.State.COMBAT), "exploration enters combat")
	_expect(is_equal_approx(cycle.elapsed, 60.0), "combat starts at the same phase")
	cycle._process(120.0)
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
	_expect(ProjectSettings.has_setting("shader_globals/dungeon_fog_color")
		and ProjectSettings.has_setting("shader_globals/dungeon_fog_range"),
		"projected actors and spatial materials share fog parameters")
	if can_read_shader_globals:
		_expect(is_equal_approx(_sky_sun_height(), -1.0), "midnight sets the backdrop to its star field")
		_check_sky_light(world_light, world_environment.environment)
		var tint := night_fog.srgb_to_linear()
		var night_haze: Variant = RenderingServer.global_shader_parameter_get(CYCLE_SCRIPT.FOG_COLOR_PARAMETER)
		_expect(night_haze is Vector4 and night_haze.is_equal_approx(
			Vector4(tint.r, tint.g, tint.b, cycle.far_fog_opacity)),
			"projected actors and spatial materials receive the same fog tint and strength")
	_expect(GameManager.request_pause(), "combat pauses")
	cycle._process(30.0)
	_expect(is_equal_approx(cycle.elapsed, 180.0), "pause holds the clock still")
	_expect(GameManager.resume_from_pause(), "combat resumes")
	cycle._process(60.0)
	_expect(is_zero_approx(cycle.elapsed) and world_light.light_color.is_equal_approx(dawn_color)
		and world_light.rotation_degrees.is_equal_approx(dawn_rotation),
		"240 seconds wraps back to dawn")
	_expect(world_environment.environment.fog_light_color.is_equal_approx(dawn_fog),
		"fog color wraps back with the dawn lighting")
	if can_read_shader_globals:
		_expect(is_zero_approx(_sky_sun_height()), "wrapping the cycle returns the sky to the dawn gradient")
	GameManager.change_state(GameManager.State.EXPLORATION)
	cycle._process(15.0)
	await _press_preview()
	_expect(cycle.preview_enabled and is_equal_approx(cycle.elapsed, 15.0),
		"F6 switches to preview without changing the phase")
	await _press_preview(true)
	_expect(cycle.preview_enabled, "held F6 does not toggle repeatedly")
	cycle._process(2.5)
	_expect(is_equal_approx(cycle.elapsed, 75.0), "preview advances a quarter cycle in 2.5 seconds")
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
		_expect(is_zero_approx(_sky_sun_height()), "freeing the run resets the backdrop sun height")
		_expect(RenderingServer.global_shader_parameter_get(CYCLE_SCRIPT.FOG_COLOR_PARAMETER)
			== Vector4.ZERO, "freeing the current run clears the shared fog")

	print("day/night contract: %d failures" % failures)
	get_tree().quit(1 if failures else 0)


func _sky_sun_height() -> float:
	return float(RenderingServer.global_shader_parameter_get(CYCLE_SCRIPT.SKY_SUN_HEIGHT_PARAMETER))


func _check_sky_light(light: DirectionalLight3D, environment: Environment) -> void:
	var direction: Vector3 = RenderingServer.global_shader_parameter_get(
		CYCLE_SCRIPT.SKY_SUN_DIRECTION_PARAMETER)
	var key: Vector4 = RenderingServer.global_shader_parameter_get(CYCLE_SCRIPT.SKY_SUN_LIGHT_PARAMETER)
	var ambient: Vector3 = RenderingServer.global_shader_parameter_get(CYCLE_SCRIPT.SKY_AMBIENT_PARAMETER)
	var linear_key := light.light_color.srgb_to_linear()
	var linear_ambient := environment.ambient_light_color.srgb_to_linear()
	_expect(direction.is_equal_approx(light.global_basis.z.normalized()),
		"the sky glow points toward the same directional light source")
	_expect(key.is_equal_approx(Vector4(linear_key.r, linear_key.g, linear_key.b, light.light_energy))
		and ambient.is_equal_approx(Vector3(linear_ambient.r, linear_ambient.g, linear_ambient.b)),
		"the backdrop uses the same key and ambient colors as the dungeon")


func _check_fog_range(main: Node) -> void:
	var rig := main.get_node(^"World/CameraRig") as CameraRig
	var camera := rig.get_node(^"Camera3D") as Camera3D
	var initial_zoom := rig.zoom
	var initial_yaw := rig.yaw_steps
	rig.zoom = 1.0
	var normal := CYCLE_SCRIPT.visible_floor_fog_range(camera)
	rig.zoom = 0.5
	var wide := CYCLE_SCRIPT.visible_floor_fog_range(camera)
	_expect(wide.x < normal.x and wide.y > normal.y,
		"zooming out spreads the fog ramp across the newly visible floor")
	for yaw in CameraRig.YAW_STEPS:
		rig.yaw_steps = yaw
		var after_yaw := CYCLE_SCRIPT.visible_floor_fog_range(camera)
		_expect(after_yaw.is_equal_approx(wide),
			"rotating to yaw %d keeps the same front-to-back fog span" % yaw)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 400)
	add_child(viewport)
	var aspect_camera := Camera3D.new()
	aspect_camera.keep_aspect = Camera3D.KEEP_WIDTH
	aspect_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	aspect_camera.size = camera.size
	viewport.add_child(aspect_camera)
	aspect_camera.global_transform = camera.global_transform
	var short_view := CYCLE_SCRIPT.visible_floor_fog_range(aspect_camera)
	viewport.size = Vector2i(800, 800)
	var tall_view := CYCLE_SCRIPT.visible_floor_fog_range(aspect_camera)
	_expect(tall_view.x < short_view.x and tall_view.y > short_view.y,
		"a taller viewport expands the visible ground depth span")
	viewport.queue_free()
	rig.zoom = initial_zoom
	rig.yaw_steps = initial_yaw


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
