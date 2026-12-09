class_name WallOcclusion
extends RefCounted

## Fills in the wall list the sprite shaders' wall_occluded() test reads (wall_occlusion.gdshaderinc).
## Character art is drawn on the canvas over the 3D world, so this list is the only way walls hide it.

## A one-cell wall can only cover art from nearby cells, diagonals included while the camera turns
const SAMPLE_RADIUS := 2
const MAX_WALLS := (SAMPLE_RADIUS * 2 + 1) * (SAMPLE_RADIUS * 2 + 1)  # 25, the shader's array size
## How strongly the hidden part of a character shows through a wall
const SILHOUETTE_ALPHA := 0.45
const NEUTRAL_SILHOUETTE := Color(0.75, 0.85, 1.0, SILHOUETTE_ALPHA)


## Lists the walls around world_position on material, answering how many there are
## With no terrain the list is empty and nothing is hidden
static func apply(material: ShaderMaterial, terrain: GridModel, world_position: Vector3) -> int:
	var walls := PackedVector3Array()
	if terrain != null:
		var center := IsoMetrics.world_to_cell(world_position)
		for y in range(center.y - SAMPLE_RADIUS, center.y + SAMPLE_RADIUS + 1):
			for x in range(center.x - SAMPLE_RADIUS, center.x + SAMPLE_RADIUS + 1):
				var cell := Vector2i(x, y)
				var height := terrain.height_at(cell)
				if height > 0:
					walls.append(IsoMetrics.cell_to_world(cell, height))
	var count := walls.size()
	material.set_shader_parameter(&"wall_count", count)
	material.set_shader_parameter(&"half_cell", IsoMetrics.CELL * 0.5)
	if count > 0:
		# The shader declares a fixed array of 25
		walls.resize(MAX_WALLS)
		material.set_shader_parameter(&"wall_cells", walls)
	return count


## The silhouette for a side: allies and enemies in their turn-order colours
static func side_color(is_ally: bool) -> Color:
	return Color(TurnOrderBar.ALLY_COLOR if is_ally else TurnOrderBar.ENEMY_COLOR, SILHOUETTE_ALPHA)
