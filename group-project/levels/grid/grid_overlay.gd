## Tinted cell highlights over a `GridModel`: move range, a path, an area preview, the
## hovered cell. One mesh, one draw call, rebuilt at the end of the frame when anything
## changes.
##
## A pure view like `GridRenderer`: callers say which cells to tint and in what colour, in
## named layers, and it draws them. It decides nothing. Each highlight sits on its cell's
## top face, so a tinted wall is tinted on top of the wall, not on the floor under it.
## Layers draw in ascending priority order, then insertion order, later ones over earlier ones.
##
## Used by `CombatView` for move-range, path preview, and hover highlights (and ready for
## future attack-range layers), fed by `CombatManager.reachable_cells()`.
class_name GridOverlay
extends MeshInstance3D

## Height above the cell's top face, matching `UnitMover.marker_lift` to clear the floor
## without visibly floating or clipping sprite feet.
const LIFT: float = 0.01
## Gap left inside each cell edge, so neighbouring highlights still read as separate cells.
const INSET: float = 0.06

const OVERLAY_SHADER := preload("res://common/shaders/grid_overlay.gdshader")

## Read for each cell's height. Setting it redraws; terrain changes redraw too.
var model: GridModel:
	set = set_model

## Layer name -> {"cells": Array[Vector2i], "color": Color, "priority": int, "order": int}.
var _layers: Dictionary[StringName, Dictionary] = {}
var _next_order: int = 0
var _rebuild_queued: bool = false


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = OVERLAY_SHADER
	material_override = material
	rebuild()


func set_model(value: GridModel) -> void:
	if model == value:
		return
	if model != null and model.cell_changed.is_connected(_queue_rebuild):
		model.cell_changed.disconnect(_queue_rebuild)
	model = value
	if model != null:
		model.cell_changed.connect(_queue_rebuild)
	_queue_rebuild()


## Tints `cells` in `color` under `layer`, replacing whatever that layer showed before.
## Higher `priority` draws later (on top). Empty `cells` clears the layer.
func show_cells(layer: StringName, cells: Array[Vector2i], color: Color, priority: int = 0) -> void:
	if cells.is_empty():
		clear(layer)
		return
	var order: int = int(_layers[layer]["order"]) if _layers.has(layer) else _next_order
	if not _layers.has(layer):
		_next_order += 1
	_layers[layer] = {
		"cells": cells.duplicate(),
		"color": color,
		"priority": priority,
		"order": order,
	}
	_queue_rebuild()


func clear(layer: StringName) -> void:
	if not _layers.has(layer):
		return
	_layers.erase(layer)
	if _layers.is_empty():
		_rebuild_queued = false
		mesh = null
	else:
		_queue_rebuild()


func clear_all() -> void:
	if _layers.is_empty():
		mesh = null
		return
	_layers.clear()
	_next_order = 0
	_rebuild_queued = false
	mesh = null


func has_layer(layer: StringName) -> bool:
	return _layers.has(layer)


## Returns a copy of the cells currently highlighted on `layer`, or empty if unset.
func layer_cells(layer: StringName) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if _layers.has(layer):
		cells.assign(_layers[layer]["cells"])
	return cells


func rebuild() -> void:
	_rebuild_queued = false
	mesh = build_mesh(model, _ordered_layers())


func _ordered_layers() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for layer: StringName in _layers:
		entries.append(_layers[layer])
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: int = a["priority"]
		var pb: int = b["priority"]
		if pa != pb:
			return pa < pb
		return int(a["order"]) < int(b["order"])
	)
	return entries


func _queue_rebuild(_cell: Vector2i = Vector2i.ZERO) -> void:
	if _rebuild_queued:
		return
	_rebuild_queued = true
	_flush_rebuild.call_deferred()


func _flush_rebuild() -> void:
	if _rebuild_queued:
		rebuild()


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
	const UVS: Array[Vector2] = [
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
	]
	for i: int in [0, 1, 2, 0, 2, 3]:
		surface.set_color(color)
		surface.set_normal(Vector3.UP)
		surface.set_uv(UVS[i])
		surface.add_vertex(corners[i])
