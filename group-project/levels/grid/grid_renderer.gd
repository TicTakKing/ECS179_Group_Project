## Draws a `GridModel` as one mesh with shared color and surface textures from `TileAtlas`.
##
## A pure view: it holds no map of its own and makes no gameplay decisions. Hand it a model
## and it draws it; change a cell's terrain and it redraws. That keeps rendering swappable
## (a GridMap, a MultiMesh, per-chunk meshes) without anything else noticing.
##
## Geometry is one top quad per drawn cell, at the terrain's height, plus a riser wall on
## every edge where a cell stands above its neighbour. A wall cell is therefore a closed
## 1x1x1 box from any of the camera's 90-degree steps, which is the shape the camera
## contract measures.
##
## Deliberately not `@tool`: `mesh` and `material_override` are stored properties, so
## building them in the editor would serialize the generated mesh, material and textures
## into `world.tscn`.
##
## Lighting: `common/shaders/tile.gdshader`, `billboard_sprite.gdshader`, and
## `iso_mesh.gdshader` share `common/shaders/lighting.gdshaderinc` for shaped `N.L` +
## `LIGHT_COLOR` diffuse accumulation, subtle specular/rim highlights, and raymarched
## warm torches using an `R8` occlusion mask from `GridModel.build_occluder_image()`.
## `ShaderLighting` tracks the active grid for `Billboard`s, while each `GridRenderer`
## builds and pushes its own grid's occlusion mask and torches onto its `material_override`
## so entering/leaving combat never leaves stale combat uniforms on the world renderer.
##
## `common/scenes/game_environment.tres` pairs this with warm low ambient (`0.22`) and
## warm closer depth fog (`32.0..44.0`, density `0.16`).
##
## The `.tres` cannot explain itself: `scene_contract` rejects an unquoted `#` in a `.tscn`
## or `.tres`, because Godot's parser silently swallows the property after a comment (#66).
class_name GridRenderer
extends MeshInstance3D

## The exploration camera can see beyond the edge of a generated grid when zoomed out.
const BACKDROP_MARGIN := 4.0 * CameraRig.BOOM_LENGTH
const SKY_BELOW_FLOOR := 6.0

## The grid being drawn. Setting it redraws.
var model: GridModel:
	set = set_model

@onready var _backdrop := get_node_or_null(^"DungeonBackdrop") as MeshInstance3D

var _rebuild_queued: bool = false
var _occluder_tex: ImageTexture = null
var _torches: Dictionary = {}
var _torch_fixtures: MeshInstance3D


func _enter_tree() -> void:
	ShaderLighting.subscribe(_on_lighting_changed)
	if material_override != null:
		_refresh_lighting_uniforms(true)


func _ready() -> void:
	material_override = _build_material()
	rebuild()


func _exit_tree() -> void:
	ShaderLighting.unsubscribe(_on_lighting_changed)


func set_model(value: GridModel) -> void:
	if model != null and model.cell_changed.is_connected(_queue_rebuild):
		model.cell_changed.disconnect(_queue_rebuild)
	model = value
	_torches = {}
	if model != null:
		model.cell_changed.connect(_queue_rebuild)
	if is_inside_tree():
		rebuild()


func rebuild() -> void:
	_rebuild_queued = false
	mesh = build_mesh(model) if model != null else null
	if _backdrop != null:
		_backdrop.visible = mesh != null
		if _backdrop.visible:
			var center := Rect2(model.rect).get_center() * IsoMetrics.CELL
			var span := Vector2(model.rect.size) * IsoMetrics.CELL
			_backdrop.position = Vector3(center.x, -SKY_BELOW_FLOOR, center.y)
			_backdrop.scale = Vector3(span.x + 2.0 * BACKDROP_MARGIN, 1.0,
					span.y + 2.0 * BACKDROP_MARGIN)
	_refresh_lighting_uniforms(true)


func _on_lighting_changed() -> void:
	_refresh_lighting_uniforms(false)


func _refresh_lighting_uniforms(rebuild_grid_data: bool) -> void:
	var mat := material_override as ShaderMaterial
	if mat == null:
		return
	if model == null:
		if _torch_fixtures != null:
			_torch_fixtures.mesh = null
		ShaderLighting.apply_uniforms(
			mat,
			_occluder_tex,
			Rect2i(),
			{},
			ShaderLighting.get_march_quality(),
			ShaderLighting.get_fog_torch_boost()
		)
		return
	if rebuild_grid_data or _torches.is_empty():
		_occluder_tex = ShaderLighting.update_occluder_texture(_occluder_tex, model)
		var torches := ShaderLighting.default_torches_for(model)
		if _torches != torches or _torch_fixtures == null:
			_rebuild_torch_fixtures(torches)
		_torches = torches
	if model == ShaderLighting.active_grid() and ShaderLighting.has_custom_torches():
		# Overrides are light probes without authored fixture positions.
		_torch_fixtures.hide()
		ShaderLighting.apply_to(mat)
		return
	_torch_fixtures.visible = _torch_fixtures.mesh != null
	ShaderLighting.apply_uniforms(
		mat,
		_occluder_tex,
		model.rect,
		_torches,
		ShaderLighting.get_march_quality(),
		ShaderLighting.get_fog_torch_boost()
	)


func _rebuild_torch_fixtures(torches: Dictionary) -> void:
	if _torch_fixtures == null:
		_torch_fixtures = MeshInstance3D.new()
		_torch_fixtures.name = &"TorchFixtures"
		_torch_fixtures.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_torch_fixtures)
	_torch_fixtures.mesh = TorchFixture.build_batch(torches)


## Many cells often change at once (a door row opening, a whole map swapping in), so one
## rebuild at the end of the frame covers all of them.
func _queue_rebuild(_cell: Vector2i) -> void:
	if _rebuild_queued:
		return
	_rebuild_queued = true
	rebuild.call_deferred()


func _build_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://common/shaders/tile.gdshader")
	material.set_shader_parameter(&"atlas", TileAtlas.build())
	material.set_shader_parameter(&"surface_atlas", TileAtlas.build_surface())
	return material


## The whole floor as one mesh, or null when nothing in the grid is drawn.
static func build_mesh(grid: GridModel) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quads: int = 0

	for z: int in range(grid.rect.position.y, grid.rect.end.y):
		for x: int in range(grid.rect.position.x, grid.rect.end.x):
			var cell := Vector2i(x, z)
			var terrain := grid.terrain_at(cell)
			if not TileType.is_drawn(terrain):
				continue
			var height: int = TileType.height(terrain)
			var column: int = TileAtlas.variant(cell)
			_add_top(surface, cell, height, TileAtlas.uv_rect(TileAtlas.top_row(terrain), column))
			quads += 1

			# Shared edges inside a raised region, and edges onto equal ground, need nothing.
			for side: Vector2i in GridModel.SIDES:
				var front: int = grid.height_at(cell + side)
				if height > front:
					_add_wall(surface, cell, side, height, front,
							TileAtlas.uv_rect(TileAtlas.ROW_SIDE, column))
					quads += 1

	if quads == 0:
		return null
	surface.index()
	return surface.commit()


static func _add_top(surface: SurfaceTool, cell: Vector2i, height: int, uv: Rect2) -> void:
	var x0: float = cell.x * IsoMetrics.CELL
	var x1: float = x0 + IsoMetrics.CELL
	var z0: float = cell.y * IsoMetrics.CELL
	var z1: float = z0 + IsoMetrics.CELL
	var y: float = height * IsoMetrics.CELL
	_add_quad(surface, Vector3.UP, uv, [
		Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1),
	])


## The wall standing on one edge of a cell, dropping from this cell's top face down to the
## neighbour's. `side` is that neighbour's cell offset; corners are wound from the face's
## own top-left as seen from outside the cell.
static func _add_wall(surface: SurfaceTool, cell: Vector2i, side: Vector2i, height: int, front: int, uv: Rect2) -> void:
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

	_add_quad(surface, Vector3(side.x, 0.0, side.y), uv, corners)


## Four corners wound clockwise from the face's own top-left, mapped onto one atlas cell.
static func _add_quad(surface: SurfaceTool, normal: Vector3, uv: Rect2, corners: Array) -> void:
	var along_u: Vector3 = (corners[1] - corners[0]).normalized()
	# Atlas V increases down the face. With Godot's clockwise winding this is -cross(N, T).
	var tangent := Plane(along_u, -1.0)
	var uvs: Array[Vector2] = [
		uv.position, Vector2(uv.end.x, uv.position.y),
		uv.end, Vector2(uv.position.x, uv.end.y),
	]
	for triangle: Array in [[0, 1, 2], [0, 2, 3]]:
		for i: int in triangle:
			surface.set_normal(normal)
			surface.set_tangent(tangent)
			surface.set_uv(uvs[i])
			surface.add_vertex(corners[i])
