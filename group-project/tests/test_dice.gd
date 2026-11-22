extends SceneTree
## Headless checks for the dice art and roll overlay, exits with 1 when any check fails
## Run from the repo root: godot --headless --path group-project --script res://tests/test_dice.gd

const STATS: Array[StringName] = [&"", &"STR", &"DEX", &"INT"]

var _failures := 0


func _initialize() -> void:
	_test_every_face_draws()
	_test_faces_differ()
	_test_numbers_clear_front_face()
	_test_flash_hides_number()
	_test_label_sizes()
	await _test_play_returns_total()
	await _test_single_die_without_modifier()
	await _test_reduced_motion_returns_total()
	print("Dice tests: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	quit(1 if _failures > 0 else 0)


func _check(passed: bool, label: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + label)


func _test_every_face_draws() -> void:
	for stat in STATS:
		for face in range(1, 21):
			var image := DieArt.image(face, stat)
			var label := "%s face %d" % [stat, face]
			_check(image.get_size() == DieArt.SIZE, label + " has the die image size")
			_check(image.get_pixel(0, 0).a == 0.0, label + " leaves the corner transparent")
			_check(image.get_pixel(int(DieArt.CENTER.x), 8).a == 1.0, label + " fills the body")


func _test_faces_differ() -> void:
	var seen := {}
	for face in range(1, 21):
		seen[DieArt.image(face, &"DEX").get_data()] = true
	_check(seen.size() == 20, "all 20 faces look different")


func _test_numbers_clear_front_face() -> void:
	var front := PackedVector2Array(DieArt.FRONT)
	var colors := DieArt.palette(&"STR")
	for face in range(1, 21):
		var image := DieArt.image(face, &"STR")
		var origin := DieArt.number_origin(str(face))
		var clear := true
		# Scan only the number and its shadow, since the shadow tone also colors the deepest outer facet
		for y in range(origin.y, origin.y + DieArt.DIGIT_HEIGHT + 1):
			for x in range(origin.x, origin.x + str(face).length() * 6 + 1):
				var pixel := image.get_pixel(x, y)
				if not (pixel.is_equal_approx(colors.ink) or pixel.is_equal_approx(colors.ink_shadow)):
					continue
				for offset: Vector2 in [Vector2.ZERO, Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
					clear = clear and Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5) + offset, front)
		_check(clear, "face %d keeps 1px of front face around every number pixel" % face)


func _test_flash_hides_number() -> void:
	var image := DieArt.image(18, &"INT", true)
	var ink: Color = DieArt.palette(&"INT").ink
	var has_ink := false
	for y in image.get_height():
		for x in image.get_width():
			has_ink = has_ink or image.get_pixel(x, y).is_equal_approx(ink)
	_check(not has_ink, "flash frame has no number")
	_check(image.get_pixel(int(DieArt.CENTER.x), int(DieArt.CENTER.y)).is_equal_approx(DieArt.FLASH), "flash frame body is white")


func _test_label_sizes() -> void:
	_check(PixelFont.measure("10") == Vector2i(7, 5), "two digits are 7x5 at scale 1")
	_check(PixelFont.measure("+3", 3) == Vector2i(21, 15), "scale 3 triples every glyph pixel")
	var colors: Array[Color] = [Color.WHITE, Color.WHITE]
	var chip := PixelFont.label(PackedStringArray(["+3", "STR"]), colors, PackedInt32Array([3, 2]), Color.BLACK)
	# Widest line is STR at 22 plus outline, 15 + gap 2 + 10 tall plus outline
	_check(chip.get_size() == Vector2(24, 29), "two-line label is sized to its widest line plus outline")


func _rolled(sides: int, faces: Array[int], modifier := 0, stat: StringName = &"", reduced := false) -> int:
	var dice := DiceOverlay.new()
	dice.time_scale = 0.02
	dice.reduced_motion = reduced
	root.add_child(dice)
	var total := await dice.play(Roll.new(sides, faces, modifier, stat))
	_check(not dice.visible, "overlay hides itself once the roll resolves")
	dice.queue_free()
	return total


func _test_play_returns_total() -> void:
	_check(await _rolled(6, [4, 3], 3, &"STR") == 10, "2d6 rolling 4 and 3 plus 3 totals 10")
	_check(await _rolled(6, [1, 2, 3, 4, 5, 6, 1, 2], -1, &"INT") == 23, "8d6 with a negative modifier totals 23")


func _test_single_die_without_modifier() -> void:
	_check(await _rolled(20, [17]) == 17, "a lone d20 with nothing added totals its face")


func _test_reduced_motion_returns_total() -> void:
	_check(await _rolled(10, [7], 2, &"INT", true) == 9, "reduced motion still resolves the roll")
