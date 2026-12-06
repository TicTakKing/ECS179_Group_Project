class_name DoorwayArt
extends Node3D

const ISO_MESH := preload("res://common/shaders/iso_mesh.gdshader")
const DOOR_SHEET := preload(
	"res://common/assets/environment/old_prison/props/wooden_doors/door1/horizontal_wooden_door_opening_animation.png"
)
const DOOR_LEAF := Rect2i(16, 31, 64, 81)

var _wood: ShaderMaterial
var _door: ShaderMaterial


static func build(doorways: Dictionary[Vector2i, Vector2i]) -> DoorwayArt:
	var art := DoorwayArt.new()
	art.name = &"Doorways"
	art._wood = ShaderMaterial.new()
	art._wood.shader = ISO_MESH
	art._wood.set_shader_parameter("albedo_color", Color(0.65, 0.39, 0.24))
	art._door = ShaderMaterial.new()
	art._door.shader = ISO_MESH
	art._door.set_shader_parameter("alpha_scissor", 0.5)
	# Use the full leaf from the sheet and swing its geometry open on the grid.
	# Extract the region once so the 3D sampler receives a standalone texture.
	var sheet := DOOR_SHEET.get_image()
	if sheet.is_compressed():
		sheet.decompress()
	var leaf_texture := ImageTexture.create_from_image(sheet.get_region(DOOR_LEAF))
	art._door.set_shader_parameter("albedo", leaf_texture)
	var post := BoxMesh.new()
	post.size = Vector3(0.13, 1.15, 0.17)
	var lintel := BoxMesh.new()
	lintel.size = Vector3(1.0, 0.16, 0.19)
	var leaf := QuadMesh.new()
	leaf.size = Vector2(0.67, 0.85)
	for cell in doorways:
		var frame := Node3D.new()
		frame.name = "Door_%d_%d" % [cell.x, cell.y]
		frame.position = IsoMetrics.cell_to_world(cell)
		if doorways[cell] == Vector2i.RIGHT:
			frame.rotation.y = PI / 2.0
		art.add_child(frame)
		_add_mesh(frame, post, art._wood, Vector3(-0.44, 0.575, 0.0))
		_add_mesh(frame, post, art._wood, Vector3(0.44, 0.575, 0.0))
		_add_mesh(frame, lintel, art._wood, Vector3(0.0, 1.16, 0.0))
		for side: float in [-1.0, 1.0]:
			var panel := _add_mesh(frame, leaf, art._door, Vector3(-0.42, 0.43, 0.31))
			panel.rotation.y = side * PI / 2.0
	return art


static func _add_mesh(
	parent: Node3D, mesh: Mesh, material: ShaderMaterial, offset: Vector3
) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = offset
	parent.add_child(instance)
	return instance


func _enter_tree() -> void:
	ShaderLighting.subscribe(_update_lighting)
	_update_lighting()


func _exit_tree() -> void:
	ShaderLighting.unsubscribe(_update_lighting)


func _update_lighting() -> void:
	ShaderLighting.apply_to(_wood)
	ShaderLighting.apply_to(_door)
