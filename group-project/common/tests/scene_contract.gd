## Checks the text-scene contract (#66) without opening the editor:
## 1) No `.tscn` or `.tres` file contains an unquoted `#` comment (Godot's text parser does
##    not treat `#` as a comment -- it silently drops the property or `[node]` header on
##    the following line, or fails to parse before a section header).
## 2) Every `.tscn` scene loads cleanly as a `PackedScene`.
## 3) `world.tscn` and `combat.tscn` `SunLight` nodes actually load with single-split
##    shadows (`directional_shadow_mode == 0`), proving the property was not swallowed.
##
## Run from the project root:
##     godot --headless --path . common/tests/scene_contract.tscn
extends Node

const SCAN_SKIPS: Array[String] = [".godot", "addons"]
const LIT_SCENES: Array[String] = [
	"res://levels/world.tscn",
	"res://combat/combat.tscn",
]

var _failures: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_check_scanner_self_test()
	_check_scenes_and_resources()
	_check_sunlight_shadows()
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
		_expect(
			is_equal_approx(sun.shadow_normal_bias, 2.0) and is_equal_approx(sun.shadow_bias, 0.3),
			"%s SunLight shadow biases match scene settings (%.1f, %.1f)"
			% [path, sun.shadow_bias, sun.shadow_normal_bias]
		)
		root.free()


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
