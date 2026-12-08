## Checks the world lighting contract (#103):
## 1) `tile.gdshader`, `iso_mesh.gdshader`, and `billboard_sprite.gdshader` compile cleanly,
##    expose `shape`, `gain`, `torch_count`, `march_quality`, `occluder_tex`, and `grid_rect`,
##    and do not declare `specular_disabled`.
## 2) `GridModel.build_occluder_image()` produces an `Image.FORMAT_R8` image of `rect.size`
##    (`255` on `WALL`, `0` on `FLOOR`/`VOID`, and 1x1 `0` when empty).
## 3) `ShaderLighting` generates up to `MAX_AUTO_TORCHES` (60) spatially distributed torches
##    across dungeons and perimeter braziers on open battlefields, packs up to `MAX_TORCHES`
##    (64) into `ShaderMaterial` uniforms, and propagates `march_quality` changes.
## 4) `world.tscn` and `combat.tscn` `GridRenderer` / `Billboard` materials receive valid
##    `occluder_tex` and torch uniforms, and combat does not overwrite `world` GridRenderer's
##    own occluder.
## 5) When running windowed (non-headless), renders SubViewport frames verifying `NORMAL` and
##    `LIGHT_COLOR` shading, multi-light diffuse clamping, and R8 wall-raymarch occlusion
##    (`march_quality > 0` vs `march_quality == 0`).
##
## Run from the project root:
##     godot --headless --path . common/tests/lighting_contract.tscn
## Or windowed for rendered frame checks:
##     godot --path . common/tests/lighting_contract.tscn
extends Node

const SHADER_PATHS: Array[String] = [
	"res://common/shaders/tile.gdshader",
	"res://common/shaders/iso_mesh.gdshader",
	"res://common/shaders/billboard_sprite.gdshader",
]
const REQUIRED_UNIFORMS: Array[String] = [
	"shape",
	"gain",
	"torch_count",
	"march_quality",
	"occluder_tex",
	"grid_rect",
]
const WORLD_SCENE := preload("res://levels/world.tscn")
const COMBAT_SCENE := preload("res://combat/combat.tscn")
const CYCLE_SCRIPT := preload("res://common/scripts/day_night_cycle.gd")

var _failures: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_check_shaders()
	_check_occluder_image()
	_check_shader_lighting_api()
	await _check_scene_wiring()

	if DisplayServer.get_name() == "headless":
		print("-- rendered lighting checks: SKIPPED (headless display cannot draw into a viewport)")
	else:
		await _check_rendered_lighting()

	if _failures == 0:
		print("lighting contract: all checks passed")
	else:
		printerr("lighting contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _check_shaders() -> void:
	print("-- shader compilation, uniforms, and render_mode")
	for path: String in SHADER_PATHS:
		var shader := load(path) as Shader
		_expect(shader != null, "%s loads as Shader" % path)
		if shader == null:
			continue
		var code := shader.code
		_expect(
			not code.contains("specular_disabled"),
			"%s does not declare specular_disabled" % path
		)
		var uniform_names: Array[String] = []
		for info: Dictionary in shader.get_shader_uniform_list():
			uniform_names.append(String(info.get("name", "")))
		for wanted: String in REQUIRED_UNIFORMS:
			_expect(
				uniform_names.has(wanted),
				"%s exposes uniform %s" % [path, wanted]
			)


func _check_occluder_image() -> void:
	print("-- GridModel.build_occluder_image()")
	var empty := GridModel.new(Rect2i(), TileType.Id.VOID)
	var empty_img := empty.build_occluder_image()
	_expect(
		empty_img.get_format() == Image.FORMAT_R8 and empty_img.get_size() == Vector2i(1, 1),
		"empty grid builds a 1x1 FORMAT_R8 occluder image"
	)
	_expect(
		empty_img.get_pixel(0, 0).r < 0.01,
		"empty grid occluder pixel is 0"
	)

	var grid := GridModel.new(Rect2i(-2, -1, 4, 3), TileType.Id.FLOOR)
	grid.set_terrain(Vector2i(-1, 0), TileType.Id.WALL)
	grid.set_terrain(Vector2i(1, 1), TileType.Id.VOID)
	var img := grid.build_occluder_image()
	_expect(
		img.get_format() == Image.FORMAT_R8 and img.get_size() == Vector2i(4, 3),
		"non-empty grid builds FORMAT_R8 image matching rect.size (%s)" % img.get_size()
	)
	_expect(
		roundi(img.get_pixel(1, 1).r * 255.0) == 255,
		"WALL cell (-1, 0) maps to 255 at pixel (1, 1)"
	)
	_expect(
		roundi(img.get_pixel(0, 0).r * 255.0) == 0,
		"FLOOR cell (-2, -1) maps to 0 at pixel (0, 0)"
	)
	_expect(
		roundi(img.get_pixel(3, 2).r * 255.0) == 0,
		"VOID cell (1, 1) maps to 0 at pixel (3, 2)"
	)


func _check_shader_lighting_api() -> void:
	print("-- ShaderLighting API, torch bounds, and march_quality updates")
	var saved_grid := ShaderLighting.active_grid()
	var saved_quality := ShaderLighting.get_march_quality()
	var saved_fog_boost := ShaderLighting.get_fog_torch_boost()

	_expect(
		ShaderLighting.MAX_TORCHES == 64 and ShaderLighting.MAX_AUTO_TORCHES == 60,
		"ShaderLighting supports 64 total torches and 60 auto torches"
	)

	var layout := TileController.placeholder_layout()
	var torches := ShaderLighting.default_torches_for(layout)
	var count := int(torches.get("count", -1))
	_expect(
		count > 0 and count <= ShaderLighting.MAX_AUTO_TORCHES and _lights_every_wall(layout, torches),
		"placeholder_layout generates %d torches (1..%d) that light every wall"
		% [count, ShaderLighting.MAX_AUTO_TORCHES]
	)
	_expect(
		is_equal_approx(torches["color_energy"][0].w, ShaderLighting.DEFAULT_TORCH_ENERGY)
		and ShaderLighting.DEFAULT_TORCH_ENERGY >= 2.0
		and ShaderLighting.DEFAULT_TORCH_RADIUS >= 8.0,
		"dungeon wall torches use strong radius (%.1f) and energy (%.2f)"
		% [ShaderLighting.DEFAULT_TORCH_RADIUS, ShaderLighting.DEFAULT_TORCH_ENERGY]
	)

	var dungeon_grid := _build_test_dungeon_grid(44, 44)
	var dungeon_torches := ShaderLighting.default_torches_for(dungeon_grid)
	var dungeon_count := int(dungeon_torches.get("count", -1))
	_expect(
		dungeon_count > 0 and dungeon_count <= ShaderLighting.MAX_AUTO_TORCHES
		and _lights_every_wall(dungeon_grid, dungeon_torches),
		"44x44 dungeon generates %d torches (1..%d) that light every wall"
		% [dungeon_count, ShaderLighting.MAX_AUTO_TORCHES]
	)
	var dungeon_pos: Array[Vector4] = dungeon_torches["pos_radius"]
	var min_pair_dist: float = INF
	var quad_hits := [false, false, false, false]
	for i: int in dungeon_count:
		var p := dungeon_pos[i]
		var q_idx := (1 if p.x >= 22.0 else 0) + (2 if p.z >= 22.0 else 0)
		quad_hits[q_idx] = true
		for j: int in range(i + 1, dungeon_count):
			var q := dungeon_pos[j]
			var d := Vector2(p.x - q.x, p.z - q.z).length()
			min_pair_dist = minf(min_pair_dist, d)
	_expect(
		min_pair_dist >= ShaderLighting.MIN_TORCH_SPACING - 0.01,
		"dungeon torches respect MIN_TORCH_SPACING (min=%.2f >= %.2f)"
		% [min_pair_dist, ShaderLighting.MIN_TORCH_SPACING]
	)
	_expect(
		quad_hits[0] and quad_hits[1] and quad_hits[2] and quad_hits[3],
		"dungeon torches distribute across all 4 quadrants"
	)
	var dungeon_batch := TorchFixture.build_batch(dungeon_torches)
	_expect(
		dungeon_batch != null and dungeon_batch.get_surface_count() == 1,
		"60-torch dungeon fixture batch merges into 1 surface"
	)

	var combat_board := Battlefield.board_for([Vector2i(0, 0), Vector2i(0, 3)] as Array[Vector2i])
	var combat_torches := ShaderLighting.default_torches_for(combat_board)
	var combat_count := int(combat_torches.get("count", -1))
	_expect(
		combat_count > 0 and combat_count <= ShaderLighting.MAX_TORCHES,
		"open combat board generates %d torches (1..%d)" % [combat_count, ShaderLighting.MAX_TORCHES]
	)
	_expect(
		is_equal_approx(combat_torches["color_energy"][0].w, ShaderLighting.DEFAULT_COMBAT_ENERGY)
		and ShaderLighting.DEFAULT_COMBAT_ENERGY >= 1.8
		and ShaderLighting.DEFAULT_COMBAT_RADIUS >= 12.0,
		"open combat board braziers use strong radius (%.1f) and energy (%.2f)"
		% [ShaderLighting.DEFAULT_COMBAT_RADIUS, ShaderLighting.DEFAULT_COMBAT_ENERGY]
	)

	ShaderLighting.set_grid(layout)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://common/shaders/tile.gdshader")
	ShaderLighting.apply_to(mat)

	_expect(
		int(mat.get_shader_parameter(&"torch_count")) == ShaderLighting.get_torch_count(),
		"apply_to pushes torch_count onto ShaderMaterial"
	)
	_expect(
		mat.get_shader_parameter(&"occluder_tex") is Texture2D,
		"apply_to pushes occluder_tex onto ShaderMaterial"
	)
	var expected_rect := Vector4(
		float(layout.rect.position.x) * IsoMetrics.CELL,
		float(layout.rect.position.y) * IsoMetrics.CELL,
		float(layout.rect.size.x) * IsoMetrics.CELL,
		float(layout.rect.size.y) * IsoMetrics.CELL
	)
	_expect(
		(mat.get_shader_parameter(&"grid_rect") as Vector4).is_equal_approx(expected_rect),
		"apply_to pushes grid_rect matching layout.rect"
	)

	# Untyped [Vector4(...)] array literals must convert safely in apply_uniforms and set_torches.
	ShaderLighting.apply_uniforms(
		mat,
		null,
		layout.rect,
		{
			"count": 1,
			"pos_radius": [Vector4(2.5, 0.8, 2.5, 5.0)],
			"color_energy": [Vector4(1.0, 0.5, 0.2, 0.9)],
		},
		1,
		0.4
	)
	_expect(
		int(mat.get_shader_parameter(&"torch_count")) == 1
		and int(mat.get_shader_parameter(&"march_quality")) == 1
		and is_equal_approx(float(mat.get_shader_parameter(&"fog_torch_boost")), 0.4),
		"apply_uniforms accepts untyped [Vector4(...)] literals and applies quality/fog_torch_boost"
	)

	var notified := [0]
	var cb := func() -> void:
		notified[0] += 1
		ShaderLighting.apply_to(mat)
	ShaderLighting.subscribe(cb)
	ShaderLighting.set_march_quality(1)
	_expect(
		notified[0] == 1 and int(mat.get_shader_parameter(&"march_quality")) == 1,
		"set_march_quality notifies subscriber and updates ShaderMaterial"
	)
	ShaderLighting.set_fog_torch_boost(0.55)
	_expect(
		notified[0] == 2 and is_equal_approx(float(mat.get_shader_parameter(&"fog_torch_boost")), 0.55),
		"set_fog_torch_boost notifies subscriber and updates ShaderMaterial"
	)

	# set_torches + clear_custom_torches + clearing on set_grid switch.
	var default_count := ShaderLighting.get_torch_count()
	ShaderLighting.set_torches([Vector4(1.0, 1.0, 1.0, 4.0)], [Vector4(1.0, 0.2, 0.1, 1.0)])
	_expect(
		ShaderLighting.has_custom_torches() and ShaderLighting.get_torch_count() == 1
		and int(mat.get_shader_parameter(&"torch_count")) == 1,
		"set_torches overrides active torch list and notifies subscribers"
	)
	ShaderLighting.clear_custom_torches()
	_expect(
		not ShaderLighting.has_custom_torches() and ShaderLighting.get_torch_count() == default_count,
		"clear_custom_torches restores default torches for active grid"
	)
	ShaderLighting.set_torches([Vector4(1.0, 1.0, 1.0, 4.0)], [Vector4(1.0, 0.2, 0.1, 1.0)])
	ShaderLighting.set_grid(combat_board)
	_expect(
		not ShaderLighting.has_custom_torches()
		and ShaderLighting.get_torch_count() == combat_count,
		"switching active grid via set_grid clears custom torches for the new grid"
	)

	var over_pos: Array[Vector4] = []
	var over_col: Array[Vector4] = []
	for i: int in ShaderLighting.MAX_TORCHES + 4:
		over_pos.append(Vector4(float(i), 0.85, 1.0, 8.0))
		over_col.append(Vector4(1.0, 0.5, 0.2, 2.0))
	ShaderLighting.set_torches(over_pos, over_col)
	ShaderLighting.apply_to(mat)
	var packed_pos: Array = mat.get_shader_parameter(&"torch_pos_radius")
	var packed_col: Array = mat.get_shader_parameter(&"torch_color_energy")
	_expect(
		ShaderLighting.get_torch_count() == ShaderLighting.MAX_TORCHES
		and int(mat.get_shader_parameter(&"torch_count")) == ShaderLighting.MAX_TORCHES
		and packed_pos.size() == ShaderLighting.MAX_TORCHES
		and packed_col.size() == ShaderLighting.MAX_TORCHES,
		"set_torches and apply_to pack and clamp %d lights to MAX_TORCHES (%d)"
		% [over_pos.size(), ShaderLighting.MAX_TORCHES]
	)

	ShaderLighting.unsubscribe(cb)
	ShaderLighting.set_march_quality(saved_quality)
	ShaderLighting.set_fog_torch_boost(saved_fog_boost)
	ShaderLighting.set_grid(saved_grid)


func _build_test_dungeon_grid(width: int, height: int) -> GridModel:
	var grid := GridModel.new(Rect2i(0, 0, width, height), TileType.Id.WALL)
	# 4x4 grid of rooms connected by corridors, modeling a 40x40-48x48 WFC dungeon.
	for ry: int in 4:
		for rx: int in 4:
			var room := Rect2i(2 + rx * 10, 2 + ry * 10, 7, 7)
			grid.fill_rect(room, TileType.Id.FLOOR)
			if rx < 3:
				grid.fill_rect(Rect2i(room.end.x, room.position.y + 3, 3, 2), TileType.Id.FLOOR)
			if ry < 3:
				grid.fill_rect(Rect2i(room.position.x + 3, room.end.y, 2, 3), TileType.Id.FLOOR)
	return grid


## Whether every floor cell beside a wall has a torch within MIN_TORCH_SPACING of its wall mount
## Stops being guaranteed once placement runs into MAX_AUTO_TORCHES, so a capped set passes
func _lights_every_wall(grid: GridModel, torches: Dictionary) -> bool:
	var count := int(torches.get("count", 0))
	if count >= ShaderLighting.MAX_AUTO_TORCHES:
		return true
	var positions: Array[Vector4] = torches["pos_radius"]
	# Mounts sit a quarter cell from the floor cell's center
	var reach := ShaderLighting.MIN_TORCH_SPACING + IsoMetrics.CELL * 0.25
	for y: int in range(grid.rect.position.y, grid.rect.end.y):
		for x: int in range(grid.rect.position.x, grid.rect.end.x):
			var cell := Vector2i(x, y)
			if grid.terrain_at(cell) != TileType.Id.FLOOR:
				continue
			var beside_wall := false
			for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				beside_wall = beside_wall or grid.terrain_at(cell + dir) == TileType.Id.WALL
			if not beside_wall:
				continue
			var center := IsoMetrics.cell_to_world(cell)
			var lit := false
			for i: int in count:
				var torch := positions[i]
				if Vector2(torch.x - center.x, torch.z - center.z).length() < reach:
					lit = true
					break
			if not lit:
				return false
	return true


func _check_scene_wiring() -> void:
	print("-- world.tscn and combat.tscn material wiring and isolation")
	var saved_grid := Pathfinder.get_grid()

	var world := WORLD_SCENE.instantiate()
	add_child(world)
	await get_tree().process_frame
	var environment := (world.get_node(^"WorldLighting") as WorldEnvironment).environment
	_expect(
		environment.fog_enabled and is_zero_approx(environment.fog_density),
		"the environment enables shader fog without adding distance-based fog"
	)
	var hero := world.get_node(^"Characters/Hero") as ExplorationCharacter
	var hero_shadow := hero.get_node_or_null(^"ActorShadow") as ActorShadow
	var visuals := preload("res://entities/visuals/hero_visuals.tscn").instantiate()
	add_child(visuals)
	var combat_anchor := visuals.get_node(^"IsoSprite3D") as IsoSprite3D
	var combat_shadow := combat_anchor.get_node_or_null(^"ActorShadow") as ActorShadow
	_expect(hero_shadow != null and combat_shadow != null, "world Hero and combat artwork mount shadow casters")
	if hero_shadow != null and combat_shadow != null:
		_expect(hero_shadow.mesh != null and hero_shadow.mesh == combat_shadow.mesh,
			"exploration and combat actors share the caster mesh")
		_expect(hero_shadow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			and combat_shadow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
			"both actor meshes render only into the shadow pass")
		_expect(hero_shadow.layers == combat_shadow.layers, "both actor casters use the same render layer")
		var hero_mat := hero_shadow.get_active_material(0) as ShaderMaterial
		var combat_mat := combat_shadow.get_active_material(0) as ShaderMaterial
		_expect(hero_mat != null and hero_mat == combat_mat and hero_mat.shader != null
			and hero_mat.shader.code.contains("IN_SHADOW_PASS")
			and hero_mat.shader.code.contains("iso_clip("),
			"both actor casters share a ShaderMaterial using iso_clip(..., IN_SHADOW_PASS)")
		var bounds := hero_shadow.get_aabb()
		_expect(bounds.position.y >= -0.02 and bounds.end.y > 0.8,
			"caster silhouette stands upright at the actor's feet")
		var delta := Vector3(0.25, 0.0, -0.25)
		var world_start := hero_shadow.global_position
		var combat_start := combat_shadow.global_position
		hero.position += delta
		combat_anchor.position += delta
		_expect(hero_shadow.global_position.is_equal_approx(world_start + delta)
			and combat_shadow.global_position.is_equal_approx(combat_start + delta),
			"casters follow both actors through fractional movements")
		hero.position -= delta
	remove_child(visuals)
	visuals.queue_free()

	var world_renderer := world.get_node(^"GridRenderer") as GridRenderer
	var world_mat := world_renderer.material_override as ShaderMaterial
	var lighting_probe := Billboard.new()
	world.add_child(lighting_probe)
	var probe_mat := lighting_probe.material_override as ShaderMaterial

	_expect(
		world_mat != null and world_mat.get_shader_parameter(&"occluder_tex") is ImageTexture,
		"world GridRenderer material receives ImageTexture occluder_tex"
	)
	var world_tex := world_mat.get_shader_parameter(&"occluder_tex") as ImageTexture
	_expect(
		world_tex != null and Vector2i(world_tex.get_size()) == IsoMetrics.VIEW_TILES,
		"world occluder_tex size matches VIEW_TILES (%s)" % [world_tex.get_size() if world_tex != null else Vector2.ZERO]
	)
	_expect(
		int(world_mat.get_shader_parameter(&"torch_count")) > 0,
		"world GridRenderer receives non-zero torch_count"
	)
	_check_fixture_batch(world_renderer, world_mat)
	var world_fixtures := world_renderer.get_node(^"TorchFixtures") as MeshInstance3D
	var batch_mesh := world_fixtures.mesh
	world_renderer.rebuild()
	_expect(
		world_renderer.get_node(^"TorchFixtures") == world_fixtures and world_fixtures.mesh == batch_mesh,
		"an unchanged grid rebuild reuses its fixture batch and mesh"
	)
	_expect(
		probe_mat != null and probe_mat.get_shader_parameter(&"occluder_tex") is ImageTexture
		and int(probe_mat.get_shader_parameter(&"torch_count")) > 0,
		"the test Billboard receives active occluder_tex and torches"
	)

	# Instantiate combat alongside world and take a larger board; world's GridRenderer must keep
	# its own occluder_tex size/contents instead of adopting combat's board.
	var host := Node.new()
	var dummy_input := InputController.new()
	dummy_input.name = &"InputController"
	host.add_child(dummy_input)
	var combat := COMBAT_SCENE.instantiate()
	host.add_child(combat)
	add_child(host)
	await get_tree().process_frame

	var world_sun := world.get_node(^"SunLight") as DirectionalLight3D
	var combat_sun := combat.get_node(^"SunLight") as DirectionalLight3D
	_expect(hero_shadow != null and world_sun.shadow_enabled and combat_sun.shadow_enabled
		and (world_sun.light_cull_mask & hero_shadow.layers) != 0
		and (combat_sun.light_cull_mask & hero_shadow.layers) != 0,
		"both scene directional lights cast shadows from the actor layer")

	var battlefield := combat.get_node(^"Battlefield") as Battlefield
	var combat_renderer := combat.get_node(^"GridRenderer") as GridRenderer
	battlefield.take_board([Vector2i(-5, -5), Vector2i(22, 18)] as Array[Vector2i])
	await get_tree().process_frame

	var combat_mat := combat_renderer.material_override as ShaderMaterial
	_check_fixture_batch(combat_renderer, combat_mat)
	var combat_tex := combat_mat.get_shader_parameter(&"occluder_tex") as ImageTexture if combat_mat != null else null
	var world_tex_after := world_mat.get_shader_parameter(&"occluder_tex") as ImageTexture
	_expect(
		combat_tex != null and Vector2i(combat_tex.get_size()) == battlefield.model.rect.size,
		"combat GridRenderer occluder_tex matches combat board size (%s)" % [combat_tex.get_size() if combat_tex != null else Vector2.ZERO]
	)
	_expect(
		world_tex_after != null and Vector2i(world_tex_after.get_size()) == IsoMetrics.VIEW_TILES,
		"world GridRenderer retains its own occluder_tex while combat is active"
	)
	_expect(
		probe_mat.get_shader_parameter(&"occluder_tex") == ShaderLighting.get_occluder_texture(),
		"Billboard tracks active ShaderLighting occluder_tex"
	)

	# Leaving combat restores world grid; test cell_changed occluder update while custom torches
	# are active so clear_custom_torches restores post-edit occluder/torches rather than stale ones.
	remove_child(host)
	host.queue_free()
	await get_tree().process_frame

	var tiles := world.get_node(^"TileController") as TileController
	var probe_cell := Vector2i(2, 2)
	var had_wall := tiles.model.terrain_at(probe_cell) == TileType.Id.WALL
	ShaderLighting.set_grid(tiles.model)
	ShaderLighting.set_torches([Vector4(1.0, 0.85, 1.0, 5.0)], [Vector4(1.0, 0.5, 0.2, 1.0)])
	_expect(not world_fixtures.visible, "temporary custom lights hide authored fixtures")
	tiles.model.set_terrain(probe_cell, TileType.Id.FLOOR if had_wall else TileType.Id.WALL)
	await get_tree().process_frame
	await get_tree().process_frame
	var updated_world_tex := (world_mat.get_shader_parameter(&"occluder_tex") as ImageTexture).get_image()
	_expect(
		roundi(updated_world_tex.get_pixel(probe_cell.x, probe_cell.y).r * 255.0) == (0 if had_wall else 255),
		"GridModel.cell_changed updates active occluder_tex even while custom torches are set"
	)
	ShaderLighting.clear_custom_torches()
	_expect(world_fixtures.visible, "clearing custom lights restores authored fixtures")
	_check_fixture_batch(world_renderer, world_mat)
	var after_clear_tex := (world_mat.get_shader_parameter(&"occluder_tex") as ImageTexture).get_image()
	_expect(
		roundi(after_clear_tex.get_pixel(probe_cell.x, probe_cell.y).r * 255.0) == (0 if had_wall else 255),
		"GridRenderer retains post-edit occluder_tex after clear_custom_torches()"
	)

	remove_child(world)
	world.queue_free()
	await get_tree().process_frame
	if Pathfinder.get_grid() != saved_grid:
		EventBus.grid_ready.emit(saved_grid)
	ShaderLighting.set_grid(saved_grid)


func _check_rendered_lighting() -> void:
	print("-- rendered lighting checks (NORMAL, LIGHT_COLOR, clamping, R8 occlusion, billboard)")
	await _check_normal_and_light_color()
	await _check_multi_light_clamp()
	await _check_torch_wall_occlusion()
	await _check_wall_top_illumination()
	await _check_high_torch_output_and_packing()
	await _check_billboard_lighting()
	await _check_depth_fog()
	await _check_directional_actor_shadow()


func _make_test_viewport(ambient_off: bool = true) -> Dictionary:
	var vp := SubViewport.new()
	vp.size = Vector2i(128, 128)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED

	var world := World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED if ambient_off else Environment.AMBIENT_SOURCE_COLOR
	world.environment = env
	vp.world_3d = world
	add_child(vp)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.size = 4.0
	cam.near = 0.05
	cam.far = 100.0
	cam.position = Vector3(2.0, 10.0, 12.0)
	cam.rotation = Vector3(deg_to_rad(-45.0), 0.0, 0.0)
	vp.add_child(cam)
	return {"vp": vp, "cam": cam}


func _solid_tex(color: Color) -> ImageTexture:
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


func _settle_viewport() -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _check_depth_fog() -> void:
	var rig := _make_test_viewport()
	var vp := rig["vp"] as SubViewport
	var camera := rig["cam"] as Camera3D
	var environment := preload("res://common/scenes/game_environment.tres").duplicate() as Environment
	vp.world_3d.environment = environment
	camera.size = 14.0
	camera.position = camera.basis.z * CameraRig.BOOM_LENGTH

	var material := ShaderMaterial.new()
	material.shader = preload("res://common/shaders/iso_mesh.gdshader")
	material.set_shader_parameter(&"albedo", _solid_tex(Color("#5a5550")))
	var surface := PlaneMesh.new()
	surface.size = Vector2(32.0, 32.0)
	var floor := MeshInstance3D.new()
	floor.mesh = surface
	floor.material_override = material
	vp.add_child(floor)

	var tint := environment.fog_light_color.srgb_to_linear()
	RenderingServer.global_shader_parameter_set(CYCLE_SCRIPT.FOG_COLOR_PARAMETER, Vector4.ZERO)
	RenderingServer.global_shader_parameter_set(
		CYCLE_SCRIPT.FOG_RANGE_PARAMETER, CYCLE_SCRIPT.visible_floor_fog_range(camera))
	await _settle_viewport()
	var clear := vp.get_texture().get_image()
	RenderingServer.global_shader_parameter_set(
		CYCLE_SCRIPT.FOG_COLOR_PARAMETER, Vector4(tint.r, tint.g, tint.b, 0.38))
	await _settle_viewport()
	var foggy := vp.get_texture().get_image()
	var near_delta := _color_difference(clear.get_pixel(64, 96), foggy.get_pixel(64, 96))
	var far_delta := _color_difference(clear.get_pixel(64, 20), foggy.get_pixel(64, 20))
	var left_delta := _color_difference(clear.get_pixel(30, 20), foggy.get_pixel(30, 20))
	var right_delta := _color_difference(clear.get_pixel(98, 20), foggy.get_pixel(98, 20))
	_expect(far_delta > near_delta + 0.05,
		"view-depth fog changes distant floor more than nearby floor (%.3f vs %.3f)" % [far_delta, near_delta])
	_expect(absf(left_delta - far_delta) < 0.03 and absf(right_delta - far_delta) < 0.03,
		"fog amount stays constant across a row at the same depth")
	RenderingServer.global_shader_parameter_set(CYCLE_SCRIPT.FOG_COLOR_PARAMETER, Vector4.ZERO)
	RenderingServer.global_shader_parameter_set(CYCLE_SCRIPT.FOG_RANGE_PARAMETER, Vector2(0.0, 1.0))
	vp.queue_free()
	await get_tree().process_frame


func _color_difference(first: Color, second: Color) -> float:
	return Vector3(first.r, first.g, first.b).distance_to(Vector3(second.r, second.g, second.b))


func _check_directional_actor_shadow() -> void:
	var rig := _make_test_viewport()
	var vp := rig["vp"] as SubViewport
	var camera := rig["cam"] as Camera3D
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4.0, 4.0)
	floor.mesh = plane
	floor.position = Vector3(2.0, 0.0, 2.0)
	var material := ShaderMaterial.new()
	material.shader = preload("res://common/shaders/iso_mesh.gdshader")
	material.set_shader_parameter(&"albedo", _solid_tex(Color.WHITE))
	floor.material_override = material
	vp.add_child(floor)

	var actor := ActorShadow.new()
	actor.position = floor.position
	vp.add_child(actor)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.shadow_normal_bias = 0.2
	vp.add_child(sun)
	var left := IsoMetrics.camera_to_screen(camera.unproject_position(actor.position + Vector3.LEFT * 0.6), vp.size)
	var right := IsoMetrics.camera_to_screen(camera.unproject_position(actor.position + Vector3.RIGHT * 0.6), vp.size)
	sun.look_at_from_position(Vector3(3.0, 3.0, 0.0), Vector3.ZERO)
	await _settle_viewport()
	var first := vp.get_texture().get_image()
	sun.look_at_from_position(Vector3(-3.0, 3.0, 0.0), Vector3.ZERO)
	await _settle_viewport()
	var second := vp.get_texture().get_image()
	_expect(first.get_pixelv(Vector2i(left)).r + 0.05 < second.get_pixelv(Vector2i(left)).r
		and second.get_pixelv(Vector2i(right)).r + 0.05 < first.get_pixelv(Vector2i(right)).r,
		"the actor shadow changes sides when the directional light reverses")
	vp.queue_free()
	await get_tree().process_frame


func _check_normal_and_light_color() -> void:
	var rig := _make_test_viewport()
	var vp := rig["vp"] as SubViewport

	var mat := ShaderMaterial.new()
	mat.shader = load("res://common/shaders/iso_mesh.gdshader")
	mat.set_shader_parameter(&"albedo", _solid_tex(Color.WHITE))
	mat.set_shader_parameter(&"albedo_color", Color.WHITE)
	mat.set_shader_parameter(&"shape", 1.0)
	mat.set_shader_parameter(&"specular_strength", 0.0)

	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mesh := MeshInstance3D.new()
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.position = Vector3(2.0, 0.0, 2.0)
	mesh.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
	vp.add_child(mesh)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.0, 0.0)
	sun.light_energy = 1.0
	sun.shadow_enabled = false
	sun.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
	vp.add_child(sun)

	await _settle_viewport()
	var red_img := vp.get_texture().get_image()
	var red_px := red_img.get_pixel(64, 64)
	_expect(
		red_px.r > 0.7 and red_px.b < 0.05,
		"red DirectionalLight3D illuminates white surface red (%s)" % red_px
	)

	sun.light_color = Color(0.0, 0.0, 1.0)
	await _settle_viewport()
	var blue_px := vp.get_texture().get_image().get_pixel(64, 64)
	_expect(
		blue_px.b > 0.7 and blue_px.r < 0.05,
		"blue DirectionalLight3D illuminates white surface blue (%s)" % blue_px
	)

	sun.light_color = Color.WHITE
	sun.light_energy = 0.75
	sun.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
	await _settle_viewport()
	var straight_px := vp.get_texture().get_image().get_pixel(64, 64)

	sun.rotation = Vector3(deg_to_rad(-20.0), 0.0, 0.0)
	await _settle_viewport()
	var grazing_px := vp.get_texture().get_image().get_pixel(64, 64)
	_expect(
		straight_px.r > grazing_px.r + 0.15,
		"straight-on face (%.3f) renders brighter than grazing face (%.3f)" % [straight_px.r, grazing_px.r]
	)

	vp.queue_free()
	await get_tree().process_frame


func _check_multi_light_clamp() -> void:
	var rig := _make_test_viewport()
	var vp := rig["vp"] as SubViewport

	var mat := ShaderMaterial.new()
	mat.shader = load("res://common/shaders/iso_mesh.gdshader")
	mat.set_shader_parameter(&"albedo", _solid_tex(Color(0.5, 0.5, 0.5)))
	mat.set_shader_parameter(&"albedo_color", Color.WHITE)
	mat.set_shader_parameter(&"shape", 1.0)
	mat.set_shader_parameter(&"specular_strength", 0.0)

	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mesh := MeshInstance3D.new()
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.position = Vector3(2.0, 0.0, 2.0)
	mesh.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
	vp.add_child(mesh)

	var sun_a := DirectionalLight3D.new()
	sun_a.light_color = Color.WHITE
	sun_a.light_energy = 1.0
	sun_a.shadow_enabled = false
	sun_a.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
	vp.add_child(sun_a)

	await _settle_viewport()
	var one_light_px := vp.get_texture().get_image().get_pixel(64, 64)

	var sun_b := DirectionalLight3D.new()
	sun_b.light_color = Color.WHITE
	sun_b.light_energy = 1.0
	sun_b.shadow_enabled = false
	sun_b.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
	vp.add_child(sun_b)

	await _settle_viewport()
	var two_light_px := vp.get_texture().get_image().get_pixel(64, 64)
	_expect(
		two_light_px.r <= one_light_px.r * 1.2 + 0.02 and two_light_px.r < 0.72,
		"overlapping unit lights stay softly clamped instead of doubling (1 light=%.3f, 2 lights=%.3f)"
		% [one_light_px.r, two_light_px.r]
	)

	vp.queue_free()
	await get_tree().process_frame


func _check_fixture_batch(renderer: GridRenderer, mat: ShaderMaterial) -> void:
	var fixtures := renderer.get_node_or_null(^"TorchFixtures") as MeshInstance3D
	_expect(fixtures != null and fixtures.mesh != null and fixtures.mesh.get_surface_count() == 1,
		"GridRenderer uses one batched surface for all torch fixtures")
	if fixtures == null or fixtures.mesh == null:
		return
	var geometry := fixtures.mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = geometry[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = geometry[Mesh.ARRAY_COLOR]
	var normals: PackedVector3Array = geometry[Mesh.ARRAY_NORMAL]
	var lights: Array[Vector4] = mat.get_shader_parameter(&"torch_pos_radius")
	var mounts: Array[Vector2i] = ShaderLighting.default_torches_for(renderer.model)["mount_directions"]
	for i in int(mat.get_shader_parameter(&"torch_count")):
		var light := lights[i]
		var source := Vector3(light.x, light.y, light.z)
		var mount := mounts[i]
		var facing := Vector3.BACK if mount == Vector2i.ZERO else Vector3(mount.x, 0.0, mount.y)
		var front := false
		var rear := false
		var outline := false
		var pixel_steps := true
		for j in positions.size():
			var offset := positions[j] - source
			if colors[j].a <= 0.9 or offset.length() >= 0.3:
				continue
			var depth := offset.dot(facing)
			front = front or (is_equal_approx(depth, TorchFixture.DEPTH * 0.5)
				and normals[j].dot(facing) > 0.99)
			rear = rear or (is_equal_approx(depth, -TorchFixture.DEPTH * 0.5)
				and normals[j].dot(facing) < -0.99)
			outline = outline or absf(normals[j].dot(facing)) < 0.01
			var row := offset.y / TorchFixture.PIXEL
			pixel_steps = pixel_steps and is_equal_approx(row, roundf(row))
		_expect(front and rear and outline and pixel_steps,
			"shader light %d has front, back and stepped outline flame faces at its source" % i)


func _check_torch_wall_occlusion() -> void:
	var rig := _make_test_viewport()
	var vp := rig["vp"] as SubViewport
	var cam := rig["cam"] as Camera3D
	cam.size = 6.0
	cam.position = Vector3(2.5, 10.0, 12.5)

	# 5x5 floor with a single wall at (2, 2); torch at (1, 2) lights left of wall,
	# while floor cell (3, 2) sits directly behind the wall.
	var grid := GridModel.new(Rect2i(0, 0, 5, 5), TileType.Id.FLOOR)
	grid.set_terrain(Vector2i(2, 2), TileType.Id.WALL)
	var mesh_data := GridRenderer.build_mesh(grid)

	var mat := ShaderMaterial.new()
	mat.shader = load("res://common/shaders/tile.gdshader")
	mat.set_shader_parameter(&"atlas", _solid_tex(Color(0.5, 0.5, 0.5)))

	var occluder := ImageTexture.create_from_image(grid.build_occluder_image())
	var torch_pos := IsoMetrics.cell_to_world(Vector2i(1, 2)) + Vector3(0.0, 0.85, 0.0)
	var torches := {
		"count": 1,
		"pos_radius": [Vector4(torch_pos.x, torch_pos.y, torch_pos.z, 6.0)] as Array[Vector4],
		"color_energy": [Vector4(1.0, 0.6, 0.2, 1.0)] as Array[Vector4],
	}
	ShaderLighting.apply_uniforms(mat, occluder, grid.rect, torches, 2, 0.0)

	var grid_mesh := MeshInstance3D.new()
	grid_mesh.mesh = mesh_data
	grid_mesh.material_override = mat
	vp.add_child(grid_mesh)

	await _settle_viewport()
	var unlit_screen := IsoMetrics.camera_to_screen(
		cam.unproject_position(IsoMetrics.cell_to_world(Vector2i(3, 2))),
		Vector2(vp.size)
	)
	var lit_screen := IsoMetrics.camera_to_screen(
		cam.unproject_position(IsoMetrics.cell_to_world(Vector2i(1, 2))),
		Vector2(vp.size)
	)
	var occluded_img := vp.get_texture().get_image()
	var lit_px := occluded_img.get_pixel(roundi(lit_screen.x), roundi(lit_screen.y))
	var shadow_px := occluded_img.get_pixel(roundi(unlit_screen.x), roundi(unlit_screen.y))
	_expect(
		lit_px.r > 0.25 and shadow_px.r < 0.03,
		"march_quality=2 lights torch side (%.3f) and occludes behind wall (%.3f)"
		% [lit_px.r, shadow_px.r]
	)

	ShaderLighting.apply_uniforms(mat, occluder, grid.rect, torches, 1, 0.0)
	await _settle_viewport()
	var q1_img := vp.get_texture().get_image()
	var q1_shadow_px := q1_img.get_pixel(roundi(unlit_screen.x), roundi(unlit_screen.y))
	_expect(
		q1_shadow_px.r < 0.03,
		"march_quality=1 (6 steps) also occludes behind wall (%.3f)" % q1_shadow_px.r
	)

	ShaderLighting.apply_uniforms(mat, occluder, grid.rect, torches, 0, 0.0)
	await _settle_viewport()
	var unoccluded_img := vp.get_texture().get_image()
	var unoccluded_px := unoccluded_img.get_pixel(roundi(unlit_screen.x), roundi(unlit_screen.y))
	_expect(
		unoccluded_px.r > 0.10 and unoccluded_px.r > shadow_px.r + 0.08,
		"march_quality=0 turns wall occlusion off (%.3f vs occluded %.3f)"
		% [unoccluded_px.r, shadow_px.r]
	)

	vp.queue_free()
	await get_tree().process_frame


## A wall's top face stands level with every occluder, so a torch beside the run lights all
## of its tops. Marching the floor-plane occluder texture from up there used to sample the
## run's own cells, which broke the tops into jagged lit and unlit patches.
func _check_wall_top_illumination() -> void:
	var rig := _make_test_viewport()
	var vp := rig["vp"] as SubViewport
	var cam := rig["cam"] as Camera3D
	cam.size = 8.0
	cam.position = Vector3(3.5, 10.0, 13.5)

	# 7x7 floor with a three-cell wall run at x=3, and a torch on the floor beside its middle.
	var grid := GridModel.new(Rect2i(0, 0, 7, 7), TileType.Id.FLOOR)
	for y: int in [2, 3, 4]:
		grid.set_terrain(Vector2i(3, y), TileType.Id.WALL)
	var mesh_data := GridRenderer.build_mesh(grid)

	var mat := ShaderMaterial.new()
	mat.shader = load("res://common/shaders/tile.gdshader")
	mat.set_shader_parameter(&"atlas", _solid_tex(Color(0.5, 0.5, 0.5)))

	var occluder := ImageTexture.create_from_image(grid.build_occluder_image())
	var torch_pos := IsoMetrics.cell_to_world(Vector2i(2, 3)) + Vector3(0.0, 0.85, 0.0)
	var torches := {
		"count": 1,
		"pos_radius": [Vector4(torch_pos.x, torch_pos.y, torch_pos.z, 6.0)] as Array[Vector4],
		"color_energy": [Vector4(1.0, 0.6, 0.2, 1.0)] as Array[Vector4],
	}
	ShaderLighting.apply_uniforms(mat, occluder, grid.rect, torches, 2, 0.0)

	var grid_mesh := MeshInstance3D.new()
	grid_mesh.mesh = mesh_data
	grid_mesh.material_override = mat
	vp.add_child(grid_mesh)

	await _settle_viewport()
	var img := vp.get_texture().get_image()
	var tops: Array[float] = []
	var in_frame := true
	for y: int in [2, 3, 4]:
		var screen := IsoMetrics.camera_to_screen(
			cam.unproject_position(IsoMetrics.cell_to_world(Vector2i(3, y), 1.0)),
			Vector2(vp.size)
		)
		# A top face sits a whole cell above the grid plane, and the iso stretch doubles that
		# offset on screen, so check the probe landed before get_pixel() takes it.
		var px := Vector2i(roundi(screen.x), roundi(screen.y))
		in_frame = in_frame and Rect2i(Vector2i.ZERO, vp.size).has_point(px)
		tops.append(img.get_pixel(
			clampi(px.x, 0, vp.size.x - 1), clampi(px.y, 0, vp.size.y - 1)
		).r)
	_expect(in_frame, "the wall-run tops are framed by the probe camera")

	# A top stands above the torch, so N.L is zero and it is lit only through `shape`. That
	# is dimmer than a floor cell the same distance away, but far from the black a dropped
	# occlusion ray leaves behind.
	_expect(
		tops.min() > 0.06,
		"a torch beside a wall run lights every top in it (%.3f, %.3f, %.3f)"
		% [tops[0], tops[1], tops[2]]
	)
	_expect(
		absf(tops[0] - tops[2]) < 0.05,
		"tops either side of the torch match instead of one dropping to black (%.3f vs %.3f)"
		% [tops[0], tops[2]]
	)

	# The run still shadows the floor behind it, so wall tops are the only exemption.
	var behind_screen := IsoMetrics.camera_to_screen(
		cam.unproject_position(IsoMetrics.cell_to_world(Vector2i(4, 3))),
		Vector2(vp.size)
	)
	var behind_px := img.get_pixel(roundi(behind_screen.x), roundi(behind_screen.y))
	_expect(
		behind_px.r < 0.03,
		"and the floor behind the run stays occluded (%.3f)" % behind_px.r
	)

	vp.queue_free()
	await get_tree().process_frame


func _check_high_torch_output_and_packing() -> void:
	var rig := _make_test_viewport()
	var vp := rig["vp"] as SubViewport
	var cam := rig["cam"] as Camera3D
	cam.size = 6.0
	cam.position = Vector3(2.5, 10.0, 12.5)

	var grid := GridModel.new(Rect2i(0, 0, 5, 5), TileType.Id.FLOOR)
	grid.set_terrain(Vector2i(2, 2), TileType.Id.WALL)
	var mesh_data := GridRenderer.build_mesh(grid)

	var mat := ShaderMaterial.new()
	mat.shader = load("res://common/shaders/tile.gdshader")
	mat.set_shader_parameter(&"atlas", _solid_tex(Color(0.45, 0.45, 0.45)))

	var occluder := ImageTexture.create_from_image(grid.build_occluder_image())
	ShaderLighting.apply_uniforms(mat, occluder, grid.rect, {}, 2, 0.0)

	var grid_mesh := MeshInstance3D.new()
	grid_mesh.mesh = mesh_data
	grid_mesh.material_override = mat
	vp.add_child(grid_mesh)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.light_energy = 1.0
	sun.shadow_enabled = false
	sun.rotation = Vector3(deg_to_rad(-58.0), deg_to_rad(35.0), 0.0)
	vp.add_child(sun)

	var lit_screen := IsoMetrics.camera_to_screen(
		cam.unproject_position(IsoMetrics.cell_to_world(Vector2i(1, 2))),
		Vector2(vp.size)
	)
	var shadowed_screen := IsoMetrics.camera_to_screen(
		cam.unproject_position(IsoMetrics.cell_to_world(Vector2i(3, 2))),
		Vector2(vp.size)
	)

	await _settle_viewport()
	var daylight_px := vp.get_texture().get_image().get_pixel(roundi(lit_screen.x), roundi(lit_screen.y))

	# Pack full MAX_TORCHES (64): 1 nearby default-strength torch at (1, 2) plus 63 distant
	# torches that should be skipped before raymarching and keep occlusion at (3, 2) intact.
	var linear_col := ShaderLighting.DEFAULT_TORCH_COLOR.srgb_to_linear()
	var pos_arr: Array[Vector4] = []
	var col_arr: Array[Vector4] = []
	var near_pos := IsoMetrics.cell_to_world(Vector2i(1, 2)) + Vector3(0.0, 0.85, 0.0)
	pos_arr.append(Vector4(near_pos.x, near_pos.y, near_pos.z, ShaderLighting.DEFAULT_TORCH_RADIUS))
	col_arr.append(Vector4(linear_col.r, linear_col.g, linear_col.b, ShaderLighting.DEFAULT_TORCH_ENERGY))
	for i: int in range(1, ShaderLighting.MAX_TORCHES):
		pos_arr.append(Vector4(200.0 + float(i) * 4.0, 0.85, 200.0, ShaderLighting.DEFAULT_TORCH_RADIUS))
		col_arr.append(Vector4(linear_col.r, linear_col.g, linear_col.b, ShaderLighting.DEFAULT_TORCH_ENERGY))

	ShaderLighting.apply_uniforms(
		mat,
		occluder,
		grid.rect,
		{"count": ShaderLighting.MAX_TORCHES, "pos_radius": pos_arr, "color_energy": col_arr},
		2,
		0.0
	)
	await _settle_viewport()
	var packed_img := vp.get_texture().get_image()
	var torch_day_px := packed_img.get_pixel(roundi(lit_screen.x), roundi(lit_screen.y))
	var occluded_day_px := packed_img.get_pixel(roundi(shadowed_screen.x), roundi(shadowed_screen.y))
	_expect(
		torch_day_px.r > daylight_px.r + 0.15 and torch_day_px.r > torch_day_px.b + 0.20,
		"default torch adds strong warm light even in daylight (day=%.3f, lit=%s)"
		% [daylight_px.r, torch_day_px]
	)
	_expect(
		occluded_day_px.r < daylight_px.r + 0.03,
		"64-torch pack keeps wall occlusion intact behind wall (day=%.3f, behind=%s)"
		% [daylight_px.r, occluded_day_px]
	)

	vp.queue_free()
	await get_tree().process_frame


func _check_billboard_lighting() -> void:
	var rig := _make_test_viewport()
	var vp := rig["vp"] as SubViewport
	var cam := rig["cam"] as Camera3D
	cam.size = 3.0
	cam.position = Vector3(0.0, 10.5, 10.0)

	var mat := ShaderMaterial.new()
	mat.shader = load("res://common/shaders/billboard_sprite.gdshader")
	mat.set_shader_parameter(&"albedo", _solid_tex(Color(0.6, 0.6, 0.6)))
	mat.set_shader_parameter(&"shape", 1.0)
	mat.set_shader_parameter(&"rim_strength", 0.0)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.center_offset = Vector3(0.0, 0.5, 0.0)
	var sprite := MeshInstance3D.new()
	sprite.mesh = quad
	sprite.material_override = mat
	vp.add_child(sprite)

	# Side directional light from +X: right side of billboard card tilts toward +X, left side
	# tilts away toward -X via procedural normal.
	var side_sun := DirectionalLight3D.new()
	side_sun.light_color = Color.WHITE
	side_sun.light_energy = 1.0
	side_sun.shadow_enabled = false
	side_sun.rotation = Vector3(0.0, deg_to_rad(90.0), 0.0)
	vp.add_child(side_sun)

	await _settle_viewport()
	var side_img := vp.get_texture().get_image()
	var left_px := side_img.get_pixel(48, 64)
	var right_px := side_img.get_pixel(80, 64)
	_expect(
		right_px.r > left_px.r + 0.08,
		"billboard procedural normal makes +X side brighter (%.3f) than -X side (%.3f)"
		% [right_px.r, left_px.r]
	)

	# Turn directional light to blue and check LIGHT_COLOR tinting on billboard.
	side_sun.light_color = Color(0.2, 0.3, 1.0)
	side_sun.rotation = Vector3(deg_to_rad(-20.0), 0.0, 0.0)
	await _settle_viewport()
	var blue_px := vp.get_texture().get_image().get_pixel(64, 64)
	_expect(
		blue_px.b > blue_px.r + 0.15,
		"billboard responds to LIGHT_COLOR (%s)" % blue_px
	)

	# Disable sun and verify warm torch lighting illuminates the billboard.
	side_sun.light_energy = 0.0
	var empty_grid := GridModel.new(Rect2i(0, 0, 3, 3), TileType.Id.FLOOR)
	var empty_occ := ImageTexture.create_from_image(empty_grid.build_occluder_image())
	ShaderLighting.apply_uniforms(
		mat,
		empty_occ,
		empty_grid.rect,
		{
			"count": 1,
			"pos_radius": [Vector4(0.0, 0.6, 1.0, 5.0)],
			"color_energy": [Vector4(1.0, 0.45, 0.1, 1.0)],
		},
		2,
		0.0
	)
	await _settle_viewport()
	var torch_px := vp.get_texture().get_image().get_pixel(64, 64)
	_expect(
		torch_px.r > 0.25 and torch_px.r > torch_px.b + 0.15,
		"billboard receives warm torch illumination (%s)" % torch_px
	)

	# hit_flash = 1.0 must override emission to flash_color cleanly.
	mat.set_shader_parameter(&"flash_color", Color(0.2, 1.0, 0.3))
	mat.set_shader_parameter(&"hit_flash", 1.0)
	await _settle_viewport()
	var flash_px := vp.get_texture().get_image().get_pixel(64, 64)
	_expect(
		flash_px.g > 0.85 and flash_px.r < 0.35,
		"billboard hit_flash overrides torch emission with flash_color (%s)" % flash_px
	)

	# Orbit 90 degrees around the sprite. A card stuck facing world +Z is edge-on here.
	cam.position = Vector3(10.0, 10.5, 0.0)
	cam.rotation.y = PI * 0.5
	await _settle_viewport()
	var yaw_px := vp.get_texture().get_image().get_pixel(48, 64)
	_expect(yaw_px.g > 0.85, "billboard stays wide at 90-degree camera yaw (%s)" % yaw_px)

	vp.queue_free()
	await get_tree().process_frame
