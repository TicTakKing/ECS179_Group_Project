class_name PixelFont
extends RefCounted
## Hand-drawn 3x5 glyphs for dice faces and roll labels, so text sits on the same pixel grid as the art

const HEIGHT := 5
const SPACING := 1
const LINE_GAP := 2
const OUTLINE_OFFSETS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
const GLYPHS := {
	"0": ["###", "#.#", "#.#", "#.#", "###"],
	"1": [".#.", "##.", ".#.", ".#.", "###"],
	"2": ["###", "..#", "###", "#..", "###"],
	"3": ["###", "..#", ".##", "..#", "###"],
	"4": ["#.#", "#.#", "###", "..#", "..#"],
	"5": ["###", "#..", "###", "..#", "###"],
	"6": ["###", "#..", "###", "#.#", "###"],
	"7": ["###", "..#", "..#", ".#.", ".#."],
	"8": ["###", "#.#", "###", "#.#", "###"],
	"9": ["###", "#.#", "###", "..#", "###"],
	"+": ["...", ".#.", "###", ".#.", "..."],
	"-": ["...", "...", "###", "...", "..."],
	"=": ["...", "###", "...", "###", "..."],
	"D": ["##.", "#.#", "#.#", "#.#", "##."],
	"E": ["###", "#..", "##.", "#..", "###"],
	"I": ["###", ".#.", ".#.", ".#.", "###"],
	"N": ["#..#", "##.#", "#.##", "#..#", "#..#"],
	"R": ["##.", "#.#", "##.", "#.#", "#.#"],
	"S": [".##", "#..", ".#.", "..#", "##."],
	"T": ["###", ".#.", ".#.", ".#.", ".#."],
	"X": ["#.#", "#.#", ".#.", "#.#", "#.#"],
	" ": ["..", "..", "..", "..", ".."],
}


## Pixel size of text at scale, outline not included
static func measure(text: String, scale := 1) -> Vector2i:
	var width := 0
	for i in text.length():
		width += _glyph(text[i])[0].length() * scale
		if i < text.length() - 1:
			width += SPACING * scale
	return Vector2i(width, HEIGHT * scale)


## Draws text with its top-left at origin, each glyph pixel filling a scale x scale block
static func stamp(image: Image, text: String, origin: Vector2i, color: Color, scale := 1) -> void:
	var x := origin.x
	for character in text:
		var rows := _glyph(character)
		for row in HEIGHT:
			var line: String = rows[row]
			for column in line.length():
				if line[column] == "#":
					image.fill_rect(Rect2i(x + column * scale, origin.y + row * scale, scale, scale), color)
		x += (rows[0].length() + SPACING) * scale


## Lines centered over each other with a 1px outline, line i drawn in colors[i] at scales[i]
static func label(lines: PackedStringArray, colors: Array[Color], scales: PackedInt32Array, outline: Color) -> ImageTexture:
	var width := 0
	var height := -LINE_GAP
	for i in lines.size():
		width = maxi(width, measure(lines[i], scales[i]).x)
		height += HEIGHT * scales[i] + LINE_GAP
	var image := Image.create_empty(width + 2, height + 2, false, Image.FORMAT_RGBA8)
	# Every outline goes down before any fill so a neighbouring line's outline never covers a fill
	for filling in [false, true]:
		var y := 1
		for i in lines.size():
			var origin := Vector2i(1 + floori((width - measure(lines[i], scales[i]).x) / 2.0), y)
			if filling:
				stamp(image, lines[i], origin, colors[i], scales[i])
			else:
				for offset in OUTLINE_OFFSETS:
					stamp(image, lines[i], origin + offset, outline, scales[i])
			y += HEIGHT * scales[i] + LINE_GAP
	return ImageTexture.create_from_image(image)


static func _glyph(character: String) -> Array:
	return GLYPHS.get(character, GLYPHS[" "])
