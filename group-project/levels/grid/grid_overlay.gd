## Tinted cell highlights over a `GridModel`: move range, a path, an area preview, the
## hovered cell. One mesh, one draw call, rebuilt at the end of the frame when anything
## changes.
##
## A pure view like `GridRenderer`: callers say which cells to tint and in what colour, in
## named layers, and it draws them. It decides nothing. Each highlight sits on its cell's
## top face, so a tinted wall is tinted on top of the wall, not on the floor under it.
## Layers draw in the order they were first shown, later ones over earlier ones.
##
## The combat UI's move-range and target highlights are meant to use this, fed by
## `Pathfinder.reachable` and `GridModel.cells_in_area`.
class_name GridOverlay
extends MeshInstance3D

## Height above the cell's top face, enough to clear the floor without visibly floating.
const LIFT: float = 0.02
## Gap left inside each cell edge, so neighbouring highlights still read as separate cells.
const INSET: float = 0.06

## Read for each cell's height. Setting it redraws; terrain changes redraw too.
var model: GridModel:
	set = set_model

## Layer name -> {"cells": Array[Vector2i], "color": Color}.
var _layers: Dictionary[StringName, Dictionary] = {}
## Layer names in first-shown order, which is the draw order.
var _order: Array[StringName] = []
var _rebuild_queued: bool = false


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = load("res://common/shaders/grid_overlay.gdshader")
	material_override = material
	rebuild()


func set_model(value: GridModel) -> void:
	if model != null and model.cell_changed.is_connected(_queue_rebuild):
		model.cell_changed.disconnect(_queue_rebuild)
	model = value
	if model != null:
		model.cell_changed.connect(_queue_rebuild)
	_queue_rebuild()


## Tints `cells` in `color` under `layer`, replacing whatever that layer showed before.
func show_cells(layer: StringName, cells: Array[Vector2i], color: Color) -> void:
	if not _layers.has(layer):
		_order.append(layer)
	_layers[layer] = {"cells": cells.duplicate(), "color": color}
	_queue_rebuild()


func clear(layer: StringName) -> void:
	if not _layers.has(layer):
		return
	_layers.erase(layer)
	_order.erase(layer)
	_queue_rebuild()


func clear_all() -> void:
	_layers.clear()
	_order.clear()
	_queue_rebuild()


func has_layer(layer: StringName) -> bool:
	return _layers.has(layer)


func rebuild() -> void:
	_rebuild_queued = false
	var ordered: Array[Dictionary] = []
	for layer: StringName in _order:
		ordered.append(_layers[layer])
	mesh = build_mesh(model, ordered)


func _queue_rebuild(_cell: Vector2i = Vector2i.ZERO) -> void:
	if _rebuild_queued:
		return
	_rebuild_queued = true
	rebuild.call_deferred()


## One quad per highlighted cell, in layer order, or null when there is nothing to draw.
## With no grid every cell is drawn at ground level. Left unindexed on purpose: two layers
## tinting one cell must stay two quads, drawn in order.
static func build_mesh(grid: GridModel, layers: Array[Dictionary]) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quads: int = 0
	for layer: Dictionary in layers:
		var color: Color = layer["color"]
		for cell: Vector2i in layer["cells"]:
			var height: int = grid.height_at(cell) if grid != null else 0
			_add_quad(surface, cell, height, color)
			quads += 1
	if quads == 0:
		return null
	return surface.commit()


static func _add_quad(surface: SurfaceTool, cell: Vector2i, height: int, color: Color) -> void:
	var x0: float = cell.x * IsoMetrics.CELL + INSET
	var x1: float = (cell.x + 1) * IsoMetrics.CELL - INSET
	var z0: float = cell.y * IsoMetrics.CELL + INSET
	var z1: float = (cell.y + 1) * IsoMetrics.CELL - INSET
	var y: float = height * IsoMetrics.CELL + LIFT
	var corners: Array[Vector3] = [
		Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1),
	]
	for i: int in [0, 1, 2, 0, 2, 3]:
		surface.set_color(color)
		surface.set_normal(Vector3.UP)
		surface.add_vertex(corners[i])
