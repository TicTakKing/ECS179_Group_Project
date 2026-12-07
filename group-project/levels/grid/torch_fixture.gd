## Low-poly sconces and braziers, batched as a single surface per grid.
class_name TorchFixture
extends RefCounted

const SHADER := preload("res://levels/grid/torch_fixture.gdshader")
const IRON := Color(0.16, 0.20, 0.25)
const RIM := Color(0.27, 0.31, 0.36)
const WOOD := Color(0.36, 0.17, 0.06)
# Vertex alpha is the emissive mask, not transparency.
const FLAME := Color(1.0, 0.27, 0.025, 1.0)
const CORE := Color(1.0, 0.76, 0.20, 1.0)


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

	var box := BoxMesh.new()
	var ring := CylinderMesh.new()
	ring.height = 1.0
	ring.radial_segments = 8
	ring.rings = 0
	var cone := CylinderMesh.new()
	cone.height = 1.0
	cone.top_radius = 0.0
	cone.radial_segments = 6
	cone.rings = 0
	for i in count:
		var point := positions[i]
		var mount := mounts[i]
		var base := Transform3D(Basis.IDENTITY, Vector3(point.x, point.y, point.z))
		if mount != Vector2i.ZERO:
			base.basis = Basis(Vector3.UP, atan2(float(mount.x), float(mount.y)))
			_emit(surface, box, base, Vector3(0.0, -0.30, -0.228), Vector3(0.23, 0.38, 0.04), IRON)
			_emit(surface, box, base, Vector3(0.0, -0.41, -0.10), Vector3(0.11, 0.10, 0.25), RIM)
			_emit(surface, ring, base, Vector3(0.0, -0.25, 0.0), Vector3(0.16, 0.205, 0.16), WOOD)
		else:
			_emit(surface, ring, base, Vector3(0.0, -1.035, 0.0), Vector3(0.48, 0.065, 0.48), IRON)
			_emit(surface, ring, base, Vector3(0.0, -0.60, 0.0), Vector3(0.115, 0.84, 0.115), IRON)
			_emit(surface, ring, base, Vector3(0.0, -0.21, 0.0), Vector3(0.47, 0.065, 0.47), RIM)
		var width := 0.25 if mount != Vector2i.ZERO else 0.46
		_emit(surface, ring, base, Vector3(0.0, -0.12, 0.0), Vector3(width, 0.045, width), IRON)
		_emit(surface, cone, base, Vector3(-0.03, 0.025, 0.0), Vector3(0.37, 0.23, 0.35), FLAME)
		_emit(surface, cone, base, Vector3(0.043, 0.125, 0.005), Vector3(0.20, 0.20, 0.20), FLAME)
		_emit(surface, cone, base, Vector3(0.003, 0.008, 0.014), Vector3(0.29, 0.095, 0.29), CORE)

	return surface.commit()


static func _emit(surface: SurfaceTool, mesh: PrimitiveMesh, base: Transform3D,
		offset: Vector3, scale: Vector3, color: Color) -> void:
	var arrays := mesh.get_mesh_arrays()
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vertex_color := color
	if color != FLAME and color != CORE:
		vertex_color.a = 0.0
	for index in indices:
		var normal := (base.basis * (normals[index] / scale)).normalized()
		surface.set_normal(normal)
		surface.set_color(vertex_color)
		surface.add_vertex(base * (positions[index] * scale + offset))
