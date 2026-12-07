class_name ActorShadow
extends MeshInstance3D
## A fixed, invisible silhouette that casts from the scene's directional light.

const SHADOW_MATERIAL := preload("res://common/shaders/iso_mesh.tres")

static var _silhouette: ArrayMesh


func _init() -> void:
	name = &"ActorShadow"
	if _silhouette == null:
		_silhouette = _build_silhouette()
	mesh = _silhouette
	material_override = SHADOW_MATERIAL
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


static func _build_silhouette() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := CylinderMesh.new()
	body.top_radius = 0.24
	body.bottom_radius = 0.16
	body.height = 0.43
	body.radial_segments = 8
	body.rings = 0
	surface.append_from(body, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.56, 0.0)))

	var head := SphereMesh.new()
	head.radius = 0.16
	head.height = 0.32
	head.radial_segments = 8
	head.rings = 4
	surface.append_from(head, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.86, 0.0)))

	var leg := CapsuleMesh.new()
	leg.radius = 0.085
	leg.height = 0.43
	leg.radial_segments = 6
	leg.rings = 2
	for side: float in [-1.0, 1.0]:
		var stance := Transform3D(Basis(Vector3.FORWARD, side * 0.1), Vector3(side * 0.11, 0.215, 0.0))
		surface.append_from(leg, 0, stance)
	return surface.commit()
