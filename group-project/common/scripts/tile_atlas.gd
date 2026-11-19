## Builds the floor atlas `FakeGrid` samples, out of the old-prison art pack.
##
## `FakeGrid`'s mesh wants a 2x3 atlas -- two variant columns by three rows, being ground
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


## Built once and handed out again after: decoding the 2080x2208 terrain sheet to pick six
## 32px tiles off it is not work to repeat every time a grid rebuilds.
static var _atlas: ImageTexture = null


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
	return _atlas


static func _sheet(path: String) -> Image:
	var image: Image = (load(path) as Texture2D).get_image()
	image.convert(Image.FORMAT_RGBA8)
	return image
