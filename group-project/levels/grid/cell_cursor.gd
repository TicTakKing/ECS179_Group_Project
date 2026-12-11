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
## When non-negative, only emit hover/click intents while `GameManager.current_state`
## matches this `GameManager.State` value. Negative means active in any state.
@export var active_state: int = -1

## In-place combat uses the dungeon model without publishing an arena model.
var grid_override: GridModel = null
var _hovering: bool = false


func _ready() -> void:
	EventBus.state_changed.connect(_on_state_changed)


## Called by `Main`, which owns both this world and the `InputController`.
func bind_input(input: InputController) -> void:
	input.cell_hovered.connect(_on_cell_hovered)
	input.hover_cleared.connect(_on_hover_cleared)
	input.cell_selected.connect(_on_cell_selected)


func _is_active() -> bool:
	return active_state < 0 or GameManager.current_state == active_state


func _on_state_changed(_new_state: int) -> void:
	if not _is_active():
		_clear_hover()


func _grid() -> GridModel:
	if grid_override != null:
		return grid_override
	return tile_controller.model if tile_controller != null else null


func _on_cell_hovered(cell: Vector2i) -> void:
	if not _is_active():
		return
	var grid := _grid()
	if grid == null or not grid.in_bounds(cell):
		_clear_hover()
		return
	_hovering = true
	EventBus.cell_hovered.emit(cell, grid.describe(cell))


func _on_hover_cleared() -> void:
	if not _is_active():
		return
	_clear_hover()


func _clear_hover() -> void:
	if not _hovering:
		return
	_hovering = false
	EventBus.cell_hover_cleared.emit()


func _on_cell_selected(cell: Vector2i) -> void:
	if not _is_active():
		return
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
