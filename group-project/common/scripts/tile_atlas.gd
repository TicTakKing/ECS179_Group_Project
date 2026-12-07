## Builds the floor atlas `GridRenderer` samples, out of the old-prison art pack, and owns the
## mapping from terrain to the art that draws it.
##
## Keeping that mapping here rather than in `TileType` is deliberate: terrain says what a
## cell *is*, this says what it *looks like*, so swapping or extending the art (more
## variants, autotiled edges keyed on neighbours) touches this file and nothing else.
##
## `GridRenderer`'s mesh wants a 2x3 atlas -- two variant columns by three rows, being ground
## top, raised-cell top and wall side -- so this picks six 32x32 tiles off the pack's
## sheets and lays them out that way. The pack's own sheets are scattered autotile blocks
## with transparent gutters between them, which no mesh is going to index into directly,
## and the pack is 32px on the nose, so `IsoMetrics.TILE_PX` cuts it cleanly.
##
## The floor and a raised cell's own top come off the terrain sheet, and the riser face off
## the wall sheet, so a raised cell reads as a block of the same masonry the walls are
## built from. The pack's literal wall-top tile is not that block's top: it is a flat
## near-black slab, drawn for a 2D game that lights its own walls, and at this pitch it
## reads as a hole in the floor.
class_name TileAtlas
extends Object

const FLOOR_SHEET: String = "res://common/assets/environment/old_prison/tileset_terrain.png"
const WALL_SHEET: String = "res://common/assets/environment/old_prison/wall_2_3_tiles_tall.png"

## Cell coordinates, in 32px cells, of the [plain, variant] pair in each atlas row. Every
## one is an interior tile of its block, with no autotile edge on any side, so the two
## variants sit next to each other without a seam.
const GROUND: Array[Vector2i] = [Vector2i(17, 2), Vector2i(18, 3)]  ## Cobble floor.
const RAISED: Array[Vector2i] = [Vector2i(28, 33), Vector2i(30, 33)]  ## Cut stone blocks,
                                                                      ## bigger than the
                                                                      ## floor's cobbles.
const WALL: Array[Vector2i] = [Vector2i(0, 10), Vector2i(1, 10)]  ## Brick courses, which
                                                                  ## tile left to right.

## Atlas rows, top to bottom, and the layout they sit in.
const ROW_GROUND: int = 0
const ROW_RAISED_TOP: int = 1
const ROW_SIDE: int = 2
const COLUMNS: int = 2
const ROWS: int = 3

## Which row draws the top face of each drawn terrain. Riser faces are always `ROW_SIDE`.
const TOP_ROW: Dictionary = {
	TileType.Id.FLOOR: ROW_GROUND,
	TileType.Id.WALL: ROW_RAISED_TOP,
}


## The atlas row for a terrain's top face.
static func top_row(terrain: int) -> int:
	return TOP_ROW.get(terrain, ROW_GROUND)


## Which variant column a cell draws. Alternates in a checkerboard across the floor so
## neighbouring tiles break up repetition; any richer pick (random, autotiled on `GridModel`
## neighbours) belongs here.
static func variant(cell: Vector2i) -> int:
	return posmod(cell.x + cell.y, COLUMNS)


## UV rectangle of one atlas cell, for a mesh to map a face onto.
static func uv_rect(row: int, column: int) -> Rect2:
	var cell_size := Vector2(1.0 / COLUMNS, 1.0 / ROWS)
	return Rect2(Vector2(column, row) * cell_size, cell_size)


## Built once and handed out again after: decoding the 2080x2208 terrain sheet to pick six
## 32px tiles off it is not work to repeat every time a grid rebuilds.
static var _atlas: ImageTexture = null
static var _surface_atlas: ImageTexture = null


static func build() -> ImageTexture:
	if _atlas != null:
		return _atlas

	var floor_sheet: Image = _sheet(FLOOR_SHEET)
	var wall_sheet: Image = _sheet(WALL_SHEET)

	var px: int = IsoMetrics.TILE_PX
	var atlas := Image.create(px * 2, px * 3, false, Image.FORMAT_RGBA8)
	var rows: Array[Array] = [
		[floor_sheet, GROUND], [floor_sheet, RAISED], [wall_sheet, WALL],
	]
	for row: int in rows.size():
		var sheet: Image = rows[row][0]
		var cells: Array[Vector2i] = rows[row][1]
		for column: int in 2:
			atlas.blit_rect(
				sheet,
				Rect2i(cells[column] * px, Vector2i(px, px)),
				Vector2i(column * px, row * px))
	_atlas = ImageTexture.create_from_image(atlas)
	_surface_atlas = ImageTexture.create_from_image(_surface_data(atlas))
	return _atlas


## RGB contains a tangent-space normal and A contains roughness. Both are linear data.
static func build_surface() -> ImageTexture:
	build()
	return _surface_atlas


static func _surface_data(atlas: Image) -> Image:
	var surface := Image.create(atlas.get_width(), atlas.get_height(), false, Image.FORMAT_RGBA8)
	var px := IsoMetrics.TILE_PX
	for y in atlas.get_height():
		var top := y - y % px
		var above := maxi(y - 1, top)
		var below := mini(y + 1, top + px - 1)
		for x in atlas.get_width():
			var left := x - x % px
			var before := maxi(x - 1, left)
			var after := mini(x + 1, left + px - 1)
			var delta_x := _brightness(atlas.get_pixel(after, y)) - _brightness(atlas.get_pixel(before, y))
			var delta_y := _brightness(atlas.get_pixel(x, below)) - _brightness(atlas.get_pixel(x, above))
			var slope := Vector2(delta_x / float(after - before), delta_y / float(below - above))
			# Light pixels protrude a little. The broad, low-strength reflection keeps stone matte.
			var normal := Vector3(-slope.x * 2.0, -slope.y * 2.0, 1.0).normalized()
			var brightness := _brightness(atlas.get_pixel(x, y))
			var roughness := clampf(0.9 - 0.32 * brightness + 0.12 * slope.length(), 0.55, 0.95)
			surface.set_pixel(x, y, Color(
				normal.x * 0.5 + 0.5, normal.y * 0.5 + 0.5, normal.z * 0.5 + 0.5, roughness))
	return surface


static func _brightness(color: Color) -> float:
	return color.r * 0.2126 + color.g * 0.7152 + color.b * 0.0722


static func _sheet(path: String) -> Image:
	var image: Image = (load(path) as Texture2D).get_image()
	image.convert(Image.FORMAT_RGBA8)
	return image
