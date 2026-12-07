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
## Straight brick spans. The adjacent art contains arch fragments that repeat as dark
## diagonal cutouts when copied onto wall tops.
const RAISED: Array[Vector2i] = [Vector2i(29, 33), Vector2i(35, 33)]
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
	for y in range(0, atlas.get_height(), px):
		for x in range(0, atlas.get_width(), px):
			_bake_tile(atlas, surface, Vector2i(x, y), px)
	return surface


static func _bake_tile(atlas: Image, surface: Image, origin: Vector2i, px: int) -> void:
	var luma := PackedFloat32Array()
	luma.resize(px * px)
	var low := 1.0
	var high := 0.0
	for y in px:
		for x in px:
			var value := atlas.get_pixelv(origin + Vector2i(x, y)).get_luminance()
			luma[y * px + x] = value
			low = minf(low, value)
			high = maxf(high, value)
	# The blue-gray source has a narrow luminance range. Keep its mortar relief legible
	# without dividing by tiny differences in near-flat tiles or making steep ridges.
	var contrast := maxf(high - low, 0.18)
	for y in px:
		var above := maxi(y - 1, 0)
		var below := mini(y + 1, px - 1)
		for x in px:
			var before := maxi(x - 1, 0)
			var after := mini(x + 1, px - 1)
			var dx := (luma[y * px + after] - luma[y * px + before]) / float(after - before)
			var dy := (luma[below * px + x] - luma[above * px + x]) / float(below - above)
			var slope := (Vector2(dx, dy) * (0.95 / contrast)).limit_length(0.6)
			var normal := Vector3(-slope.x, -slope.y, 1.0).normalized()
			var value := luma[y * px + x]
			var relative_luma := (value - low) / contrast
			var roughness := clampf(0.9 - 0.18 * value - 0.16 * relative_luma
					+ 0.07 * slope.length(), 0.55, 0.95)
			surface.set_pixelv(origin + Vector2i(x, y), Color(
				normal.x * 0.5 + 0.5, normal.y * 0.5 + 0.5, normal.z * 0.5 + 0.5, roughness))


static func _sheet(path: String) -> Image:
	var image: Image = (load(path) as Texture2D).get_image()
	image.convert(Image.FORMAT_RGBA8)
	return image
