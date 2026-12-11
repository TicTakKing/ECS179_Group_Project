# A rewritten version of GridSelectorUI
class_name ExplorationHover
extends Node

const LAYER_HOVER := &"hover"
## Same draw order combat gives its hover layer (`CombatView.PRIORITY_HOVER`).
const PRIORITY_HOVER := 30

## Where the grid comes from- this is needed for GridOverlay to read the cell heights from it.
@export var tile_controller: TileController
## The overlay that draws the "highlight" (to be changed). Given it its own `GridOverlay`, not the world's.
@export var overlay: GridOverlay
## Temporary int for a tile the hero could walk onto. Matches combat's gold hover.
@export var walkable_color := Color(0.88, 0.70, 0.35, 0.50)
## Temporary tint for a wall or other blocked tile. Matches combat's faint hover.
@export var blocked_color := Color(0.80, 0.84, 0.89, 0.16)


func _ready() -> void:
	# Deals with state changes, so this only happens in EXPLORATION
	EventBus.state_changed.connect(_on_state_changed)
	# The grid
	EventBus.grid_ready.connect(_on_grid_ready)
	# Determines what is being hovered over when
	EventBus.cell_hovered.connect(_on_cell_hovered)
	EventBus.cell_hover_cleared.connect(_clear)

func _on_cell_hovered(cell: Vector2i, _info: Dictionary) -> void:
	if overlay == null or not GameManager.is_state(GameManager.State.EXPLORATION):
		return
	if tile_controller != null:
		overlay.model = tile_controller.model
	var color := walkable_color if _info.get("walkable", false) else blocked_color
	overlay.show_cells(LAYER_HOVER, [cell] as Array[Vector2i], color, PRIORITY_HOVER)

# Previously _on_cell_hover_cleared(), but it covers more cases
func _clear():
	if overlay != null:
		overlay.clear(LAYER_HOVER)

func _on_state_changed(_new_state: int) -> void:
	_clear()

func _on_grid_ready(_grid: GridModel) -> void:
	_clear()
	
