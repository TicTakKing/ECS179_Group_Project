## Builds the floor atlas `FakeGrid` samples, out of the programmer-art ground sheet.
##
## The sheet is one row of 32x32 tiles: three stone shades, each as a plain and a cracked
## variant, then two brown ones. `FakeGrid`'s mesh wants a 2x3 atlas -- two variant columns
## by three rows, being ground top, raised-cell top and wall side -- so this picks six tiles
## out of the strip and lays them out that way. Remapping the mesh's UVs to the strip
## instead would be wasted work: the real tileset will not be a strip either.
##
## Stand-in, like everything else pointing at #10. When real floors land, this and the
## sheet go with `FakeGrid`.
class_name TileAtlas
extends Object

const SHEET: String = "res://common/assets/tiles/ground_tiles.png"

## Sheet indices for the [plain, cracked] pair in each atlas row.
const GROUND: Array[int] = [2, 3]  ## Mid stone, the ordinary floor.
const RAISED: Array[int] = [4, 5]  ## Light stone, so a raised cell reads as built rather
                                   ## than as floor pushed upward.
const WALL: Array[int] = [0, 1]  ## Dark stone: a riser face is the one surface that is
                                 ## never lit straight on at a fixed 45-degree pitch.


static func build() -> ImageTexture:
	var sheet: Image = (load(SHEET) as Texture2D).get_image()
	sheet.convert(Image.FORMAT_RGBA8)

	var px: int = IsoMetrics.TILE_PX
	var atlas := Image.create(px * 2, px * 3, false, Image.FORMAT_RGBA8)
	var rows: Array[Array] = [GROUND, RAISED, WALL]
	for row: int in rows.size():
		for column: int in 2:
			var index: int = rows[row][column]
			atlas.blit_rect(
				sheet,
				Rect2i(index * px, 0, px, px),
				Vector2i(column * px, row * px))
	return ImageTexture.create_from_image(atlas)
