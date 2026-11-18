## Placeholder floor for verifying the camera contract: a checkerboard of tiles built
## as one mesh, one draw call, textured from the programmer-art ground sheet via
## `TileAtlas`. Some cells are raised by one cell unit, so the riser walls and the 2x1
## tile artwork get exercised too.
##
## Stand-in only. The real floor comes from the procedural dungeon (#10); this exists
## so the camera has something measurable to look at.
##
## Deliberately not `@tool`: `mesh` and `material_override` are stored properties, so
## building them in the editor would serialize the generated mesh, material and
## textures into `world.tscn`.
class_name FakeGrid
extends MeshInstance3D

## Cells raised one unit above the grid plane, as rectangles in cell coordinates.
## Kept clear of the rows and columns `common/tests/camera_contract.gd` measures along.
const RAISED: Array[Rect2i] = [
	Rect2i(4, 5, 5, 3),
	Rect2i(12, 10, 6, 3),
	Rect2i(16, 5, 2, 2),
]

## Horizontal neighbour directions, as cell offsets: the four edges a wall can stand on.
const SIDES: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0),
]

## Swap the programmer-art tileset for `FakeArt`'s generated art, which is drawn with a
## 1px lighter border on every cell specifically so `common/tests/camera_contract.gd` can
## measure tile pitch off a screenshot. The shipped tileset is flat-shaded stone with no
## border, so the contract test cannot find cell edges in it. Set this before the node
## enters the tree; the contract test does.
@export var measurable_art: bool = false

## Tiles built, in cells. Defaults to exactly one screenful.
@export var size_cells: Vector2i = IsoMetrics.VIEW_TILES:
	set(value):
		size_cells = value
		if is_inside_tree():
			_build()


func _ready() -> void:
	_build()


## Height of a cell, in whole cell units above the grid plane.
static func height_at(cell: Vector2i) -> int:
	for area: Rect2i in RAISED:
		if area.has_point(cell):
			return 1
	return 0


func _build() -> void:
	mesh = _build_mesh(size_cells)
	material_override = _build_material()


func _build_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://common/shaders/tile.gdshader")
	var atlas: Texture2D = FakeArt.tile_atlas() if measurable_art else TileAtlas.build()
	material.set_shader_parameter(&"atlas", atlas)
	return material


## One top quad per cell, plus a riser wall on each of the four edges where the cell
## stands above its neighbour. UVs index the two-variant, three-row atlas: ground top,
## raised-cell top and wall side each get their own row.
static func _build_mesh(cells: Vector2i) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	for z: int in cells.y:
		for x: int in cells.x:
			var cell := Vector2i(x, z)
			var height: int = height_at(cell)
			var variant: float = ((x + z) % 2) * 0.5
			_add_top(surface, cell, height, variant)

			# A wall on every edge where this cell stands above its neighbour, so a
			# raised cell is a closed 1x1x1 box from any of the camera's 90-degree
			# steps. Shared edges inside a raised region generate nothing.
			for side: Vector2i in SIDES:
				var neighbour: Vector2i = cell + side
				var inside: bool = Rect2i(Vector2i.ZERO, cells).has_point(neighbour)
				var front: int = height_at(neighbour) if inside else 0
				if height > front:
					_add_wall(surface, cell, side, height, front, variant)

	surface.index()
	return surface.commit()


static func _add_top(surface: SurfaceTool, cell: Vector2i, height: int, variant: float) -> void:
	var x0: float = cell.x * IsoMetrics.CELL
	var x1: float = x0 + IsoMetrics.CELL
	var z0: float = cell.y * IsoMetrics.CELL
	var z1: float = z0 + IsoMetrics.CELL
	var y: float = height * IsoMetrics.CELL
	# Ground (row 0) vs a raised cell's own top (row 1): different tiles, so a block
	# reads as built rather than as floor pushed up.
	var row: float = 0.0 if height == 0 else 1.0
	_add_quad(surface, Vector3.UP, variant, row * ROW_SPAN, [
		Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1),
	])


## The wall standing on one edge of a cell, dropping from this cell's top face down to
## the neighbour's. `side` is that neighbour's cell offset; corners are wound from the
## face's own top-left as seen from outside the cell.
static func _add_wall(surface: SurfaceTool, cell: Vector2i, side: Vector2i, height: int, front: int, variant: float) -> void:
	var x0: float = cell.x * IsoMetrics.CELL
	var x1: float = x0 + IsoMetrics.CELL
	var z0: float = cell.y * IsoMetrics.CELL
	var z1: float = z0 + IsoMetrics.CELL
	var top: float = height * IsoMetrics.CELL
	var bottom: float = front * IsoMetrics.CELL

	var corners: Array
	if side.y > 0:
		corners = [
			Vector3(x0, top, z1), Vector3(x1, top, z1),
			Vector3(x1, bottom, z1), Vector3(x0, bottom, z1),
		]
	elif side.y < 0:
		corners = [
			Vector3(x1, top, z0), Vector3(x0, top, z0),
			Vector3(x0, bottom, z0), Vector3(x1, bottom, z0),
		]
	elif side.x > 0:
		corners = [
			Vector3(x1, top, z1), Vector3(x1, top, z0),
			Vector3(x1, bottom, z0), Vector3(x1, bottom, z1),
		]
	else:
		corners = [
			Vector3(x0, top, z0), Vector3(x0, top, z1),
			Vector3(x0, bottom, z1), Vector3(x0, bottom, z0),
		]

	_add_quad(surface, Vector3(side.x, 0.0, side.y), variant, 2.0 * ROW_SPAN, corners)


## One of three stacked atlas rows per variant column: ground top, raised-cell top,
## wall side.
const ROW_SPAN: float = 1.0 / 3.0

## Four corners wound clockwise from the face's own top-left, mapped onto one cell of
## the atlas: half the width (one of two variant columns) by a third of the height
## (one of three rows).
static func _add_quad(surface: SurfaceTool, normal: Vector3, u0: float, v0: float, corners: Array) -> void:
	var uvs: Array[Vector2] = [
		Vector2(u0, v0), Vector2(u0 + 0.5, v0),
		Vector2(u0 + 0.5, v0 + ROW_SPAN), Vector2(u0, v0 + ROW_SPAN),
	]
	for triangle: Array in [[0, 1, 2], [0, 2, 3]]:
		for i: int in triangle:
			surface.set_normal(normal)
			surface.set_uv(uvs[i])
			surface.add_vertex(corners[i])
