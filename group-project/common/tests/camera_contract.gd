## Checks the camera contract (board item #17) against a real rendered frame: one cell
## and one one-cell sprite must both measure exactly `IsoMetrics.TILE_PX` artwork
## pixels, with the whole grid landing on the artwork pixel grid.
##
## Run it headless-ish from the project root:
##     godot --path . common/tests/camera_contract.tscn
## It prints the measurements, saves the frame to `user://camera_contract.png` and
## exits non-zero if anything is off.
extends Node

const OUT_PATH := "user://camera_contract.png"

var _failures: int = 0


func _ready() -> void:
	var world: Node = load("res://levels/world.tscn").instantiate()
	# The shipped tileset is flat stone with no cell border, which the pitch check below
	# has nothing to measure against. Swap in the generated art, which exists for exactly
	# this. Set before the node enters the tree, so its own `_ready` picks it up.
	var grid: GridRenderer = world.get_node("GridRenderer")
	grid.measurable_art = true
	# Same reason for the sprites: the archer carries no corner marks and sits inside a
	# padded 64px frame, so `_check_sprites` has nothing to measure off him.
	_use_measurable_art(world)
	add_child(world)
	# Two full frames, so the world is built and drawn before the buffer is read back.
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var image: Image = get_viewport().get_texture().get_image()
	var scale: float = image.get_width() / float(IsoMetrics.VIEW_PX.x)
	print("viewport %dx%d, %.1f device px per artwork px" % [image.get_width(), image.get_height(), scale])

	_check_sprites(image, scale)
	_check_tiles(image, scale)
	_check_risers(image, scale)

	image.save_png(OUT_PATH)
	print("frame saved to ", ProjectSettings.globalize_path(OUT_PATH))
	print("camera contract: ", "FAILED" if _failures > 0 else "ok")
	get_tree().quit(1 if _failures > 0 else 0)


func _expect(label: String, got: float, want: float, unit: String = "artwork px") -> void:
	var ok: bool = absf(got - want) < 0.01
	if not ok:
		_failures += 1
	print("  %s %s: %.2f %s (want %.2f)" % ["ok  " if ok else "FAIL", label, got, unit, want])


## Magenta corner marks bound each placeholder sprite's artwork cell.
func _check_sprites(image: Image, scale: float) -> void:
	print("sprite bounds")
	var clusters: Array[Rect2i] = _mark_clusters(image, scale)
	# Without this the check passes vacuously when nothing renders at all.
	_expect("sprites on screen", clusters.size(), _count_billboards(self), "sprites")
	for bounds: Rect2i in clusters:
		_expect("width", (bounds.size.x + 1) / scale, IsoMetrics.TILE_PX)
		_expect("height", (bounds.size.y + 1) / scale, IsoMetrics.TILE_PX)


## Tile borders are one artwork pixel of a lighter colour at every cell edge.
func _check_tiles(image: Image, scale: float) -> void:
	print("tile pitch")
	var columns: Array[int] = _borders_along(image, roundi(2.5 * IsoMetrics.TILE_PX * scale), true)
	var rows: Array[int] = _borders_along(image, roundi(1.5 * IsoMetrics.TILE_PX * scale), false)
	_expect("horizontal", _pitch(columns, scale), IsoMetrics.TILE_PX)
	_expect("vertical", _pitch(rows, scale), IsoMetrics.TILE_PX)
	# A full screenful of cells, with none left over.
	_expect("cells across", columns.size() - 1, IsoMetrics.VIEW_TILES.x, "cells")
	_expect("cells down", rows.size() - 1, IsoMetrics.VIEW_TILES.y, "cells")


## Spacing between tile borders, ignoring the first gap: the tile at the screen edge has
## no neighbour, so its shared border is half as wide and its gap reads one pixel short.
func _pitch(borders: Array[int], scale: float) -> float:
	if borders.size() < 3:
		return 0.0
	return (borders[borders.size() - 1] - borders[1]) / float(borders.size() - 2) / scale


func _borders_along(image: Image, fixed: int, horizontal: bool) -> Array[int]:
	var found: Array[int] = []
	var length: int = image.get_width() if horizontal else image.get_height()
	var previous := false
	for i: int in length:
		var p: Vector2i = Vector2i(i, fixed) if horizontal else Vector2i(fixed, i)
		var c: Color = image.get_pixel(p.x, p.y)
		# Lighter than either tile base, darker than anything on a sprite.
		var is_border: bool = c.g > 0.45 and c.r < 0.45
		if is_border and not previous:
			found.append(i)
		previous = is_border
	return found


## Riser walls are one cell tall, so a raised tile's artwork is exactly 2x1: a 32px
## top face with a 32px wall under it.
func _check_risers(image: Image, scale: float) -> void:
	print("riser wall")
	var column: int = roundi(13.5 * IsoMetrics.TILE_PX * scale)
	var longest: int = 0
	var run: int = 0
	for y: int in image.get_height():
		var c: Color = image.get_pixel(column, y)
		# The wall is the floor stone in shadow: darker than any top face.
		if c.g < 0.25 and c.r < 0.15 and c.b < 0.2:
			run += 1
			longest = maxi(longest, run)
		else:
			run = 0
	_expect("height", longest / scale, IsoMetrics.TILE_PX)


## Puts every billboard under `node` back on `FakeArt`'s one-cell marked character.
func _use_measurable_art(node: Node) -> void:
	if node is Billboard:
		(node as Billboard).use_measurable_art()
	for child: Node in node.get_children():
		_use_measurable_art(child)


func _count_billboards(node: Node) -> int:
	var total: int = 1 if node is Billboard else 0
	for child: Node in node.get_children():
		total += _count_billboards(child)
	return total


func _mark_clusters(image: Image, scale: float) -> Array[Rect2i]:
	var clusters: Array[Rect2i] = []
	for y: int in image.get_height():
		for x: int in image.get_width():
			var c: Color = image.get_pixel(x, y)
			if not (c.r > 0.9 and c.g < 0.2 and c.b > 0.9):
				continue
			var point := Vector2i(x, y)
			var merged := false
			for i: int in clusters.size():
				if clusters[i].grow(roundi(IsoMetrics.TILE_PX * 2 * scale)).has_point(point):
					clusters[i] = clusters[i].expand(point)
					merged = true
					break
			if not merged:
				clusters.append(Rect2i(point, Vector2i.ZERO))
	return clusters
