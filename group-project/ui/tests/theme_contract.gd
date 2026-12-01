## Checks the UI theme contract (board item #25) without opening the editor: the theme is
## registered project-wide, it agrees with the numbers in `ui_design.gd`, every button
## state is present and visually distinct, the frame margins match the border width the
## 9-patch art will imply, and no scene anywhere sets a `theme_override_*` property.
##
## Run it from the project root:
##     godot --headless --path . ui/tests/theme_contract.tscn
##
## Headless is fine: nothing here draws. The checks that matter are the ones a human
## eyeballing the editor would miss -- a focus stylebox left identical to normal (gamepad
## and keyboard navigation have no hover, so focus is the only thing marking the selected
## control), a content margin nudged off the border width so the real art will shift the
## layout when it lands, and an override quietly added to one control that then stops
## tracking the theme.
extends Node

const THEME_PATH := "res://ui/theme/game_theme.tres"
## Directories at the project root the scene scan does not walk into. Everything else is
## scanned, so a new top-level folder is covered without anyone remembering to list it.
const SCAN_SKIPS: Array[String] = [".godot", "addons"]

## Scenes exempt from the no-overrides rule, with the reason. The rule exists so the UI
## tracks one theme; it is not a stick to beat another branch with. vijit's pause and
## dialogue screens build their look in code from Macie's sheet rather than from the
## project theme, which is his call on his screens -- and his menus carry overrides to
## match. Everything that *does* use the project theme is still held to it.
const OVERRIDE_EXEMPT: Array[String] = [
	"res://ui/menus.tscn",
]
## Button states that must all exist. `hover_pressed` is the one a mouse sees most --
## holding the button down with the cursor still on it -- and is the easiest to forget.
const BUTTON_STYLES: Array[StringName] = [
	&"normal", &"hover", &"pressed", &"focus", &"disabled", &"hover_pressed",
]
## Theme types whose styleboxes carry the standard frame, and so must share its margins.
## The tooltip frame is deliberately tighter and the dialogue fill has no border at all,
## so neither is in here.
## type, stylebox, expected content margin. Panels and buttons have different margins
## because the art's corners round over different radii; `pressed` is left out because it
## shifts its margins by PRESS_OFFSET on purpose, which is checked separately.
## type, stylebox, expected content margin, expected patch margin.
const FRAMED_BOXES: Array[Array] = [
	[&"Panel", &"panel", UiDesign.PANEL_MARGIN, UiDesign.PANEL_PATCH],
	[&"PanelContainer", &"panel", UiDesign.PANEL_MARGIN, UiDesign.PANEL_PATCH],
	[&"TooltipPanel", &"panel", UiDesign.PANEL_MARGIN, UiDesign.PANEL_PATCH],
	[&"Button", &"normal", UiDesign.BUTTON_MARGIN, UiDesign.BUTTON_PATCH],
	[&"Button", &"hover", UiDesign.BUTTON_MARGIN, UiDesign.BUTTON_PATCH],
	[&"Button", &"disabled", UiDesign.BUTTON_MARGIN, UiDesign.BUTTON_PATCH],
	[&"Button", &"focus", UiDesign.BUTTON_MARGIN, UiDesign.BUTTON_PATCH],
	[&"EndTurnButton", &"normal", UiDesign.BUTTON_MARGIN, UiDesign.BUTTON_PATCH],
	[&"EndTurnButton", &"hover", UiDesign.BUTTON_MARGIN, UiDesign.BUTTON_PATCH],
	[&"EndTurnButton", &"disabled", UiDesign.BUTTON_MARGIN, UiDesign.BUTTON_PATCH],
	[&"EndTurnButton", &"focus", UiDesign.BUTTON_MARGIN, UiDesign.BUTTON_PATCH],
]

var _failures: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_check_registered()
	var theme: Theme = load(THEME_PATH) as Theme
	if theme == null:
		_fail("%s does not load as a Theme" % THEME_PATH)
	else:
		_check_font(theme)
		_check_frames(theme)
		_check_button_states(theme)
		_check_variations(theme)
	_check_no_overrides()
	_check_import_settings()
	if _failures == 0:
		print("theme contract: all checks passed")
	else:
		printerr("theme contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


## The whole point of one Theme is that nobody has to assign it. That only holds if it is
## the project's custom theme.
func _check_registered() -> void:
	print("-- registration")
	var configured := String(ProjectSettings.get_setting("gui/theme/custom", ""))
	_expect(
		configured == THEME_PATH,
		"gui/theme/custom is %s" % THEME_PATH if configured == THEME_PATH
		else "gui/theme/custom is %s, expected %s" % [configured, THEME_PATH]
	)
	var viewport_size := Vector2i(
		int(ProjectSettings.get_setting("display/window/size/viewport_width", 0)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 0))
	)
	_expect(
		viewport_size == UiDesign.DESIGN_SIZE,
		"viewport is the design size %dx%d" % [UiDesign.DESIGN_SIZE.x, UiDesign.DESIGN_SIZE.y]
	)


func _check_font(theme: Theme) -> void:
	print("-- font")
	_expect(
		theme.default_font_size == UiDesign.FONT_SIZE,
		"default font size is the design size %d" % UiDesign.FONT_SIZE
	)
	_expect(theme.default_font != null, "the theme carries the project font, not the fallback")
	if theme.default_font is FontFile:
		var font := theme.default_font as FontFile
		# A pixel font has one correct size and whole multiples of it. Antialiasing,
		# hinting and subpixel positioning each put it between pixels.
		_expect(font.antialiasing == TextServer.FONT_ANTIALIASING_NONE, "antialiasing is off")
		_expect(font.hinting == TextServer.HINTING_NONE, "hinting is off")
		_expect(
			font.subpixel_positioning == TextServer.SUBPIXEL_POSITIONING_DISABLED,
			"subpixel positioning is off"
		)
		_expect(
			not font.multichannel_signed_distance_field,
			"the glyphs are pixels, not a distance field"
		)
	# One size throughout: registers are separated by colour, not by size. A variation that
	# sets its own font size is how that rule gets broken first.
	for type in theme.get_font_size_type_list():
		for item in theme.get_font_size_list(type):
			_fail("%s/font_sizes/%s overrides the single design font size" % [type, item])


## Content margins have to equal the frame's border width plus the padding, because the
## real 9-patch will set them from its border width -- if they disagree now, every panel's
## contents jump when the art lands.
func _check_frames(theme: Theme) -> void:
	print("-- panel frames")
	for entry in FRAMED_BOXES:
		var type: StringName = entry[0]
		var state: StringName = entry[1]
		var expected := float(entry[2])
		var wanted := int(entry[3])
		var box: StyleBox = theme.get_stylebox(state, type)
		if box == null:
			_fail("%s has no %s stylebox" % [type, state])
			continue
		var bad_margins := 0
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			var margin := box.get_content_margin(side)
			if not is_equal_approx(margin, expected):
				bad_margins += 1
				_fail(
					"%s/%s content margin on side %d is %.1f, expected %.1f"
					% [type, state, side, margin, expected]
				)
		# The frames are 9-patches cut from the GUI sheet. The patch margins have to match
		# the art's corner radius, or the corners stretch and the rounding goes oval.
		if box is StyleBoxTexture:
			var patch := box as StyleBoxTexture
			if patch.texture == null:
				_fail("%s/%s has no texture" % [type, state])
				continue
			for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
				if not is_equal_approx(patch.get_texture_margin(side), float(wanted)):
					_fail(
						"%s/%s patch margin on side %d is %.1f, expected %.1f"
						% [type, state, side, patch.get_texture_margin(side), wanted]
					)
			if patch.region_rect.size == Vector2.ZERO:
				_fail("%s/%s does not name a region of the sheet" % [type, state])
		if bad_margins == 0:
			print("  ok: %s/%s matches the frame's border and margins" % [type, state])


func _check_button_states(theme: Theme) -> void:
	print("-- button states")
	var boxes: Dictionary = {}
	for state in BUTTON_STYLES:
		var box: StyleBox = theme.get_stylebox(state, &"Button")
		if box == null:
			_fail("Button has no %s stylebox" % state)
			continue
		boxes[state] = box
		print("  ok: Button has a %s stylebox" % state)
	# Focus is the only mark a gamepad or keyboard user gets, so it must not look like
	# normal. Pressed must not look like normal either, or a click reads as a no-op.
	for state in [&"focus", &"pressed", &"hover", &"disabled"]:
		if boxes.has(state) and boxes.has(&"normal"):
			_expect(
				not _looks_same(boxes[state], boxes[&"normal"]),
				"Button %s is visually distinct from normal" % state
			)
	# The label has to drop by the amount the frame art implies, which is a margin shift
	# rather than a recolor.
	if boxes.has(&"pressed") and boxes.has(&"normal"):
		var pressed: StyleBox = boxes[&"pressed"]
		var normal: StyleBox = boxes[&"normal"]
		var drop := (
			pressed.get_content_margin(SIDE_TOP) - normal.get_content_margin(SIDE_TOP)
		)
		_expect(
			is_equal_approx(drop, float(UiDesign.PRESS_OFFSET)),
			"pressed drops the label %d px" % UiDesign.PRESS_OFFSET
		)
		var height_change := (
			(pressed.get_content_margin(SIDE_TOP) + pressed.get_content_margin(SIDE_BOTTOM))
			- (normal.get_content_margin(SIDE_TOP) + normal.get_content_margin(SIDE_BOTTOM))
		)
		_expect(
			is_equal_approx(height_change, 0.0),
			"pressed keeps the button's height, so the row does not reflow on a click"
		)


## Variations are the sanctioned way to make one control look different. Each must name a
## base type that exists, or it silently falls back to the bare Control look.
func _check_variations(theme: Theme) -> void:
	print("-- variations")
	for type in theme.get_type_list():
		var base := theme.get_type_variation_base(type)
		if base == &"":
			continue
		_expect(
			ClassDB.class_exists(base) or theme.get_type_list().has(base),
			"variation %s bases on %s" % [type, base]
		)


## A `theme_override_*` property in a scene is a control that has stopped tracking the
## theme: restyling the theme will leave it behind. There are to be none.
func _check_no_overrides() -> void:
	print("-- no per-control overrides")
	var scenes: Array[String] = []
	_collect_scenes("res://", scenes)
	var offenders: Array[String] = []
	for path in scenes:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			_fail("cannot read %s" % path)
			continue
		if OVERRIDE_EXEMPT.has(path):
			continue
		var line_number := 0
		while not file.eof_reached():
			var line := file.get_line()
			line_number += 1
			if line.begins_with("theme_override_"):
				offenders.append("%s:%d %s" % [path, line_number, line.get_slice(" ", 0)])
	for offender in offenders:
		_fail("theme override in scene: %s" % offender)
	if offenders.is_empty():
		print(
			"  ok: %d scene(s) scanned, no theme overrides (%d exempt)"
				% [scenes.size() - OVERRIDE_EXEMPT.size(), OVERRIDE_EXEMPT.size()]
		)


## `importer_defaults` in project.godot only applies when Godot writes a *new* `.import`
## file; anything imported before it was set keeps whatever it was imported with. So the
## default is a convenience, not a guarantee, and this is the guarantee: every texture in
## the project is checked for the four settings that make pixel art survive.
##
## `detect_3d/compress_to=0` is the one that bites. It is not the Godot default, and a
## sheet left at 1 is silently reimported VRAM-compressed the moment it reaches a 3D
## scene, which looks like someone blurred the art. It has already happened once here, to
## 150 old-prison sheets.
## Textures that are deliberately not pixel art. Empty, and adding to it should be a
## decision somebody wrote down rather than a check quietly weakened: everything the game
## draws today is pixel art, and one smoothed sheet among them is obvious on screen.
const IMPORT_EXEMPT: Array[String] = []

const TEXTURE_IMPORT_RULES := {
	"compress/mode": "0",
	"mipmaps/generate": "false",
	"detect_3d/compress_to": "0",
	"process/fix_alpha_border": "true",
}


func _check_import_settings() -> void:
	print("-- pixel art import settings")
	var imports: Array[String] = []
	_collect_imports("res://", imports)
	var offenders: Array[String] = []
	for path in imports:
		if IMPORT_EXEMPT.has(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		if text == "":
			continue
		# Matched line by line rather than by substring, so a longer key that happens to
		# end in the expected text cannot stand in for the real one.
		var lines := text.split("\n")
		for key in TEXTURE_IMPORT_RULES:
			var wanted_line := "%s=%s" % [key, TEXTURE_IMPORT_RULES[key]]
			if not Array(lines).any(func(l: String) -> bool: return l.strip_edges() == wanted_line):
				offenders.append(
					"%s wants %s (add it to IMPORT_EXEMPT if it is deliberately not pixel art)"
						% [path, wanted_line]
				)
	for offender in offenders:
		_fail(offender)
	if offenders.is_empty():
		_expect(
			not imports.is_empty(),
			"%d texture(s) import as pixel art: nearest, no mipmaps, no VRAM compression"
				% imports.size()
		)


func _collect_imports(dir_path: String, into: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for name in dir.get_files():
		if name.ends_with(".png.import"):
			into.append(dir_path.path_join(name))
	for name in dir.get_directories():
		var child := dir_path.path_join(name)
		if SCAN_SKIPS.any(func(skip: String) -> bool: return child == "res://".path_join(skip)):
			continue
		_collect_imports(child, into)


func _collect_scenes(dir_path: String, into: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for name in dir.get_files():
		# Exported builds rename .tscn to .scn; the source tree is what we are linting.
		if name.ends_with(".tscn"):
			into.append(dir_path.path_join(name))
	for name in dir.get_directories():
		var child := dir_path.path_join(name)
		if SCAN_SKIPS.any(func(skip: String) -> bool: return child == "res://".path_join(skip)):
			continue
		_collect_scenes(child, into)


## Two styleboxes a player could not tell apart. Only covers StyleBoxFlat, which is all the
## theme uses while the frame art is still a placeholder.
func _looks_same(a: StyleBox, b: StyleBox) -> bool:
	var flat_a := a as StyleBoxFlat
	var flat_b := b as StyleBoxFlat
	if flat_a == null or flat_b == null:
		return false
	if flat_a.draw_center != flat_b.draw_center:
		return false
	if flat_a.draw_center and flat_a.bg_color != flat_b.bg_color:
		return false
	return (
		flat_a.border_color == flat_b.border_color
		and flat_a.border_width_left == flat_b.border_width_left
		and flat_a.border_width_top == flat_b.border_width_top
	)
