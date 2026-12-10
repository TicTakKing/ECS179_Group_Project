class_name GridSelectorUI
extends Node3D

const LIFT: float = 0.01

@export var selector: Sprite3D 

var grid: GridModel
var grid_height: float
var _hovered_cell: Variant = null
var _context_state: int = GameManager.State.EXPLORATION


func _ready() -> void:
	_context_state = GameManager.current_state
	hide()
	# not sure if the next is necessary
	#EventBus.state_changed.connect(_on_state_changed)
	# signals of cell being hovered
	EventBus.cell_hovered.connect(_on_cell_hovered)
	EventBus.cell_hover_cleared.connect(_on_cell_hover_cleared)

func _place_selector(cell: Vector2i, height: float):
	if _context_state != GameManager.State.EXPLORATION:
		hide()
		return
	show()
	var x: float = cell.x * IsoMetrics.CELL
	var z: float = cell.y * IsoMetrics.CELL
	var y: float = grid_height * IsoMetrics.CELL + LIFT
	selector.global_position = Vector3(x, y, z)
	

func _on_cell_hovered(cell: Vector2i, _info: Dictionary):
	if not GameManager.is_state(GameManager.State.EXPLORATION):
		hide()
		return
	_hovered_cell = cell
	grid_height = grid.height_at(cell) if grid != null else 0
	_place_selector(_hovered_cell, grid_height)

func _on_cell_hover_cleared():
	_hovered_cell = null
	hide()
