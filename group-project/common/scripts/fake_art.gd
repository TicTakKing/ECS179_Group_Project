## Placeholder artwork, generated at runtime so no stand-in art files end up in the
## repo (real assets are a teammate's job). Everything here is drawn on a 32x32 grid
## to match `IsoMetrics.TILE_PX`.
##
## What still reaches for it, now that the shipped packs are in: `character()` carries magenta
## corner pixels bounding its artwork cell, which is how `common/tests/camera_contract.gd`
## measures sprite bounds off a frame -- the archer has no such marks and sits in a padded
## 64px frame. `tile_atlas()` draws a 1px lighter border on every cell, which
## `common/tests/combat_view_contract.gd` still swaps in for its own frame check; the camera
## contract no longer needs it and measures the real tileset as it ships.
class_name FakeArt
extends Object

const MARK := Color8(255, 0, 255)


## Two tile variants side by side, each 32 wide x 96 tall: the ground's top face in
## the top third, a raised cell's own top face (a different tile, so a block reads as
## built rather than as floor pushed up) in the middle third, and the one-cell riser
## wall in the bottom third.
static func tile_atlas() -> ImageTexture:
	var px: int = IsoMetrics.TILE_PX
	var image := Image.create(px * 2, px * 3, false, Image.FORMAT_RGBA8)
	_draw_ground(image, 0, Color8(63, 107, 74), Color8(93, 143, 107))
	_draw_ground(image, px, Color8(53, 89, 62), Color8(79, 122, 91))
	_draw_wall_top(image, 0, Color8(118, 108, 94), Color8(148, 138, 120))
	_draw_wall_top(image, px, Color8(104, 95, 82), Color8(132, 121, 105))
	_draw_wall_side(image, 0, Color8(63, 107, 74))
	_draw_wall_side(image, px, Color8(53, 89, 62))
	return ImageTexture.create_from_image(image)


## A one-cell tall placeholder character, 32x32.
static func character() -> ImageTexture:
	var px: int = IsoMetrics.TILE_PX
	var image := Image.create(px, px, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))

	var body := Color8(76, 110, 196)
	var trim := Color8(226, 232, 245)
	var line := Color8(20, 24, 40)

	# Rounded body: a column that tapers at the shoulders, filling the cell's width.
	for y: int in range(10, px):
		var inset: int = 11 - mini(y - 10, 5)
		_row(image, inset, px - inset, y, body)
	_row(image, 10, px - 10, px - 4, trim)

	# Head.
	for y: int in range(3, 11):
		var inset: int = 10 + absi(7 - y) / 2
		_row(image, inset, px - inset, y, trim)

	_outline(image, line)
	_corners(image)
	return ImageTexture.create_from_image(image)


## Flat ground: a bordered tile with an off-center pip, so orientation stays readable
## as the camera rotates. Row 0 of the atlas.
static func _draw_ground(image: Image, x0: int, base: Color, border: Color) -> void:
	var px: int = IsoMetrics.TILE_PX
	for y: int in px:
		for x: int in px:
			var edge: bool = x == 0 or y == 0 or x == px - 1 or y == px - 1
			image.set_pixel(x0 + x, y, border if edge else base)
	image.set_pixel(x0 + px / 2, px / 2 - 4, base.darkened(0.4))


## A raised cell's own top face: a different tile from the ground, so a block reads
## as something built rather than as floor that got pushed up. Beveled corners and a
## centered diamond stand in for a capstone. Row 1 of the atlas.
static func _draw_wall_top(image: Image, x0: int, base: Color, border: Color) -> void:
	var px: int = IsoMetrics.TILE_PX
	var y0: int = px
	for y: int in px:
		for x: int in px:
			var bevel: bool = x == 0 or y == 0 or x == px - 1 or y == px - 1
			image.set_pixel(x0 + x, y0 + y, border if bevel else base)
	var center: int = px / 2
	for d: int in range(-3, 4):
		image.set_pixel(x0 + center + d, y0 + center - absi(d), border)
		image.set_pixel(x0 + center + d, y0 + center + absi(d), border)


## Riser wall: the ground stone in shadow, with courses so the step height is
## readable. Row 2 of the atlas.
static func _draw_wall_side(image: Image, x0: int, base: Color) -> void:
	var px: int = IsoMetrics.TILE_PX
	var y0: int = px * 2
	var wall: Color = base.darkened(0.45)
	var course: Color = base.darkened(0.6)
	for y: int in px:
		for x: int in px:
			var on_course: bool = y % 8 == 0 or (x + (y / 8) * 4) % 16 == 0
			image.set_pixel(x0 + x, y0 + y, course if on_course else wall)

static func _row(image: Image, x0: int, x1: int, y: int, color: Color) -> void:
	for x: int in range(maxi(x0, 0), mini(x1, image.get_width())):
		image.set_pixel(x, y, color)


static func _outline(image: Image, color: Color) -> void:
	var w: int = image.get_width()
	var h: int = image.get_height()
	var opaque := PackedByteArray()
	opaque.resize(w * h)
	for y: int in h:
		for x: int in w:
			opaque[y * w + x] = 1 if image.get_pixel(x, y).a > 0.0 else 0
	for y: int in h:
		for x: int in w:
			if opaque[y * w + x] == 1:
				continue
			var touches := false
			for offset: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var n := Vector2i(x, y) + offset
				if n.x >= 0 and n.y >= 0 and n.x < w and n.y < h and opaque[n.y * w + n.x] == 1:
					touches = true
					break
			if touches:
				image.set_pixel(x, y, color)


static func _corners(image: Image) -> void:
	var w: int = image.get_width() - 1
	var h: int = image.get_height() - 1
	for corner: Vector2i in [Vector2i(0, 0), Vector2i(w, 0), Vector2i(0, h), Vector2i(w, h)]:
		image.set_pixel(corner.x, corner.y, MARK)
