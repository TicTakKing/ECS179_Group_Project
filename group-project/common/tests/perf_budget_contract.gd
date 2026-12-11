## Checks the performance budget and Web export filter contract (board item #27):
## 1) `export_presets.cfg` excludes test suites (`tests/*`, `*/tests/*`) and markdown docs
##    (`*.md`), and none of those excluded files are runtime dependencies of `main.tscn`,
##    `world.tscn`, or `combat.tscn`.
## 2) Terrain, torch fixtures, and overlays are batched (each `MeshInstance3D` has
##    <= 1 surface) rather than spawning per-cell nodes, and scene node counts stay within
##    budget.
## 3) Logan's runtime view/movement scripts do not call `load()`, `ResourceLoader.load()`,
##    `ShaderMaterial.new()`, `QuadMesh.new()`, or `ArrayMesh.new()` inside `_process()`.
## 4) Measured idle frame-step timings and live node counts in `EXPLORATION` and `COMBAT`
##    stay within the headless budget.
## 5) Larger-grid (40x40) `PathGrid.reachable()` multi-unit turn burst and `GridOverlay`
##    single-mesh rebuilds stay well within the 16.67 ms frame budget.
## 6) Character sprites in a live fight keep one `ShaderMaterial` each, all on one shared
##    `Shader`, and a hit flash recolours that material rather than swapping it. Draw calls
##    per frame (windowed runs only) stay bounded by the sprite count.
##
## Run from the project root:
##     godot --headless --path . common/tests/perf_budget_contract.tscn
extends Node

const TARGET_FPS: int = 60
const FRAME_BUDGET_MS: float = 16.67
const MAX_GRID_RENDERER_SURFACES: int = 1
const MAX_GRID_OVERLAY_SURFACES: int = 1
# Includes World/GridOverlay from #191, and the exploration hover's HoverOverlay and ExplorationHover
const MAX_WORLD_SCENE_NODES: int = 37
const MAX_COMBAT_SCENE_NODES: int = 33
# One fixture batch per resident grid plus the floor's markers and fighters, less the tutorial checklist controls
# COMBAT costs most since the world stays mounted behind the fight: 323 on BENCHMARK_SEED
# That floor holds 19 markers at 4 nodes each: body, artwork, shadow and name tag
# Its guide toward the first fight adds 11: the hint panel and the ground trail
# Its benchmark fight has the hero and two enemies at 11 nodes each
# A fighter is 6 nodes on the field, a name tag and a 4-node turn order row
# The hero's two ability buttons add 4 with their pips
# The title screen's settings box stays mounted at 13 nodes: the box, its rows and the Settings button
# The SfxDirector autoload adds 1
# 10 left over is headroom for a marker or two, not a new system: count anything bigger here deliberately
const MAX_LIVE_NODE_COUNT: int = 333
const TUTORIAL_CHECKLIST_ROWS: int = 3
## The live node count scales with the generated floor: its NPC markers, encounter markers,
## boss, doorways and torch fixtures are all nodes. A floor seeded at launch therefore gives
## a different count every run, which made this budget pass or fail on luck. The benchmark
## pins the seed so the figure is reproducible and a rise is attributable to a change.
const BENCHMARK_SEED: int = 20261206
## Godot's 3D renderer does not batch: each visible mesh surface is one draw call, and sprites
## cannot be merged because `hit_flash` and the sheet `albedo` are per-material uniforms. So
## the sprite cost is one draw per sprite, plus up to one more for its shadow pass, plus the
## fixed scene (grid, overlay, props). A windowed Compatibility run with one visible sprite
## measured 19 draw calls in total, so the fixed part is about 17; 40 leaves room for growth.
const MAX_FIXED_DRAW_CALLS: int = 40
const MAX_DRAW_CALLS_PER_SPRITE: int = 2
const SPRITE_SHADER_PATH := "res://entities/visuals/combat_sprite.gdshader"

const WARMUP_FRAMES: int = 5
const SAMPLE_FRAMES: int = 30
## Performance.TIME_PROCESS only updates once per 1.0 s in Godot's main loop, reporting the
## preceding 1-second window. Waiting > 1.0 s for warmup flushes any scene-load spike, and
## waiting > 1.0 s during sampling guarantees a fresh steady-state rollover.
const MONITOR_WINDOW_SEC: float = 1.1
const FIGHT_WAIT_TIMEOUT_SEC: float = 10.0

const BENCH_GRID_SIZE: int = 40
const BENCH_MOVE_RANGE: int = 6
const BENCH_OVERLAY_RANGE: int = 12
const BENCH_BURST_ROUNDS: int = 10
const BENCH_OVERLAY_ROUNDS: int = 5
## Tight sub-frame budgets for the 40x40 microbenchmarks (half of the 16.67 ms frame budget).
const BENCH_BURST_BUDGET_MS: float = FRAME_BUDGET_MS * 0.5
const BENCH_FLOOD_BUDGET_MS: float = FRAME_BUDGET_MS * 0.25
const BENCH_OVERLAY_BUDGET_MS: float = FRAME_BUDGET_MS * 0.5

const MAIN_SCENE_PATH := "res://common/scenes/main.tscn"
const WORLD_SCENE_PATH := "res://levels/world.tscn"
const COMBAT_SCENE_PATH := "res://combat/combat.tscn"
const THEME_PATH := "res://ui/theme/game_theme.tres"
const PROJECT_GODOT_PATH := "res://project.godot"
const EXPORT_PRESETS_PATH := "res://export_presets.cfg"

const REQUIRED_EXCLUDES: Array[String] = ["tests/*", "*/tests/*", "*.md"]
const SCAN_SKIPS: Array[String] = [".godot", "addons"]

const PROCESS_AUDIT_SCRIPTS: Array[String] = [
	"res://levels/camera_rig.gd",
	"res://combat/combat_view.gd",
	"res://entities/billboard.gd",
	"res://levels/grid/grid_renderer.gd",
	"res://levels/grid/grid_overlay.gd",
	"res://levels/grid/cell_cursor.gd",
	"res://levels/unit_mover.gd",
	"res://combat/hit_feedback.gd",
	"res://common/scripts/input_controller.gd",
]

const FORBIDDEN_PROCESS_PATTERNS: Dictionary[String, String] = {
	"load()": "\\bload\\s*\\(",
	"ResourceLoader.load()": "\\bResourceLoader\\.load\\s*\\(",
	"ShaderMaterial.new()": "\\bShaderMaterial\\.new\\s*\\(",
	"QuadMesh.new()": "\\bQuadMesh\\.new\\s*\\(",
	"ArrayMesh.new()": "\\bArrayMesh\\.new\\s*\\(",
}

var _failures: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_check_export_filter_audit()
	await _check_single_mesh_and_scene_budgets()
	_check_process_hot_path_audit()
	await _check_measured_frame_step_baseline()
	await _check_sprite_material_sharing()
	await _check_large_grid_and_overlay_benchmarks()
	if _failures == 0:
		print("perf budget contract: all checks passed")
	else:
		printerr("perf budget contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


# -- (a) Export filter config & runtime dependency audit -----------------------------------

func _check_export_filter_audit() -> void:
	print("-- export filter config audit")
	var cfg := ConfigFile.new()
	var err := cfg.load(EXPORT_PRESETS_PATH)
	_expect(err == OK, "loaded %s" % EXPORT_PRESETS_PATH)
	if err != OK:
		return

	var export_filter := String(cfg.get_value("preset.0", "export_filter", ""))
	_expect(
		export_filter == "exclude",
		"preset.0 export_filter is 'exclude' (got '%s')" % export_filter
	)

	var thread_support := bool(cfg.get_value("preset.0.options", "variant/thread_support", false))
	_expect(thread_support, "preset.0.options variant/thread_support remains true")

	var raw_excludes := String(cfg.get_value("preset.0", "exclude_filter", ""))
	var patterns: Array[String] = []
	for token: String in raw_excludes.split(",", false):
		var trimmed := token.strip_edges()
		if trimmed != "":
			patterns.append(trimmed)

	for required: String in REQUIRED_EXCLUDES:
		_expect(
			patterns.has(required),
			"exclude_filter includes '%s'" % required
		)

	var all_files: Array[String] = []
	_collect_all_files("res://", all_files)
	var excluded_files: Dictionary[String, bool] = {}
	for path: String in all_files:
		var rel := path.trim_prefix("res://")
		if _matches_any_pattern(rel, patterns):
			excluded_files[path] = true

	_expect(
		not excluded_files.is_empty(),
		"matched %d excluded test/doc file(s) under res://" % excluded_files.size()
	)

	var runtime_entries: Array[String] = [
		MAIN_SCENE_PATH,
		WORLD_SCENE_PATH,
		COMBAT_SCENE_PATH,
		THEME_PATH,
	]
	var project_cfg := ConfigFile.new()
	var project_err := project_cfg.load(PROJECT_GODOT_PATH)
	_expect(project_err == OK, "loaded %s for [autoload] entries" % PROJECT_GODOT_PATH)
	if project_err == OK and project_cfg.has_section("autoload"):
		for autoload_name: String in project_cfg.get_section_keys("autoload"):
			var raw_path := String(project_cfg.get_value("autoload", autoload_name, ""))
			var script_path := raw_path.trim_prefix("*")
			if script_path.begins_with("res://"):
				runtime_entries.append(script_path)

	var runtime_deps: Dictionary[String, bool] = {}
	for entry: String in runtime_entries:
		_collect_runtime_dependencies(entry, runtime_deps)

	_expect(
		not runtime_deps.is_empty(),
		"collected %d transitive runtime dependency resource(s)" % runtime_deps.size()
	)

	var leaks: Array[String] = []
	for dep_path: String in runtime_deps.keys():
		if excluded_files.has(dep_path):
			leaks.append(dep_path)
	leaks.sort()
	for leak: String in leaks:
		_fail("runtime scene dependency points to excluded resource: %s" % leak)
	if leaks.is_empty():
		print("  ok: zero excluded test/doc resources in runtime dependency graph")


func _collect_all_files(dir_path: String, into: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for name: String in dir.get_files():
		into.append(dir_path.path_join(name))
	for name: String in dir.get_directories():
		var child := dir_path.path_join(name)
		if SCAN_SKIPS.any(func(skip: String) -> bool: return child == "res://".path_join(skip)):
			continue
		_collect_all_files(child, into)


func _matches_any_pattern(rel_path: String, patterns: Array[String]) -> bool:
	for pattern: String in patterns:
		if rel_path.match(pattern):
			return true
	return false


func _collect_runtime_dependencies(res_path: String, visited: Dictionary[String, bool]) -> void:
	if visited.has(res_path):
		return
	visited[res_path] = true
	for raw_dep: String in ResourceLoader.get_dependencies(res_path):
		var parts := raw_dep.split("::")
		var dep_path: String = parts[parts.size() - 1]
		if dep_path.begins_with("res://"):
			_collect_runtime_dependencies(dep_path, visited)
	if res_path.ends_with(".gd"):
		for literal_path: String in _extract_gd_res_loads(res_path):
			_collect_runtime_dependencies(literal_path, visited)


## Finds `load("res://...")` / `preload("res://...")` references outside `#` comments in `.gd`
## files so dynamic loads are included in the export dependency audit.
func _extract_gd_res_loads(script_path: String) -> Array[String]:
	var found: Array[String] = []
	var text := FileAccess.get_file_as_string(script_path)
	if text == "":
		return found
	var regex := RegEx.new()
	regex.compile("\\b(?:pre)?load\\s*\\(\\s*\"(res://[^\"]+)\"")
	for line: String in text.split("\n"):
		var code := _strip_gd_comment(line)
		for m: RegExMatch in regex.search_all(code):
			found.append(m.get_string(1))
	return found


# -- (b) Single-mesh / draw-budget checks --------------------------------------------------

func _check_single_mesh_and_scene_budgets() -> void:
	print("-- single-mesh and scene node budgets")
	var saved_grid: GridModel = Pathfinder.get_grid()

	var world_packed := ResourceLoader.load(WORLD_SCENE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	_expect(world_packed != null, "loaded %s" % WORLD_SCENE_PATH)
	if world_packed != null:
		var world := world_packed.instantiate()
		add_child(world)
		var world_nodes := _count_subtree_nodes(world)
		var checklist_nodes := _check_tutorial_checklist_nodes(world)
		_expect(
			world_nodes - checklist_nodes <= MAX_WORLD_SCENE_NODES,
			"world.tscn node count %d <= %d plus %d tutorial checklist controls"
				% [world_nodes, MAX_WORLD_SCENE_NODES, checklist_nodes]
		)
		var renderer := world.get_node_or_null(^"GridRenderer") as GridRenderer
		_expect(renderer != null, "world.tscn has GridRenderer (MeshInstance3D)")
		if renderer != null:
			_expect(
				renderer.get_child_count() == 2
				and renderer.get_node_or_null(^"DungeonBackdrop") is MeshInstance3D
				and _is_fixture_batch(renderer),
				"world GridRenderer has only its backdrop and one torch batch"
			)
			_expect(renderer.mesh != null, "world GridRenderer built a mesh")
			if renderer.mesh != null:
				var surfaces := renderer.mesh.get_surface_count()
				_expect(
					surfaces >= 1 and surfaces <= MAX_GRID_RENDERER_SURFACES,
					"world GridRenderer surface count %d <= %d" % [surfaces, MAX_GRID_RENDERER_SURFACES]
				)
		remove_child(world)
		world.queue_free()
		await get_tree().process_frame

	var combat_packed := ResourceLoader.load(COMBAT_SCENE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	_expect(combat_packed != null, "loaded %s" % COMBAT_SCENE_PATH)
	if combat_packed != null:
		var host := Node.new()
		var dummy_input := InputController.new()
		dummy_input.name = &"InputController"
		host.add_child(dummy_input)
		var combat := combat_packed.instantiate()
		host.add_child(combat)
		add_child(host)
		var combat_nodes := _count_subtree_nodes(combat)
		_expect(
			combat_nodes <= MAX_COMBAT_SCENE_NODES,
			"combat.tscn node count %d <= %d" % [combat_nodes, MAX_COMBAT_SCENE_NODES]
		)
		var battlefield := combat.get_node_or_null(^"Battlefield") as Battlefield
		var renderer := combat.get_node_or_null(^"GridRenderer") as GridRenderer
		var overlay := combat.get_node_or_null(^"GridOverlay") as GridOverlay
		_expect(battlefield != null, "combat.tscn has Battlefield")
		_expect(renderer != null, "combat.tscn has GridRenderer (MeshInstance3D)")
		_expect(overlay != null, "combat.tscn has GridOverlay (MeshInstance3D)")
		if battlefield != null and renderer != null and overlay != null:
			battlefield.take_board([Vector2i(0, 0), Vector2i(3, 3)] as Array[Vector2i])
			overlay.model = battlefield.model
			overlay.show_cells(
				CombatView.LAYER_REACH,
				[Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)] as Array[Vector2i],
				CombatView.COLOR_REACH,
				CombatView.PRIORITY_REACH
			)
			overlay.show_cells(
				CombatView.LAYER_PATH,
				[Vector2i(1, 0), Vector2i(1, 1)] as Array[Vector2i],
				CombatView.COLOR_PATH,
				CombatView.PRIORITY_PATH
			)
			overlay.show_cells(
				CombatView.LAYER_HOVER,
				[Vector2i(1, 1)] as Array[Vector2i],
				CombatView.COLOR_HOVER_REACHABLE,
				CombatView.PRIORITY_HOVER
			)
			overlay.show_cells(
				CombatView.LAYER_ACTOR,
				[Vector2i(0, 0)] as Array[Vector2i],
				CombatView.COLOR_ACTOR,
				CombatView.PRIORITY_ACTOR
			)
			overlay.rebuild()

			_expect(
				renderer.get_child_count() == 2
				and renderer.get_node_or_null(^"DungeonBackdrop") is MeshInstance3D
				and _is_fixture_batch(renderer),
				"combat GridRenderer has only its backdrop and one torch batch"
			)
			_expect(renderer.mesh != null, "combat GridRenderer built a mesh")
			if renderer.mesh != null:
				var r_surfaces := renderer.mesh.get_surface_count()
				_expect(
					r_surfaces >= 1 and r_surfaces <= MAX_GRID_RENDERER_SURFACES,
					"combat GridRenderer surface count %d <= %d" % [r_surfaces, MAX_GRID_RENDERER_SURFACES]
				)

			_expect(
				overlay.get_child_count() == 0,
				"combat GridOverlay has 0 child nodes even with 4 active layers"
			)
			_expect(overlay.mesh != null, "combat GridOverlay built a mesh")
			if overlay.mesh != null:
				var o_surfaces := overlay.mesh.get_surface_count()
				_expect(
					o_surfaces >= 1 and o_surfaces <= MAX_GRID_OVERLAY_SURFACES,
					"combat GridOverlay surface count %d <= %d (4 layers merged)" % [o_surfaces, MAX_GRID_OVERLAY_SURFACES]
				)
		remove_child(host)
		host.queue_free()
		await get_tree().process_frame

	if Pathfinder.get_grid() != saved_grid:
		EventBus.grid_ready.emit(saved_grid)


func _is_fixture_batch(renderer: GridRenderer) -> bool:
	var fixtures := renderer.get_node_or_null(^"TorchFixtures") as MeshInstance3D
	return fixtures != null and fixtures.get_child_count() == 0 \
		and (fixtures.mesh == null or fixtures.mesh.get_surface_count() == 1)


func _count_subtree_nodes(root: Node) -> int:
	var count := 1
	for child: Node in root.get_children():
		count += _count_subtree_nodes(child)
	return count


func _check_tutorial_checklist_nodes(world: Node) -> int:
	var guidance := world.get_node_or_null(^"WorldEntities/EncounterGuidance")
	if guidance == null:
		_expect(false, "world has its tutorial checklist")
		return 0
	var icons: Array[TextureRect] = guidance._check_icons
	var labels: Array[Label] = guidance._check_labels
	var valid := icons.size() == TUTORIAL_CHECKLIST_ROWS and labels.size() == TUTORIAL_CHECKLIST_ROWS
	var controls: Array[Control] = []
	controls.append_array(icons)
	controls.append_array(labels)
	var seen: Dictionary[Control, bool] = {}
	for control in controls:
		if control.get_parent() != guidance._panel or control.get_child_count() != 0 or seen.has(control):
			valid = false
		seen[control] = true
	_expect(valid, "tutorial checklist has three rows of two leaf controls")
	return controls.size() if valid else 0


# -- (c) Hot-path `_process` static audit --------------------------------------------------

func _check_process_hot_path_audit() -> void:
	print("-- hot-path _process static audit")
	var compiled: Dictionary[String, RegEx] = {}
	for label: String in FORBIDDEN_PROCESS_PATTERNS:
		var rx := RegEx.new()
		rx.compile(FORBIDDEN_PROCESS_PATTERNS[label])
		compiled[label] = rx

	for script_path: String in PROCESS_AUDIT_SCRIPTS:
		var text := FileAccess.get_file_as_string(script_path)
		if text == "":
			_fail("cannot read %s" % script_path)
			continue
		var body := _extract_process_body(text)
		if body == "":
			print("  ok: %s defines no _process() (event-driven)" % script_path)
			continue
		var hits: Array[String] = []
		for label: String in compiled:
			var rx := compiled[label]
			if rx.search(body) != null:
				hits.append(label)
		_expect(
			hits.is_empty(),
			"%s _process() has zero allocations/loads (%s)" % [
				script_path,
				"clean" if hits.is_empty() else ", ".join(hits),
			]
		)


static func _extract_process_body(source: String) -> String:
	var lines := source.split("\n")
	var in_process := false
	var body_lines: Array[String] = []
	for line: String in lines:
		var stripped := line.strip_edges()
		if not in_process:
			if line.begins_with("func _process("):
				in_process = true
			continue
		if stripped == "" or stripped.begins_with("#"):
			continue
		var first_char := line[0]
		if first_char != " " and first_char != "\t":
			break
		var code := _strip_gd_comment(line)
		if code.strip_edges() != "":
			body_lines.append(code)
	return "\n".join(body_lines)


static func _strip_gd_comment(line: String) -> String:
	var in_single := false
	var in_double := false
	var escaped := false
	for i: int in line.length():
		var ch := line[i]
		if escaped:
			escaped = false
			continue
		if in_single:
			if ch == "\\":
				escaped = true
			elif ch == "'":
				in_single = false
			continue
		if in_double:
			if ch == "\\":
				escaped = true
			elif ch == "\"":
				in_double = false
			continue
		if ch == "'":
			in_single = true
		elif ch == "\"":
			in_double = true
		elif ch == "#":
			return line.substr(0, i)
	return line


# -- (d) Measured frame-step baseline ------------------------------------------------------

func _check_measured_frame_step_baseline() -> void:
	print("-- measured frame-step baseline (target %d FPS / %.2f ms budget)" % [TARGET_FPS, FRAME_BUDGET_MS])
	var main_packed := ResourceLoader.load(MAIN_SCENE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	_expect(main_packed != null, "loaded %s" % MAIN_SCENE_PATH)
	if main_packed == null:
		return

	GameManager.next_dungeon_seed = BENCHMARK_SEED
	var main := main_packed.instantiate()
	add_child(main)
	await get_tree().process_frame

	_expect(
		GameManager.change_state(GameManager.State.EXPLORATION),
		"enter EXPLORATION before benchmarking world frames"
	)

	# Generation runs in the background off the title screen. Measuring through it timed the
	# generator rather than a played frame, and counted a floor that was still being built.
	var loader := main.get_node_or_null(^"World/DungeonLoader") as DungeonLoader
	if loader != null and loader.is_generating:
		await loader.generation_finished
	await get_tree().process_frame
	_expect(
		loader != null and not loader.is_generating,
		"the benchmark floor is installed before any frame is sampled"
	)

	var checklist_nodes := _check_tutorial_checklist_nodes(main.get_node(^"World"))
	var exp_stats := await _measure_frames(WARMUP_FRAMES, SAMPLE_FRAMES)
	var exp_nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_report_baseline("EXPLORATION", exp_stats, exp_nodes, checklist_nodes)

	var world_entities := main.get_node(^"World/WorldEntities")
	var hero := main.get_node(^"World/Characters/Hero") as ExplorationCharacter
	var hostiles: Array[Dictionary] = world_entities.hostiles()
	var first_cell: Vector2i = hostiles[0]["cell"]
	var grid := Pathfinder.get_grid()
	# One faked step stands in for a walk, so the fight must start on it rather than after the grace steps
	world_entities.aggro_grace_steps = 0
	for direction: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		var nearby := first_cell + direction
		if grid.is_walkable(nearby) and not grid.is_occupied(nearby) and not world_entities._npcs.has(nearby):
			hero.cell = nearby
			world_entities._on_step_taken(hero, nearby)
			break
	var entered_combat := await _wait_for_player_turn(main)
	_expect(entered_combat, "the generated encounter reaches COMBAT and holds on a player turn")

	if entered_combat:
		var combat := main.get_node_or_null(^"Combat")
		_expect(combat.in_place and Pathfinder.get_grid() == grid,
			"the fight uses the generated grid with the world still visible")
		var c_renderer := combat.get_node_or_null(^"GridRenderer") as GridRenderer if combat != null else null
		var c_overlay := combat.get_node_or_null(^"GridOverlay") as GridOverlay if combat != null else null
		if c_renderer != null and c_renderer.mesh != null:
			_expect(
				c_renderer.mesh.get_surface_count() <= MAX_GRID_RENDERER_SURFACES,
				"live COMBAT GridRenderer surfaces %d <= %d" % [c_renderer.mesh.get_surface_count(), MAX_GRID_RENDERER_SURFACES]
			)
		if c_overlay != null and c_overlay.mesh != null:
			_expect(
				c_overlay.mesh.get_surface_count() <= MAX_GRID_OVERLAY_SURFACES,
				"live COMBAT GridOverlay surfaces %d <= %d" % [c_overlay.mesh.get_surface_count(), MAX_GRID_OVERLAY_SURFACES]
			)

		var com_stats := await _measure_frames(WARMUP_FRAMES, SAMPLE_FRAMES)
		var com_nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		_report_baseline("COMBAT", com_stats, com_nodes, checklist_nodes)

	if GameManager.can_change_to(GameManager.State.EXPLORATION):
		GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	remove_child(main)
	main.queue_free()
	await get_tree().process_frame


## The asserted figure is the wall-clock step measured here with `Time.get_ticks_usec()`,
## in both modes, because that is the frame cost a player feels and it is measured directly.
## `Performance.TIME_PROCESS` is printed but never asserted on: the docs define it as "time
## it took to complete one frame, in seconds" and warn that some monitors lag by up to a
## second without saying which, and in a windowed run here it reports ~46 ms per frame while
## the frames it is describing measurably take 6.9 ms. Whatever it is counting in this
## harness, it is not a per-frame CPU cost, and it used to fail this contract windowed at
## 16.86 ms against a 16.67 ms budget for that reason.
func _report_baseline(phase: String, stats: Dictionary, nodes: int, checklist_nodes: int) -> void:
	print(
		"  [Baseline] %-11s | wall_avg_ms=%.3f | wall_max_ms=%.3f | nodes=%d | frames=%d | TIME_PROCESS_avg_ms=%.3f (not asserted)"
		% [
			phase,
			stats["wall_avg_ms"],
			stats["wall_max_ms"],
			nodes,
			stats["frames"],
			stats["monitor_avg_ms"],
		]
	)
	_expect(
		stats["wall_avg_ms"] <= FRAME_BUDGET_MS,
		"%s wall_avg_ms %.3f ms <= %.2f ms (peak %.3f ms)" % [
			phase, stats["wall_avg_ms"], FRAME_BUDGET_MS, stats["wall_max_ms"]
		]
	)
	_expect(
		nodes - checklist_nodes <= MAX_LIVE_NODE_COUNT,
		"%s live node count %d <= %d plus %d tutorial checklist controls"
			% [phase, nodes, MAX_LIVE_NODE_COUNT, checklist_nodes]
	)


func _measure_frames(min_warmup: int, min_samples: int) -> Dictionary:
	var window_us: int = int(MONITOR_WINDOW_SEC * 1_000_000.0)
	var warmup_start_us: int = Time.get_ticks_usec()
	var warmup_count: int = 0
	while warmup_count < min_warmup or (Time.get_ticks_usec() - warmup_start_us) < window_us:
		await get_tree().process_frame
		warmup_count += 1

	var total_us: int = 0
	var max_us: int = 0
	var monitor_total_ms: float = 0.0
	var sample_count: int = 0
	var sample_start_us: int = Time.get_ticks_usec()
	var prev_us: int = sample_start_us
	while sample_count < min_samples or (prev_us - sample_start_us) < window_us:
		await get_tree().process_frame
		var now_us: int = Time.get_ticks_usec()
		var step_us: int = now_us - prev_us
		prev_us = now_us
		total_us += step_us
		sample_count += 1
		if step_us > max_us:
			max_us = step_us
		# Carried for the log only -- see _report_baseline() for why it is not asserted on.
		monitor_total_ms += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	return {
		"wall_avg_ms": float(total_us) / (float(sample_count) * 1000.0),
		"wall_max_ms": float(max_us) / 1000.0,
		"monitor_avg_ms": monitor_total_ms / float(sample_count),
		"frames": sample_count,
	}


func _wait_for_player_turn(main: Node) -> bool:
	var combat := main.get_node_or_null(^"Combat")
	var deadline := Time.get_ticks_msec() + int(FIGHT_WAIT_TIMEOUT_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if not GameManager.is_state(GameManager.State.COMBAT):
			return false
		if combat != null and "current_actor" in combat:
			var actor := combat.current_actor as Character
			if actor != null and actor.is_player_side:
				return true
	return false


# -- (d2) Character sprite materials and draw calls ---------------------------------------

## Sprites cannot share a `ShaderMaterial`: `hit_flash` lives on it, so one shared material
## would flash every fighter at once. What can and must be shared is the `Shader`, which keeps
## the compiled pipeline count at one, and the material must survive a flash unchanged because
## a fresh material per hit would recompile or at least reallocate GPU state every time.
func _check_sprite_material_sharing() -> void:
	print("-- character sprite materials and draw calls")
	var main_packed := ResourceLoader.load(MAIN_SCENE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	_expect(main_packed != null, "loaded %s" % MAIN_SCENE_PATH)
	if main_packed == null:
		return

	var main := main_packed.instantiate()
	add_child(main)
	await get_tree().process_frame
	EventBus.encounter_started.emit({})
	var entered_combat := await _wait_for_player_turn(main)
	_expect(entered_combat, "encounter_started reaches COMBAT for the sprite material check")
	if not entered_combat:
		remove_child(main)
		main.queue_free()
		await get_tree().process_frame
		return

	var sprites: Array[Sprite2D] = []
	_collect_combat_artwork(main, sprites)
	_expect(sprites.size() >= 2, "live fight has %d character sprite(s) (need >= 2 to compare)" % sprites.size())

	var materials: Dictionary[ShaderMaterial, bool] = {}
	var shaders: Dictionary[Shader, bool] = {}
	var missing: int = 0
	for sprite: Sprite2D in sprites:
		var mat := sprite.material as ShaderMaterial
		if mat == null:
			missing += 1
			continue
		materials[mat] = true
		shaders[mat.shader] = true
		_expect(
			mat.next_pass == null and not mat.resource_local_to_scene,
			"%s material has no next_pass and is not local_to_scene" % sprite.get_path()
		)
	_expect(missing == 0, "every character sprite has a ShaderMaterial (%d without)" % missing)
	_expect(
		materials.size() == sprites.size() - missing,
		"%d sprite(s) hold %d distinct material(s): none shared, so one hit cannot flash a neighbour" % [sprites.size(), materials.size()]
	)
	_expect(
		shaders.size() == 1,
		"all sprite materials use %d distinct Shader resource(s) (want 1)" % shaders.size()
	)
	for shader: Shader in shaders:
		_expect(
			shader != null and shader.resource_path == SPRITE_SHADER_PATH,
			"the shared Shader is %s" % SPRITE_SHADER_PATH
		)

	# A hit must recolour the existing material, not replace it.
	var victim := _find_character(main)
	if victim != null and victim.visuals != null:
		var before := victim.visuals.sprite.artwork.material
		victim.take_hit(1)
		await get_tree().process_frame
		await get_tree().process_frame
		_expect(
			victim.visuals != null and victim.visuals.sprite.artwork.material == before,
			"hit flash leaves the sprite's material object in place"
		)

	if DisplayServer.get_name() == "headless":
		print("  skip: draw-call measurement needs a rendering device (headless run); structural checks above still ran")
	else:
		# Let the fight settle and the shader pipelines compile before sampling.
		for _i: int in WARMUP_FRAMES:
			await get_tree().process_frame
		var max_calls: int = 0
		var max_objects: int = 0
		for _i: int in SAMPLE_FRAMES:
			await RenderingServer.frame_post_draw
			var calls := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			var objects := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
			max_calls = maxi(max_calls, calls)
			max_objects = maxi(max_objects, objects)
		# Only visible combat sprites cost a draw call. Exploration artwork is hidden.
		var drawn: int = 0
		for sprite: Sprite2D in sprites:
			if sprite.is_visible_in_tree():
				drawn += 1
		var budget := MAX_FIXED_DRAW_CALLS + MAX_DRAW_CALLS_PER_SPRITE * drawn
		print(
			"  [Baseline] draw calls  | sprites=%d | visible=%d | materials=%d | shaders=%d | max_draw_calls=%d | max_objects=%d | budget=%d"
			% [sprites.size(), drawn, materials.size(), shaders.size(), max_calls, max_objects, budget]
		)
		_expect(max_calls > 0, "renderer reported %d draw call(s) (a zero would mean the counter is not live)" % max_calls)
		_expect(
			max_calls <= budget,
			"COMBAT max draw calls %d <= %d (%d fixed + %d per sprite x %d visible sprites)" % [max_calls, budget, MAX_FIXED_DRAW_CALLS, MAX_DRAW_CALLS_PER_SPRITE, drawn]
		)

	if GameManager.can_change_to(GameManager.State.EXPLORATION):
		GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	remove_child(main)
	main.queue_free()
	await get_tree().process_frame


func _collect_combat_artwork(node: Node, into: Array[Sprite2D]) -> void:
	if node is IsoSprite3D and node.artwork != null:
		into.append(node.artwork)
	for child: Node in node.get_children():
		_collect_combat_artwork(child, into)


func _find_character(node: Node) -> Character:
	var found := node as Character
	if found != null and found.visuals != null:
		return found
	for child: Node in node.get_children():
		var hit := _find_character(child)
		if hit != null:
			return hit
	return null


# -- (e) 40x40 PathGrid BFS flood & GridOverlay rebuild benchmarks -------------------------

func _check_large_grid_and_overlay_benchmarks() -> void:
	print("-- 40x40 PathGrid BFS flood and GridOverlay rebuild benchmarks")
	var grid := GridModel.new(Rect2i(0, 0, BENCH_GRID_SIZE, BENCH_GRID_SIZE), TileType.Id.FLOOR)
	for wall_x: int in [8, 19, 30]:
		grid.fill_rect(Rect2i(wall_x, 4, 2, 28), TileType.Id.WALL)
		for door_y: int in [12, 13, 24, 25]:
			grid.set_terrain(Vector2i(wall_x, door_y), TileType.Id.FLOOR)
			grid.set_terrain(Vector2i(wall_x + 1, door_y), TileType.Id.FLOOR)

	var unit_cells: Array[Vector2i] = [
		Vector2i(4, 12),
		Vector2i(13, 18),
		Vector2i(16, 12),
		Vector2i(24, 22),
		Vector2i(27, 14),
		Vector2i(35, 20),
	]
	var occupants: Array[Node] = []
	for i: int in unit_cells.size():
		var unit := Node.new()
		unit.name = &"BenchUnit%d" % i
		grid.move_occupant(unit, unit_cells[i])
		occupants.append(unit)

	var walkable_cells: Array[Vector2i] = []
	for y: int in range(grid.rect.position.y, grid.rect.end.y):
		for x: int in range(grid.rect.position.x, grid.rect.end.x):
			var cell := Vector2i(x, y)
			if grid.is_walkable(cell):
				walkable_cells.append(cell)
	var path_grid := PathGrid.new(walkable_cells)

	var blocked: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in grid.occupied_cells():
		blocked[cell] = true

	# Warmup pass so method caches are populated before timing.
	var warmup_stops: Dictionary[Vector2i, bool] = blocked.duplicate()
	warmup_stops.erase(unit_cells[0])
	var _warmup_reach := path_grid.reachable(unit_cells[0], BENCH_MOVE_RANGE, warmup_stops)

	var total_flood_us: int = 0
	var max_burst_us: int = 0
	var last_reach_count: int = 0
	for _round: int in BENCH_BURST_ROUNDS:
		var burst_start_us: int = Time.get_ticks_usec()
		for origin: Vector2i in unit_cells:
			var stops: Dictionary[Vector2i, bool] = blocked.duplicate()
			stops.erase(origin)
			var reach := path_grid.reachable(origin, BENCH_MOVE_RANGE, stops)
			last_reach_count = reach.size()
		var burst_us: int = Time.get_ticks_usec() - burst_start_us
		total_flood_us += burst_us
		if burst_us > max_burst_us:
			max_burst_us = burst_us

	var avg_burst_ms: float = float(total_flood_us) / (float(BENCH_BURST_ROUNDS) * 1000.0)
	var avg_flood_ms: float = avg_burst_ms / float(unit_cells.size())
	var max_burst_ms: float = float(max_burst_us) / 1000.0
	_expect(last_reach_count > 0, "40x40 PathGrid.reachable() returned %d cells for range %d" % [last_reach_count, BENCH_MOVE_RANGE])
	print(
		"  [Benchmark] PathGrid.reachable() (40x40, %d units x range %d, %d rounds) | per_flood_avg_ms=%.3f | burst_avg_ms=%.3f | burst_max_ms=%.3f"
		% [unit_cells.size(), BENCH_MOVE_RANGE, BENCH_BURST_ROUNDS, avg_flood_ms, avg_burst_ms, max_burst_ms]
	)
	_expect(
		avg_flood_ms <= BENCH_FLOOD_BUDGET_MS and avg_flood_ms < FRAME_BUDGET_MS,
		"PathGrid.reachable() per-flood avg %.3f ms <= %.2f ms (frame budget %.2f ms)" % [avg_flood_ms, BENCH_FLOOD_BUDGET_MS, FRAME_BUDGET_MS]
	)
	_expect(
		avg_burst_ms <= BENCH_BURST_BUDGET_MS and avg_burst_ms < FRAME_BUDGET_MS,
		"PathGrid.reachable() %d-unit burst avg %.3f ms <= %.2f ms (frame budget %.2f ms)" % [unit_cells.size(), avg_burst_ms, BENCH_BURST_BUDGET_MS, FRAME_BUDGET_MS]
	)

	# GridOverlay large-set rebuild benchmark on the same 40x40 grid.
	var actor_cell := unit_cells[1]
	var hover_cell := Vector2i(23, 21)
	var overlay_stops: Dictionary[Vector2i, bool] = blocked.duplicate()
	overlay_stops.erase(actor_cell)
	var large_reach_dict := path_grid.reachable(actor_cell, BENCH_OVERLAY_RANGE, overlay_stops)
	var reach_cells: Array[Vector2i] = []
	for cell: Vector2i in large_reach_dict.keys():
		reach_cells.append(cell)
	var path_cells := path_grid.path(actor_cell, hover_cell, overlay_stops)

	var overlay := GridOverlay.new()
	add_child(overlay)
	overlay.model = grid
	overlay.show_cells(CombatView.LAYER_REACH, reach_cells, CombatView.COLOR_REACH, CombatView.PRIORITY_REACH)
	overlay.show_cells(CombatView.LAYER_PATH, path_cells, CombatView.COLOR_PATH, CombatView.PRIORITY_PATH)
	overlay.show_cells(CombatView.LAYER_HOVER, [hover_cell] as Array[Vector2i], CombatView.COLOR_HOVER_REACHABLE, CombatView.PRIORITY_HOVER)
	overlay.show_cells(CombatView.LAYER_ACTOR, [actor_cell] as Array[Vector2i], CombatView.COLOR_ACTOR, CombatView.PRIORITY_ACTOR)
	overlay.rebuild()

	var total_rebuild_us: int = 0
	var max_rebuild_us: int = 0
	for _round: int in BENCH_OVERLAY_ROUNDS:
		var rebuild_start_us: int = Time.get_ticks_usec()
		overlay.rebuild()
		var rebuild_us: int = Time.get_ticks_usec() - rebuild_start_us
		total_rebuild_us += rebuild_us
		if rebuild_us > max_rebuild_us:
			max_rebuild_us = rebuild_us

	var avg_rebuild_ms: float = float(total_rebuild_us) / (float(BENCH_OVERLAY_ROUNDS) * 1000.0)
	var max_rebuild_ms: float = float(max_rebuild_us) / 1000.0
	var total_quads: int = reach_cells.size() + path_cells.size() + 2
	print(
		"  [Benchmark] GridOverlay.rebuild() (40x40, reach=%d + path=%d + hover/actor=2, quads=%d, %d rounds) | avg_ms=%.3f | max_ms=%.3f"
		% [reach_cells.size(), path_cells.size(), total_quads, BENCH_OVERLAY_ROUNDS, avg_rebuild_ms, max_rebuild_ms]
	)
	_expect(
		path_cells.size() > 1,
		"40x40 GridOverlay benchmark path has %d cells across wall gap" % path_cells.size()
	)
	_expect(
		overlay.get_child_count() == 0,
		"40x40 GridOverlay has 0 child nodes"
	)
	_expect(overlay.mesh != null, "40x40 GridOverlay built a mesh")
	if overlay.mesh != null:
		var surfaces := overlay.mesh.get_surface_count()
		_expect(
			surfaces >= 1 and surfaces <= MAX_GRID_OVERLAY_SURFACES,
			"40x40 GridOverlay surface count %d <= %d" % [surfaces, MAX_GRID_OVERLAY_SURFACES]
		)
	_expect(
		avg_rebuild_ms <= BENCH_OVERLAY_BUDGET_MS and avg_rebuild_ms < FRAME_BUDGET_MS,
		"40x40 GridOverlay.rebuild() avg %.3f ms <= %.2f ms (frame budget %.2f ms)" % [avg_rebuild_ms, BENCH_OVERLAY_BUDGET_MS, FRAME_BUDGET_MS]
	)

	grid.clear_occupants()
	for unit: Node in occupants:
		unit.free()
	remove_child(overlay)
	overlay.queue_free()
	await get_tree().process_frame
