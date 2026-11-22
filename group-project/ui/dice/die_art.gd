class_name DieArt
extends RefCounted
## Pixel-art d20 faces built in code, one shape for every roll so dice read the same everywhere
## The rules still roll any die size, only the drawing is always a d20

## Body fits a pointy-top hexagon of radius 17 around CENTER, with a 1px outline margin and a spare bottom row
const SIZE := Vector2i(34, 38)
const CENTER := Vector2(17, 18)
const RADIUS := 17.0
## Front face, the upward triangle the number sits on
const FRONT := [Vector2(17, 5), Vector2(28.5, 25), Vector2(5.5, 25)]
## Highlight streak on the upper-left facet, running along its top edge where the light lands
const GLINT: Array[Vector2i] = [Vector2i(6, 11), Vector2i(7, 11), Vector2i(8, 10), Vector2i(9, 10)]
const FLASH := Color("ffffff")
const DIGIT_HEIGHT := 7
## 5x7 face digits, larger than the label font so a two-digit face still reads at a glance
const DIGITS := {
	"0": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
	"1": ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
	"2": [".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"],
	"3": ["####.", "....#", "....#", ".###.", "....#", "....#", "####."],
	"4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."],
	"5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."],
	"6": [".###.", "#....", "#....", "####.", "#...#", "#...#", ".###."],
	"7": ["#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."],
	"8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
	"9": [".###.", "#...#", "#...#", ".####", "....#", "....#", ".###."],
}
## Tones per stat that feeds the roll, lit from the top-left: glint, light, base, mid, dark, deep
## Highlights lean warm and shadows lean cool so the facets read as a solid rather than a flat tint
const PALETTES := {
	&"": {
		"glint": Color("ffffff"), "light": Color("fff3d6"), "base": Color("e7d3a7"), "mid": Color("cdb486"),
		"dark": Color("a88c62"), "deep": Color("7c6346"), "outline": Color("241816"),
		"ink": Color("3a2621"), "ink_shadow": Color("fff3d6"),
	},
	&"STR": {
		"glint": Color("ffd9c7"), "light": Color("ef7a64"), "base": Color("c9393f"), "mid": Color("a2283b"),
		"dark": Color("7a1d36"), "deep": Color("521430"), "outline": Color("1f0a14"),
		"ink": Color("fff1dc"), "ink_shadow": Color("521430"),
	},
	&"DEX": {
		"glint": Color("e6ffd1"), "light": Color("8ee08a"), "base": Color("45a868"), "mid": Color("2f8458"),
		"dark": Color("22614a"), "deep": Color("18433a"), "outline": Color("0b1d18"),
		"ink": Color("fff1dc"), "ink_shadow": Color("18433a"),
	},
	&"INT": {
		"glint": Color("f1e6ff"), "light": Color("b6a3ff"), "base": Color("7a5fe0"), "mid": Color("5f45bf"),
		"dark": Color("48329a"), "deep": Color("2f2170"), "outline": Color("130c2e"),
		"ink": Color("fff1dc"), "ink_shadow": Color("2f2170"),
	},
}

static var _cache: Dictionary = {}
static var _facets: Array = []


static func palette(stat: StringName) -> Dictionary:
	return PALETTES.get(stat, PALETTES[&""])


## Cached texture of one face, flash for the white impact frame with no number
static func texture(face: int, stat: StringName, flash := false) -> ImageTexture:
	var key := "%d/%s/%s" % [face, stat, flash]
	if not _cache.has(key):
		_cache[key] = ImageTexture.create_from_image(image(face, stat, flash))
	return _cache[key]


static func image(face: int, stat: StringName, flash := false) -> Image:
	var colors := palette(stat)
	var result := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	var body := hexagon()
	for y in SIZE.y:
		for x in SIZE.x:
			if _inside(body, x, y):
				result.set_pixel(x, y, FLASH if flash else colors[_tone(x, y)])
			elif _touches(body, x, y):
				result.set_pixel(x, y, colors.outline)
	if flash:
		return result
	for pixel in GLINT:
		result.set_pixel(pixel.x, pixel.y, colors.glint)
	_stamp_number(result, str(face), colors)
	return result


static func hexagon() -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 6:
		points.append(CENTER + Vector2.from_angle(-PI / 2.0 + TAU * i / 6.0) * RADIUS)
	return points


## Top-left of the face number, centered together with its shadow on the front face's roomiest band
static func number_origin(text: String) -> Vector2i:
	var width_with_shadow := text.length() * 6
	return Vector2i(roundi(CENTER.x - width_with_shadow / 2.0), 16)


static func _stamp_number(image: Image, text: String, colors: Dictionary) -> void:
	var origin := number_origin(text)
	# Shadow pass first, one pixel down-right, so the number looks raised off the face
	for pass_offset: Vector2i in [Vector2i(1, 1), Vector2i.ZERO]:
		var color: Color = colors.ink_shadow if pass_offset != Vector2i.ZERO else colors.ink
		var x := origin.x + pass_offset.x
		for character in text:
			var rows: Array = DIGITS[character]
			for row in DIGIT_HEIGHT:
				var line: String = rows[row]
				for column in line.length():
					if line[column] == "#":
						image.set_pixel(x + column, origin.y + pass_offset.y + row, color)
			x += 6


static func _inside(polygon: PackedVector2Array, x: int, y: int) -> bool:
	return Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), polygon)


static func _touches(polygon: PackedVector2Array, x: int, y: int) -> bool:
	for offset: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if _inside(polygon, x + offset.x, y + offset.y):
			return true
	return false


## Tone of the facet covering a pixel: the front face plus the 3 faces sharing its edges and 6 corner faces
static func _tone(x: int, y: int) -> String:
	if _facets.is_empty():
		var hex := hexagon()
		var top: Vector2 = FRONT[0]
		var right: Vector2 = FRONT[1]
		var left: Vector2 = FRONT[2]
		# Hexagon corners clockwise from the top: 0 top, 1 upper right, 2 lower right, 3 bottom, 4 lower left, 5 upper left
		_facets = [
			[PackedVector2Array([top, right, left]), "base"],
			[PackedVector2Array([top, left, hex[5]]), "light"],
			[PackedVector2Array([top, right, hex[1]]), "mid"],
			[PackedVector2Array([right, left, hex[3]]), "dark"],
			[PackedVector2Array([hex[5], top, hex[0]]), "light"],
			[PackedVector2Array([hex[0], top, hex[1]]), "base"],
			[PackedVector2Array([hex[1], right, hex[2]]), "dark"],
			[PackedVector2Array([hex[2], right, hex[3]]), "deep"],
			[PackedVector2Array([hex[3], left, hex[4]]), "mid"],
			[PackedVector2Array([hex[4], left, hex[5]]), "base"],
		]
	var point := Vector2(x + 0.5, y + 0.5)
	for facet in _facets:
		if Geometry2D.is_point_in_polygon(point, facet[0]):
			return facet[1]
	# Pixels on a shared edge fall in no facet, so they take the front face tone
	return "base"
