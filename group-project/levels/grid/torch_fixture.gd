## Wall sconces and braziers extruded from original pixel art into one surface per grid.
class_name TorchFixture
extends RefCounted

const SHADER := preload("res://levels/grid/torch_fixture.gdshader")
const PIXEL := IsoMetrics.CELL / IsoMetrics.TILE_PX
const DEPTH := 3.0 * PIXEL
const PALETTE := {
	# Vertex alpha marks emissive flame pixels and does not affect opacity.
	"o": Color(0.73, 0.17, 0.035, 1.0),
	"f": Color(1.0, 0.39, 0.06, 1.0),
	"y": Color(1.0, 0.68, 0.15, 1.0),
	"p": Color(1.0, 0.88, 0.46, 1.0),
	"d": Color(0.11, 0.13, 0.17, 0.0),
	"i": Color(0.20, 0.24, 0.29, 0.0),
	"r": Color(0.36, 0.40, 0.45, 0.0),
	"w": Color(0.26, 0.12, 0.06, 0.0),
	"b": Color(0.43, 0.23, 0.10, 0.0),
}

const FLAME := [
	".....o.....",
	"....oo.....",
	"....ofo.o..",
	"...offoo...",
	"...ofyyfo..",
	"..ofyyffo..",
	"..ofyppyfo.",
	"...oypyfo..",
	"...offfo...",
	"....ooo....",
]

const HANDLE := [
	".drrrrrd.",
	".diririd.",
	"..diiid..",
	"...dbw...",
	"...dbw...",
	"...dbw...",
	"...dbw...",
	"...dii...",
	"...dbw...",
	"...dbw...",
	"...dii...",
	"....d....",
]

const WALL_BRACKET := [
	".....dii",
	"iirrrrrd",
	"dddddddd",
]

const BRAZIER := [
	"ddddddddddddddd",
	"irrrriiirrriiir",
	".diriiiiiiiird.",
	"..ddddddddddd..",
	"....dirriid....",
	".....diiid.....",
	".....diird.....",
	".....diird.....",
	".....diird.....",
	".....diiid.....",
	".....diird.....",
	".....diird.....",
	".....diird.....",
	".....diiid.....",
	".....diird.....",
	".....diird.....",
	".....diird.....",
	".....diiid.....",
	".....diird.....",
	".....diird.....",
	".....diird.....",
	".....diiid.....",
	".....diird.....",
	".....diird.....",
	".....diird.....",
	".....diiid.....",
	"....diiiiid....",
	"...diiiiiiid...",
	"..drrrrrrrrrd..",
	".ddddddddddddd.",
	"ddddddddddddddd",
	"ddddddddddddddd",
]

# Clockwise perimeter on the +Z face, and the normal of each extruded edge.
const CORNERS := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]
const NEIGHBORS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const NORMALS := [Vector3.UP, Vector3.RIGHT, Vector3.DOWN, Vector3.LEFT]


static func build_batch(torches: Dictionary) -> ArrayMesh:
	var count: int = torches.get("count", 0)
	if count == 0:
		return null
	var positions: Array[Vector4] = torches["pos_radius"]
	var mounts: Array[Vector2i] = torches["mount_directions"]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	surface.set_material(material)

	for i in count:
		var point := positions[i]
		var mount := mounts[i]
		var base := Transform3D(Basis.IDENTITY, Vector3(point.x, point.y, point.z))
		if mount != Vector2i.ZERO:
			base.basis = Basis(Vector3.UP, atan2(float(mount.x), float(mount.y)))
			var bracket := base.rotated_local(Vector3.UP, PI * 0.5)
			_extrude(surface, WALL_BRACKET, bracket, Vector2(0.0, -10.0), 4.0 * PIXEL)
			_extrude(surface, HANDLE, base, Vector2(-4.5, -3.0), DEPTH)
		else:
			# The light is 1.1 units above the board; seat the art's base on the floor.
			var top := (float(BRAZIER.size()) * PIXEL - point.y) / PIXEL
			_extrude(surface, BRAZIER, base, Vector2(-7.5, top), 5.0 * PIXEL)
		_extrude(surface, FLAME, base, Vector2(-5.5, 6.0), DEPTH)

	return surface.commit()


static func _extrude(surface: SurfaceTool, rows: Array, base: Transform3D,
		offset: Vector2, depth: float) -> void:
	var face_z := depth * 0.5
	var thickness := Vector3(0.0, 0.0, depth)
	for y in rows.size():
		var row: String = rows[y]
		var x := 0
		while x < row.length():
			var ink := row[x]
			if ink == ".":
				x += 1
				continue
			var color: Color = PALETTE[ink]
			var end := x + 1
			while end < row.length() and row[end] == ink:
				end += 1
			var a := _point(Vector2i(x, y), offset, face_z)
			var b := _point(Vector2i(end, y), offset, face_z)
			var c := _point(Vector2i(end, y + 1), offset, face_z)
			var d := _point(Vector2i(x, y + 1), offset, face_z)
			_quad(surface, base, a, b, c, d, Vector3.BACK, color)
			_quad(surface, base, d - thickness, c - thickness, b - thickness, a - thickness,
				Vector3.FORWARD, color)
			var shade := Color(color.r * 0.72, color.g * 0.72, color.b * 0.72, color.a)
			for column in range(x, end):
				var pixel := Vector2i(column, y)
				for edge in NEIGHBORS.size():
					if _filled(rows, pixel + NEIGHBORS[edge]):
						continue
					var start := _point(pixel + CORNERS[edge], offset, face_z)
					var finish := _point(pixel + CORNERS[(edge + 1) % 4], offset, face_z)
					_quad(surface, base, start, start - thickness, finish - thickness, finish,
						NORMALS[edge], shade)
			x = end


static func _filled(rows: Array, pixel: Vector2i) -> bool:
	if pixel.y < 0 or pixel.y >= rows.size():
		return false
	var row: String = rows[pixel.y]
	return pixel.x >= 0 and pixel.x < row.length() and row[pixel.x] != "."


static func _point(pixel: Vector2i, offset: Vector2, face_z: float) -> Vector3:
	return Vector3((offset.x + pixel.x) * PIXEL, (offset.y - pixel.y) * PIXEL, face_z)


static func _quad(surface: SurfaceTool, base: Transform3D, a: Vector3, b: Vector3,
		c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
	var world_normal := base.basis * normal
	for vertex in [a, b, c, a, c, d]:
		surface.set_normal(world_normal)
		surface.set_color(color)
		surface.add_vertex(base * vertex)
