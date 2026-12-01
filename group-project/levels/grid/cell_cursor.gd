## Turns `InputController`'s raw cell intents into cells resolved against the grid.
##
## `InputController` only knows which cell the cursor is over; it has no idea whether that
## cell exists, is a wall or has someone on it, and it should not have to. This filters
## out cells off the map and attaches what is there, so game logic listening to
## `EventBus.cell_clicked` gets one ready-made answer instead of each listener querying the
## grid itself.
##
## It reports, it does not decide: whether a click means "walk there" or "attack him" is up
## to whoever listens in the current state.
class_name CellCursor
extends Node

@export var tile_controller: TileController
## Print each resolved click. A debugging aid until something on screen shows the cursor.
@export var log_clicks: bool = true

var _hovering: bool = false


## Called by `Main`, which owns both this world and the `InputController`.
func bind_input(input: InputController) -> void:
	input.cell_hovered.connect(_on_cell_hovered)
	input.hover_cleared.connect(_clear_hover)
	input.cell_selected.connect(_on_cell_selected)


func _grid() -> GridModel:
	return tile_controller.model if tile_controller != null else null


func _on_cell_hovered(cell: Vector2i) -> void:
	var grid := _grid()
	if grid == null or not grid.in_bounds(cell):
		_clear_hover()
		return
	_hovering = true
	EventBus.cell_hovered.emit(cell, grid.describe(cell))


func _clear_hover() -> void:
	if not _hovering:
		return
	_hovering = false
	EventBus.cell_hover_cleared.emit()


func _on_cell_selected(cell: Vector2i) -> void:
	var grid := _grid()
	if grid == null or not grid.in_bounds(cell):
		return
	var info := grid.describe(cell)
	if log_clicks:
		var names: PackedStringArray = []
		for node: Node in info["occupants"]:
			names.append(node.name)
		print("[Grid] clicked %s %s%s | occupants: %s" % [
			cell, info["terrain"], "" if info["walkable"] else " (blocked)",
			", ".join(names) if not names.is_empty() else "none",
		])
	EventBus.cell_clicked.emit(cell, info)
