class_name DoorwayArt
extends Node3D

const ISO_MESH := preload("res://common/shaders/iso_mesh.gdshader")
const DOOR_SHEET := preload(
	"res://common/assets/environment/old_prison/props/wooden_doors/door1/horizontal_wooden_door_opening_animation.png"
)
const DOOR_LEAF := Rect2i(16, 31, 64, 81)
const LEAF_SIZE := Vector2(0.68, 0.87)
const LEAF_DEPTH := 0.075
const ALPHA_CUTOFF := 0.5
const OPEN_YAW := -PI / 3.0
const EDGE_DIRECTIONS: Array[Vector2i] = [
	Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT,
]
const PIXEL_CORNERS: Array[Vector2i] = [
	Vector2i.ZERO, Vector2i.RIGHT, Vector2i.ONE, Vector2i.DOWN,
]

var _door: ShaderMaterial


static func build(doorways: Dictionary[Vector2i, Vector2i]) -> DoorwayArt:
	var art := DoorwayArt.new()
	art.name = &"Doorways"
	art._door = ShaderMaterial.new()
	art._door.shader = ISO_MESH
	art._door.set_shader_parameter("alpha_scissor", ALPHA_CUTOFF)
	var sheet := DOOR_SHEET.get_image()
	if sheet.is_compressed():
		sheet.decompress()
	var texture := sheet.get_region(DOOR_LEAF)
	art._door.set_shader_parameter("albedo", ImageTexture.create_from_image(texture))
	var leaf := _build_leaf(texture)
	for cell in doorways:
		var opening := Node3D.new()
		opening.name = "Door_%d_%d" % [cell.x, cell.y]
		opening.position = IsoMetrics.cell_to_world(cell)
		if doorways[cell] == Vector2i.RIGHT:
			opening.rotation.y = PI / 2.0
		art.add_child(opening)
		var panel := MeshInstance3D.new()
		panel.name = &"Leaf"
		panel.mesh = leaf
		panel.material_override = art._door
		# The mesh's local origin is its hinge. Keep the open leaf beside the passage.
		panel.position = Vector3(-0.45, 0.0, -0.30)
		panel.rotation.y = OPEN_YAW
		opening.add_child(panel)
	return art


static func _build_leaf(texture: Image) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pixels := texture.get_size()
	var scale_px := LEAF_SIZE / Vector2(pixels)
	var front_z := LEAF_DEPTH * 0.5
	var front: Array[Vector3] = [
		Vector3(0, LEAF_SIZE.y, front_z), Vector3(LEAF_SIZE.x, LEAF_SIZE.y, front_z),
		Vector3(LEAF_SIZE.x, 0, front_z), Vector3(0, 0, front_z),
	]
	var back_offset := Vector3(0, 0, -LEAF_DEPTH)
	var face_uvs: Array[Vector2] = [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
	_add_quad(surface, front, face_uvs, Vector3.BACK)
	_add_quad(surface, [
		front[1] + back_offset, front[0] + back_offset,
		front[3] + back_offset, front[2] + back_offset,
	], [Vector2.RIGHT, Vector2.ZERO, Vector2.DOWN, Vector2.ONE], Vector3.FORWARD)

	# Extrude each exposed edge of the alpha silhouette and sample its source color.
	# The thickness follows the arched top and the holes in the artwork.
	var bounds := Rect2i(Vector2i.ZERO, pixels)
	for y in pixels.y:
		for x in pixels.x:
			var pixel := Vector2i(x, y)
			if texture.get_pixelv(pixel).a < ALPHA_CUTOFF:
				continue
			for i in EDGE_DIRECTIONS.size():
				var direction := EDGE_DIRECTIONS[i]
				var neighbor := pixel + direction
				if bounds.has_point(neighbor) and texture.get_pixelv(neighbor).a >= ALPHA_CUTOFF:
					continue
				var a := _pixel_to_leaf(pixel + PIXEL_CORNERS[i], scale_px, front_z)
				var b := _pixel_to_leaf(pixel + PIXEL_CORNERS[(i + 1) % 4], scale_px, front_z)
				var uv := (Vector2(pixel) + Vector2(0.5, 0.5)) / Vector2(pixels)
				var normal := Vector3(direction.x, -direction.y, 0)
				_add_quad(surface, [a + back_offset, b + back_offset, b, a], [uv, uv, uv, uv], normal)
	return surface.commit()


static func _pixel_to_leaf(pixel: Vector2i, scale_px: Vector2, depth: float) -> Vector3:
	return Vector3(pixel.x * scale_px.x, LEAF_SIZE.y - pixel.y * scale_px.y, depth)


static func _add_quad(
	surface: SurfaceTool, points: Array[Vector3], uvs: Array[Vector2], normal: Vector3
) -> void:
	surface.set_normal(normal)
	for i: int in [0, 1, 2, 0, 2, 3]:
		surface.set_uv(uvs[i])
		surface.add_vertex(points[i])


func _enter_tree() -> void:
	ShaderLighting.subscribe(_update_lighting)
	_update_lighting()


func _exit_tree() -> void:
	ShaderLighting.unsubscribe(_update_lighting)


func _update_lighting() -> void:
	ShaderLighting.apply_to(_door)
