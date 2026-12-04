## Checks the camera contract (board item #17) against a real rendered frame: one cell
## and one one-cell sprite must both measure exactly `IsoMetrics.TILE_PX` artwork
## pixels, with the whole grid landing on the artwork pixel grid.
##
## Run it from the project root:
##     godot --path . common/tests/camera_contract.tscn
## It prints the measurements, saves the frame to `user://camera_contract.png` and
## exits non-zero if anything is off. Under `--headless` no window exists to render
## into, so it checks the rig's camera configuration, skips the frame readback loudly,
## and exits 0 (non-zero if the rig check fails).
extends Node

const OUT_PATH := "user://camera_contract.png"
## Sample offset (in artwork px) from a tile border pixel into its tile's interior:
## wider than a shared 2px seam, well inside a 32px cell.
const BORDER_STEP_ARTWORK_PX: float = 4.0
const BORDER_CONTRAST_RATIO: float = 1.15
const BORDER_CONTRAST_MIN: float = 0.05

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
	await get_tree().process_frame

	_check_camera(world)

	if DisplayServer.get_name() == "headless":
		print("rendered frame: SKIPPED (headless display cannot draw into a viewport)")
		print("camera contract: ", "FAILED" if _failures > 0 else "SKIPPED (headless)")
		get_tree().quit(1 if _failures > 0 else 0)
		return

	# Two full frames, so the world is built and drawn before the buffer is read back.
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var frame: Dictionary = _capture_frame()
	if frame.is_empty():
		print("camera contract: FAILED")
		get_tree().quit(1)
		return
	var image: Image = frame["image"]
	var scale: float = frame["scale"]
	print("viewport %dx%d, %.1f device px per artwork px" % [image.get_width(), image.get_height(), scale])

	_check_sprites(image, scale)
	_check_tiles(image, scale)
	_check_risers(image, scale)

	image.save_png(OUT_PATH)
	print("frame saved to ", ProjectSettings.globalize_path(OUT_PATH))
	print("camera contract: ", "FAILED" if _failures > 0 else "ok")
	get_tree().quit(1 if _failures > 0 else 0)


## Verifies the rig configures its Camera3D from `IsoMetrics` rather than editor defaults.
## Runs both headless and windowed so `--headless` still catches rig regressions.
func _check_camera(world: Node) -> void:
	print("camera rig")
	var camera := world.get_node_or_null(^"CameraRig/Camera3D") as Camera3D
	if camera == null:
		_failures += 1
		printerr("  FAIL CameraRig/Camera3D missing")
		return
	_expect("projection (orthogonal)", camera.projection, Camera3D.PROJECTION_ORTHOGONAL, "enum")
	_expect("keep_aspect (keep width)", camera.keep_aspect, Camera3D.KEEP_WIDTH, "enum")
	_expect("ortho width", camera.size, IsoMetrics.ORTHO_WIDTH, "world units")
	_expect("pitch", -rad_to_deg(camera.rotation.x), IsoMetrics.PITCH_DEG, "deg")


## Reads back the rendered viewport image and checks that its aspect matches `IsoMetrics.VIEW_PX`.
func _capture_frame() -> Dictionary:
	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		_failures += 1
		printerr("  FAIL rendered frame: viewport returned an empty image")
		return {}
	var scale_x: float = image.get_width() / float(IsoMetrics.VIEW_PX.x)
	var scale_y: float = image.get_height() / float(IsoMetrics.VIEW_PX.y)
	if scale_x <= 0.0 or not is_equal_approx(scale_x, scale_y):
		_failures += 1
		printerr("  FAIL viewport aspect %dx%d does not match %dx%d" % [
			image.get_width(), image.get_height(), IsoMetrics.VIEW_PX.x, IsoMetrics.VIEW_PX.y,
		])
		return {}
	return {"image": image, "scale": scale_x}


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
	var columns: Array[int] = _borders_along(image, roundi(2.5 * IsoMetrics.TILE_PX * scale), true, scale)
	var rows: Array[int] = _borders_along(image, roundi(1.5 * IsoMetrics.TILE_PX * scale), false, scale)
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


## Finds tile border runs along one scanline by comparing each pixel's luminance against
## the nearby tile interiors on either side. Relative contrast avoids both hardcoded green
## thresholds and lighting-dependent cutoffs, so darker checkerboard variants at the
## screen edge are still detected where they have no lighter neighbour.
func _borders_along(image: Image, fixed: int, horizontal: bool, scale: float) -> Array[int]:
	var length: int = image.get_width() if horizontal else image.get_height()
	var step: int = maxi(3, roundi(BORDER_STEP_ARTWORK_PX * scale))
	var lums := PackedFloat32Array()
	lums.resize(length)
	for i: int in length:
		var p: Vector2i = Vector2i(i, fixed) if horizontal else Vector2i(fixed, i)
		lums[i] = image.get_pixel(p.x, p.y).get_luminance()

	var found: Array[int] = []
	var previous := false
	for i: int in length:
		var ref: float
		if i < step:
			ref = lums[i + step]
		elif i + step >= length:
			ref = lums[i - step]
		else:
			ref = maxf(lums[i - step], lums[i + step])
		var cur: float = lums[i]
		var is_border: bool = cur > ref * BORDER_CONTRAST_RATIO and (cur - ref) > BORDER_CONTRAST_MIN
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
