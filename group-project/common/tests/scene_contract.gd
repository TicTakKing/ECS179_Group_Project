## Checks the text-scene contract (#66) and world material contract (#87) without opening
## the editor:
## 1) No `.tscn` or `.tres` file contains an unquoted `#` comment (Godot's text parser does
##    not treat `#` as a comment -- it silently drops the property or `[node]` header on
##    the following line, or fails to parse before a section header).
## 2) Every `.tscn` scene loads cleanly as a `PackedScene`.
## 3) `world.tscn` and `combat.tscn` `SunLight` nodes actually load with single-split
##    shadows (`directional_shadow_mode == 0`), proving the property was not swallowed.
## 4) Shipped 3D scenes (`main.tscn`, `world.tscn`, `combat.tscn`, `Character.tscn`) carry no
##    `StandardMaterial3D`, `ORMMaterial3D`, or `Label3D`, and every `ShaderMaterial` on a 3D
##    node uses `iso_stretch.gdshaderinc` or `iso_clip(`.
##
## Run from the project root:
##     godot --headless --path . common/tests/scene_contract.tscn
extends Node

const SCAN_SKIPS: Array[String] = [".godot", "addons"]
const LIT_SCENES: Array[String] = [
	"res://levels/world.tscn",
	"res://combat/combat.tscn",
]
const WORLD_MATERIAL_SCENES: Array[String] = [
	"res://common/scenes/main.tscn",
	"res://levels/world.tscn",
	"res://combat/combat.tscn",
	"res://entities/Character.tscn",
]

var _failures: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_check_scanner_self_test()
	_check_scenes_and_resources()
	_check_sunlight_shadows()
	_check_world_materials_self_test()
	await _check_world_materials()
	if _failures == 0:
		print("scene contract: all checks passed")
	else:
		printerr("scene contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


## Proves the scanner neither flags `#` inside string literals (such as hex colors) nor
## misses standalone or trailing `#` comments.
func _check_scanner_self_test() -> void:
	print("-- comment scanner self-test")
	var quoted_hex := "color_hex = \"#ffffff\"\nescaped = \"ok\\\"#still_quoted\"\n"
	_expect(
		find_unquoted_hashes(quoted_hex).is_empty(),
		"quoted # literals are ignored"
	)
	var multiline_quoted := "text = \"line one\n# heading inside string\nline three\"\n"
	_expect(
		find_unquoted_hashes(multiline_quoted).is_empty(),
		"multiline quoted # literals are ignored"
	)
	var standalone := "[node name=\"SunLight\" type=\"DirectionalLight3D\"]\n# comment\ndirectional_shadow_mode = 0\n"
	_expect(
		find_unquoted_hashes(standalone) == [2],
		"standalone # line is caught at its line number"
	)
	var inline := "directional_shadow_mode = 0 # inline\nshadow_enabled = true\n"
	_expect(
		find_unquoted_hashes(inline) == [1],
		"inline unquoted # is caught at its line number"
	)


func _check_scenes_and_resources() -> void:
	print("-- .tscn / .tres comment scan and scene parse")
	var paths: Array[String] = []
	_collect_text_files("res://", paths)
	paths.sort()
	var scene_count: int = 0
	var resource_count: int = 0
	var comment_offenders: Array[String] = []
	var parse_offenders: Array[String] = []

	for path: String in paths:
		if path.ends_with(".tscn"):
			scene_count += 1
		else:
			resource_count += 1
		var text: String = FileAccess.get_file_as_string(path)
		if text == "":
			_fail("cannot read %s" % path)
			continue
		for line_number: int in find_unquoted_hashes(text):
			comment_offenders.append("%s:%d" % [path, line_number])
		if path.ends_with(".tscn"):
			var packed := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
			if packed == null:
				parse_offenders.append(path)

	for offender: String in comment_offenders:
		_fail("unquoted '#' in %s (swallows next line or breaks parsing)" % offender)
	for offender: String in parse_offenders:
		_fail("scene fails to parse as PackedScene: %s" % offender)

	_expect(scene_count > 0 and resource_count > 0,
		"scanned %d .tscn and %d .tres file(s)" % [scene_count, resource_count])
	if comment_offenders.is_empty():
		print("  ok: zero unquoted # comments across all .tscn and .tres files")
	if parse_offenders.is_empty():
		print("  ok: all %d .tscn scene(s) parse cleanly" % scene_count)


func _check_sunlight_shadows() -> void:
	print("-- SunLight directional_shadow_mode")
	for path: String in LIT_SCENES:
		var packed := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		if packed == null:
			_fail("cannot load %s" % path)
			continue
		var root: Node = packed.instantiate()
		if root == null:
			_fail("cannot instantiate %s" % path)
			continue
		var sun := root.get_node_or_null(^"SunLight") as DirectionalLight3D
		if sun == null:
			_fail("%s has no DirectionalLight3D named SunLight" % path)
			root.free()
			continue
		_expect(sun.shadow_enabled, "%s SunLight enables shadows" % path)
		_expect(
			sun.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL,
			"%s SunLight uses single-split SHADOW_ORTHOGONAL (0), got %d"
			% [path, sun.directional_shadow_mode]
		)
		_expect(
			is_equal_approx(sun.directional_shadow_max_distance, 64.0),
			"%s SunLight directional_shadow_max_distance is 64.0 (got %.1f)"
			% [path, sun.directional_shadow_max_distance]
		)
		# The shadow pass uses unstretched clip space, so depth bias can use Godot's default.
		_expect(
			is_equal_approx(sun.shadow_normal_bias, 2.0) and is_equal_approx(sun.shadow_bias, 0.03),
			"%s SunLight uses 0.03 depth bias and 2.0 normal bias (got %.2f, %.1f)"
			% [path, sun.shadow_bias, sun.shadow_normal_bias]
		)
		root.free()


func _check_world_materials_self_test() -> void:
	print("-- world material audit self-test")
	var host := Node3D.new()
	host.name = &"AuditFixture"

	var std_mesh := MeshInstance3D.new()
	std_mesh.name = &"BadStdOverride"
	std_mesh.material_override = StandardMaterial3D.new()
	host.add_child(std_mesh)

	var orm_box := BoxMesh.new()
	orm_box.material = ORMMaterial3D.new()
	var orm_mesh := MeshInstance3D.new()
	orm_mesh.name = &"BadOrmSurface"
	orm_mesh.mesh = orm_box
	host.add_child(orm_mesh)

	var bad_shader := Shader.new()
	bad_shader.code = "shader_type spatial;\nvoid fragment() { ALBEDO = vec3(1.0); }\n"
	var bad_shader_mat := ShaderMaterial.new()
	bad_shader_mat.shader = bad_shader
	var unstretched := MeshInstance3D.new()
	unstretched.name = &"BadUnstretchedShader"
	unstretched.material_override = bad_shader_mat
	host.add_child(unstretched)

	var gpu := GPUParticles3D.new()
	gpu.name = &"BadParticles"
	var pass_box := BoxMesh.new()
	pass_box.material = StandardMaterial3D.new()
	gpu.draw_passes = 1
	gpu.draw_pass_1 = pass_box
	host.add_child(gpu)

	var label := Label3D.new()
	label.name = &"BadLabel3D"
	host.add_child(label)

	var good_mesh := MeshInstance3D.new()
	good_mesh.name = &"GoodIsoMesh"
	good_mesh.mesh = BoxMesh.new()
	good_mesh.material_override = load("res://common/shaders/iso_mesh.tres")
	host.add_child(good_mesh)

	var stats: Dictionary = {}
	var issues: Array[String] = _collect_world_material_issues(host, true, stats)
	host.free()

	_expect(
		issues.size() == 5,
		"self-test catches all 5 invalid 3D visuals/materials and accepts iso_mesh.tres (got %d)"
		% issues.size()
	)


func _check_world_materials() -> void:
	print("-- shipped 3D scenes world material audit")
	var saved_grid: GridModel = Pathfinder.get_grid()

	for path: String in WORLD_MATERIAL_SCENES:
		var packed := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		if packed == null:
			_fail("cannot load %s" % path)
			continue
		var root: Node = packed.instantiate()
		if root == null:
			_fail("cannot instantiate %s" % path)
			continue

		var seen_issues: Dictionary[String, bool] = {}
		var pre_stats: Dictionary = {}
		for issue: String in _collect_world_material_issues(root, false, pre_stats):
			if not seen_issues.has(issue):
				seen_issues[issue] = true
				_fail("%s (serialized): %s" % [path, issue])

		# Add to the tree so dynamic runtime materials (GridRenderer, GridOverlay,
		# Billboard, UnitMover's SelectionMarker) are built in _ready().
		# `combat.tscn` expects a sibling `InputController` under its parent (`../../InputController`).
		var host: Node = null
		if path == "res://combat/combat.tscn":
			host = Node.new()
			var dummy_input := InputController.new()
			dummy_input.name = &"InputController"
			host.add_child(dummy_input)
			host.add_child(root)
			add_child(host)
		else:
			add_child(root)
		await get_tree().process_frame

		var live_stats: Dictionary = {}
		for issue: String in _collect_world_material_issues(root, true, live_stats):
			if not seen_issues.has(issue):
				seen_issues[issue] = true
				_fail("%s (live): %s" % [path, issue])

		if seen_issues.is_empty():
			print(
				"  ok: %s (%d Node3D, %d ShaderMaterial(s) verified; 0 StandardMaterial3D/ORMMaterial3D/Label3D)"
				% [path, int(live_stats.get("nodes_3d", 0)), int(live_stats.get("shader_materials", 0))]
			)

		if host != null:
			remove_child(host)
			host.queue_free()
		else:
			remove_child(root)
			root.queue_free()
		await get_tree().process_frame

	if Pathfinder.get_grid() != saved_grid:
		EventBus.grid_ready.emit(saved_grid)


## Walks `root` and returns human-readable violations for any `Node3D` descendant that uses
## `Label3D`, `StandardMaterial3D`, `ORMMaterial3D`, or a `ShaderMaterial` lacking
## `iso_stretch.gdshaderinc` / `iso_clip(`.
static func _collect_world_material_issues(
	root: Node,
	is_live: bool,
	stats: Dictionary
) -> Array[String]:
	var issues: Array[String] = []
	stats["nodes_3d"] = 0
	stats["shader_materials"] = 0
	_walk_world_material_node(root, root, is_live, stats, issues)
	return issues


static func _walk_world_material_node(
	root: Node,
	node: Node,
	is_live: bool,
	stats: Dictionary,
	issues: Array[String]
) -> void:
	if node is Node3D:
		stats["nodes_3d"] = int(stats["nodes_3d"]) + 1
		var label_path: String = String(root.get_path_to(node))
		if label_path == ".":
			label_path = node.name

		if node is Label3D:
			issues.append("%s (Label3D) is forbidden in 3D world scenes" % label_path)

		if node is GeometryInstance3D:
			var geo := node as GeometryInstance3D
			_audit_material_slot(
				label_path,
				node.get_class(),
				"material_override",
				geo.material_override,
				stats,
				issues
			)
			_audit_material_slot(
				label_path,
				node.get_class(),
				"material_overlay",
				geo.material_overlay,
				stats,
				issues
			)
			if node is SpriteBase3D and geo.material_override == null:
				issues.append(
					"%s (%s) has no ShaderMaterial material_override (uses unstretched built-in sprite shader)"
					% [label_path, node.get_class()]
				)

		if node is MeshInstance3D:
			var mesh_inst := node as MeshInstance3D
			for idx: int in range(mesh_inst.get_surface_override_material_count()):
				_audit_material_slot(
					label_path,
					node.get_class(),
					"surface_override_material[%d]" % idx,
					mesh_inst.get_surface_override_material(idx),
					stats,
					issues
				)
			if mesh_inst.mesh != null:
				for surface_idx: int in range(mesh_inst.mesh.get_surface_count()):
					var surface_mat: Material = mesh_inst.mesh.surface_get_material(surface_idx)
					_audit_material_slot(
						label_path,
						node.get_class(),
						"mesh surface %d" % surface_idx,
						surface_mat,
						stats,
						issues
					)
					if is_live and mesh_inst.material_override == null:
						var override_mat: Material = (
							mesh_inst.get_surface_override_material(surface_idx)
							if surface_idx < mesh_inst.get_surface_override_material_count()
							else null
						)
						if override_mat == null and surface_mat == null:
							issues.append(
								"%s (MeshInstance3D) mesh surface %d has no material (falls back to unstretched default)"
								% [label_path, surface_idx]
							)

		if node is MultiMeshInstance3D:
			var mm_inst := node as MultiMeshInstance3D
			if mm_inst.multimesh != null and mm_inst.multimesh.mesh != null:
				_audit_mesh_surfaces(
					label_path,
					node.get_class(),
					"multimesh.mesh",
					mm_inst.multimesh.mesh,
					is_live and mm_inst.material_override == null,
					stats,
					issues
				)

		if node is CPUParticles3D:
			var cpu := node as CPUParticles3D
			if cpu.mesh != null:
				_audit_mesh_surfaces(
					label_path,
					node.get_class(),
					"mesh",
					cpu.mesh,
					is_live and cpu.material_override == null,
					stats,
					issues
				)

		if node is GPUParticles3D:
			var gpu := node as GPUParticles3D
			for pass_idx: int in range(gpu.draw_passes):
				var pass_mesh: Mesh = gpu.get_draw_pass_mesh(pass_idx)
				if pass_mesh != null:
					_audit_mesh_surfaces(
						label_path,
						node.get_class(),
						"draw_pass_%d" % (pass_idx + 1),
						pass_mesh,
						is_live and gpu.material_override == null,
						stats,
						issues
					)

	for child: Node in node.get_children():
		_walk_world_material_node(root, child, is_live, stats, issues)


static func _audit_mesh_surfaces(
	node_path: String,
	node_class: String,
	slot_prefix: String,
	mesh: Mesh,
	require_surface_material: bool,
	stats: Dictionary,
	issues: Array[String]
) -> void:
	for surface_idx: int in range(mesh.get_surface_count()):
		var surface_mat: Material = mesh.surface_get_material(surface_idx)
		_audit_material_slot(
			node_path,
			node_class,
			"%s surface %d" % [slot_prefix, surface_idx],
			surface_mat,
			stats,
			issues
		)
		if require_surface_material and surface_mat == null:
			issues.append(
				"%s (%s) %s surface %d has no material (falls back to unstretched default)"
				% [node_path, node_class, slot_prefix, surface_idx]
			)


static func _audit_material_slot(
	node_path: String,
	node_class: String,
	slot: String,
	material: Material,
	stats: Dictionary,
	issues: Array[String]
) -> void:
	if material == null:
		return
	if material is StandardMaterial3D or material is ORMMaterial3D:
		issues.append(
			"%s (%s) uses %s in %s (must use ShaderMaterial with iso_clip())"
			% [node_path, node_class, material.get_class(), slot]
		)
		return
	if material is ShaderMaterial:
		stats["shader_materials"] = int(stats["shader_materials"]) + 1
		var shader: Shader = (material as ShaderMaterial).shader
		if shader == null:
			issues.append(
				"%s (%s) has ShaderMaterial with null shader in %s"
				% [node_path, node_class, slot]
			)
			return
		if not _shader_uses_iso_stretch(shader):
			issues.append(
				"%s (%s) ShaderMaterial in %s uses '%s' without iso_stretch.gdshaderinc or iso_clip("
				% [node_path, node_class, slot, shader.resource_path]
			)
		return
	issues.append(
		"%s (%s) uses non-ShaderMaterial %s in %s (cannot call iso_clip())"
		% [node_path, node_class, material.get_class(), slot]
	)


static func _shader_uses_iso_stretch(shader: Shader) -> bool:
	if shader == null:
		return false
	var code: String = shader.code
	return code.contains("iso_stretch.gdshaderinc") or code.contains("iso_clip(")


## Returns 1-based line numbers containing an unquoted `#` outside `"..."` string literals.
static func find_unquoted_hashes(text: String) -> Array[int]:
	var hits: Array[int] = []
	var in_string := false
	var escaped := false
	var line_number := 1
	var line_recorded := false
	for i: int in text.length():
		var ch: String = text[i]
		if ch == "\n":
			line_number += 1
			line_recorded = false
			escaped = false
			continue
		if escaped:
			escaped = false
			continue
		if in_string:
			if ch == "\\":
				escaped = true
			elif ch == "\"":
				in_string = false
			continue
		if ch == "\"":
			in_string = true
		elif ch == "#" and not line_recorded:
			hits.append(line_number)
			line_recorded = true
	return hits


func _collect_text_files(dir_path: String, into: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for name: String in dir.get_files():
		if name.ends_with(".tscn") or name.ends_with(".tres"):
			into.append(dir_path.path_join(name))
	for name: String in dir.get_directories():
		var child := dir_path.path_join(name)
		if SCAN_SKIPS.any(func(skip: String) -> bool: return child == "res://".path_join(skip)):
			continue
		_collect_text_files(child, into)
