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
	# The cycle starts at night, the warp holding sunrise back to about 28 s
	var start_color := world_light.light_color
	var start_rotation := world_light.rotation_degrees
	var start_ambient := world_environment.environment.ambient_light_color
	var start_fog := world_environment.environment.fog_light_color
	var start_sun_height := _sky_sun_height()
	var sky_viewport := main.get_node_or_null(^"UI/Menus/MainMenu/Sky/SkyViewport") as SubViewport
	var can_render_sky := DisplayServer.get_name() != "headless" and sky_viewport != null
	_expect(ProjectSettings.has_setting("shader_globals/dungeon_sky_sun_height")
		and ProjectSettings.has_setting("shader_globals/dungeon_sky_sun_direction")
		and ProjectSettings.has_setting("shader_globals/dungeon_sky_sun_light")
		and ProjectSettings.has_setting("shader_globals/dungeon_sky_ambient"),
		"the sky backdrop receives the shared phase, key light and ambient tint")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(GameManager.is_state(GameManager.State.MAIN_MENU) and cycle.elapsed > 0.0,
		"title screen advances the day/night clock during MAIN_MENU")
	cycle.set_process(false)
	var title_early_sky: Image = null
	if can_render_sky:
		await RenderingServer.frame_post_draw
		title_early_sky = sky_viewport.get_texture().get_image()
	_expect(start_sun_height < 0.0, "the title opens at night")
	cycle._process(fposmod(30.0 - cycle.elapsed, CYCLE_SCRIPT.CYCLE_SECONDS))
	_expect(is_equal_approx(cycle.elapsed, 30.0) and not world_light.light_color.is_equal_approx(start_color),
		"title screen updates lighting as the clock advances")
	# 30 s is just past sunrise, so the haze carries the twilight tint
	var morning_fog := world_environment.environment.fog_light_color
	if can_render_sky:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var title_morning_sky := sky_viewport.get_texture().get_image()
		_expect(title_early_sky != null and title_morning_sky != null
			and title_early_sky.get_data() != title_morning_sky.get_data(),
			"title screen sky viewport redraws as the cycle advances")
	_expect(GameManager.change_state(GameManager.State.EXPLORATION), "run enters exploration")
	_expect(is_equal_approx(cycle.elapsed, 30.0), "exploration continues from the title screen phase")
	var exploration_start := cycle.elapsed
	cycle.set_process(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(cycle.elapsed > exploration_start, "clock advances during normal gameplay")
	cycle.set_process(false)
	_check_fog_range(main)

	cycle._process(fposmod(60.0 - cycle.elapsed, CYCLE_SCRIPT.CYCLE_SECONDS))
	var noon_color := world_light.light_color
	var noon_energy := world_light.light_energy
	var noon_fog := world_environment.environment.fog_light_color
	_expect(noon_color != start_color and world_light.rotation_degrees != start_rotation,
		"noon moves the sun and changes color temperature")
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
		and world_environment.environment.ambient_light_color != start_ambient,
		"both branches share the changing ambient light")
	var night_fog := world_environment.environment.fog_light_color
	_expect(morning_fog.r > morning_fog.b and night_fog.b > night_fog.r
		and not night_fog.is_equal_approx(noon_fog)
		and combat_environment.environment.fog_light_color.is_equal_approx(night_fog),
		"fog shifts from warm twilight to cool night in both branches")
	_expect(ProjectSettings.has_setting("shader_globals/dungeon_fog_color")
		and ProjectSettings.has_setting("shader_globals/dungeon_fog_range"),
		"projected actors and spatial materials share fog parameters")
	_expect(is_equal_approx(_sky_sun_height(), -1.0), "midnight sets the backdrop to its star field")
	_check_sky_light(world_light, world_environment.environment)
	var tint := night_fog.srgb_to_linear()
	var night_haze: Variant = CYCLE_SCRIPT.applied_shader_global(CYCLE_SCRIPT.FOG_COLOR_PARAMETER)
	_expect(night_haze is Vector4 and night_haze.is_equal_approx(
		Vector4(tint.r, tint.g, tint.b, cycle.far_fog_opacity)),
		"projected actors and spatial materials receive the same fog tint and strength")
	var pre_pause_energy := world_light.light_energy
	var pre_pause_ambient_energy := world_environment.environment.ambient_light_energy
	_expect(GameManager.request_pause(), "combat pauses")
	cycle._process(30.0)
	_expect(is_equal_approx(cycle.elapsed, 180.0), "pause holds the clock still")
	_expect(world_light.light_energy > 0.0 and is_equal_approx(world_light.light_energy, pre_pause_energy)
		and world_light.light_color.is_equal_approx(night_color)
		and is_equal_approx(combat_light.light_energy, pre_pause_energy)
		and combat_light.light_color.is_equal_approx(night_color)
		and is_equal_approx(world_environment.environment.ambient_light_energy, pre_pause_ambient_energy)
		and world_environment.environment.fog_light_color.is_equal_approx(night_fog)
		and is_equal_approx(_sky_sun_height(), -1.0),
		"pause keeps directional lighting, environment fog, and sky shader globals active")
	_check_sky_light(world_light, world_environment.environment)
	_expect(GameManager.resume_from_pause(), "combat resumes")
	cycle._process(60.0)
	_expect(is_zero_approx(cycle.elapsed) and world_light.light_color.is_equal_approx(start_color)
		and world_light.rotation_degrees.is_equal_approx(start_rotation),
		"240 seconds wraps back to the starting light")
	_expect(world_environment.environment.fog_light_color.is_equal_approx(start_fog),
		"fog color wraps back with the starting light")
	_expect(is_equal_approx(_sky_sun_height(), start_sun_height), "wrapping the cycle returns the sky to its start")
	cycle.elapsed = CYCLE_SCRIPT.CYCLE_SECONDS - 0.1
	cycle._apply_lighting()
	var before_wrap := world_light.light_color
	cycle.elapsed = 0.0
	cycle._apply_lighting()
	var after_wrap := world_light.light_color
	_expect(absf(after_wrap.r - before_wrap.r) < 0.01 and absf(after_wrap.g - before_wrap.g) < 0.01
		and absf(after_wrap.b - before_wrap.b) < 0.01,
		"the sun color carries across the wrap without a jump")
	GameManager.change_state(GameManager.State.EXPLORATION)
	_check_in_place_combat(main, cycle)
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
	_expect(is_zero_approx(cycle.elapsed) and not cycle.preview_enabled
		and world_light.light_color.is_equal_approx(start_color)
		and is_equal_approx(_sky_sun_height(), start_sun_height),
		"returning to title resets the clock, preview, and night sky")
	cycle.set_process(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(cycle.elapsed > 0.0, "returning to title resumes animating the sky from its start")
	main.queue_free()
	await get_tree().process_frame
	_expect(is_zero_approx(_sky_sun_height()), "freeing the run resets the backdrop sun height")
	_expect(CYCLE_SCRIPT.applied_shader_global(CYCLE_SCRIPT.FOG_COLOR_PARAMETER)
		== Vector4.ZERO, "freeing the current run clears the shared fog")

	print("day/night contract: %d failures" % failures)
	get_tree().quit(1 if failures else 0)


func _check_in_place_combat(main: Node, cycle: DayNightCycle) -> void:
	var grid := Pathfinder.get_grid()
	var torch_count := ShaderLighting.get_torch_count()
	var environment := cycle.world_environment.environment
	var hero := main.get_node(^"World/Characters/Hero") as ExplorationCharacter
	var combat := main.get_node(^"Combat")
	var payload := EncounterData.with_cells(EncounterData.slime_default().to_dict(),
		[hero.cell], [hero.cell + Vector2i.RIGHT])
	EventBus.encounter_started.emit(payload)
	_expect(combat.in_place and cycle.world_light.is_visible_in_tree()
		and not cycle.combat_light.is_visible_in_tree(),
		"only the dungeon sun contributes to an in-place fight")
	_expect(cycle.world_environment.environment == environment
		and cycle.combat_environment.environment == null
		and cycle.world_light.get_world_3d().environment == environment,
		"the world retains its active environment through an in-place fight")
	_expect(ShaderLighting.active_grid() == grid and torch_count > 0
		and ShaderLighting.get_torch_count() == torch_count,
		"in-place fighters use the same dungeon grid and torches as exploration")
	_expect(GameManager.request_pause() and cycle.combat_environment.environment == null
		and not cycle.combat_light.is_visible_in_tree(), "pause preserves the in-place lighting")
	_expect(GameManager.resume_from_pause(), "the in-place fight resumes")
	combat._finish(true)
	_expect(cycle.combat_light.visible and cycle.combat_environment.environment == environment,
		"leaving in-place combat restores the shared arena environment and sun")


func _sky_sun_height() -> float:
	return float(CYCLE_SCRIPT.applied_shader_global(CYCLE_SCRIPT.SKY_SUN_HEIGHT_PARAMETER))


func _check_sky_light(light: DirectionalLight3D, environment: Environment) -> void:
	var direction: Vector3 = CYCLE_SCRIPT.applied_shader_global(
		CYCLE_SCRIPT.SKY_SUN_DIRECTION_PARAMETER)
	var key: Vector4 = CYCLE_SCRIPT.applied_shader_global(CYCLE_SCRIPT.SKY_SUN_LIGHT_PARAMETER)
	var ambient: Vector3 = CYCLE_SCRIPT.applied_shader_global(CYCLE_SCRIPT.SKY_AMBIENT_PARAMETER)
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
