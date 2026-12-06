class_name ActorShadow
extends MeshInstance3D
## A contact shadow that moves with its actor's world-space feet.

const MATERIAL := preload("res://entities/actor_shadow_material.tres")
const SHADOW_MESH := preload("res://entities/actor_shadow_mesh.tres")


func _init() -> void:
	name = &"ActorShadow"
	mesh = SHADOW_MESH
	material_override = MATERIAL
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	position.y = 0.008
