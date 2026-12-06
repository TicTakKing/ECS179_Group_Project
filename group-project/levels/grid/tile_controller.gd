## Owns the world's `GridModel` and hands it to everything that consumes one.
##
## This is the only node that creates or swaps the grid. On a swap it gives the new model to
## the renderer, re-registers the characters standing in the world, and announces it on
## `EventBus.grid_ready` for services such as `Pathfinder`, so nothing has to find the grid
## by node path.
##
## Generation plugs in here and nowhere else: `GameManager.load_dungeon(data)` emits
## `EventBus.dungeon_loaded`, and this rebuilds the grid from that `DungeonData`. Until a
## dungeon is loaded the world shows `PLACEHOLDER_WALLS`, so everything downstream can be
## built and tested without the generator.
class_name TileController
extends Node

## Wall blocks on an otherwise open one-screen floor: the stand-in layout until the
## generator lands. Kept clear of the rows and columns `common/tests/camera_contract.gd`
## measures along.
const PLACEHOLDER_WALLS: Array[Rect2i] = [
	Rect2i(4, 5, 5, 3),
	Rect2i(12, 10, 6, 3),
	Rect2i(16, 5, 2, 2),
]

@export var renderer: GridRenderer
## Parent of the world's characters. Any child with a `grid` and a `cell` is registered.
@export var characters: Node

var model: GridModel
var _doorway_art: Node3D


func _ready() -> void:
	EventBus.dungeon_loaded.connect(_on_dungeon_loaded)
	var pending := GameManager.current_dungeon as DungeonData
	if pending != null:
		load_dungeon(pending)
	else:
		set_model(placeholder_layout())


static func placeholder_layout() -> GridModel:
	var grid := GridModel.new(Rect2i(Vector2i.ZERO, IsoMetrics.VIEW_TILES), TileType.Id.FLOOR)
	for area: Rect2i in PLACEHOLDER_WALLS:
		grid.fill_rect(area, TileType.Id.WALL)
	return grid


func load_dungeon(data: DungeonData) -> void:
	set_model(GridModel.from_dungeon_data(data), data.doorways)


func set_model(next: GridModel, doorways: Dictionary[Vector2i, Vector2i] = {}) -> void:
	if model != null:
		model.clear_occupants()
	model = next
	if renderer != null:
		renderer.model = next
		_replace_doorway_art(doorways)
	_register_occupants()
	EventBus.grid_ready.emit(next)


func _replace_doorway_art(doorways: Dictionary[Vector2i, Vector2i]) -> void:
	if is_instance_valid(_doorway_art):
		renderer.remove_child(_doorway_art)
		_doorway_art.queue_free()
		_doorway_art = null
	if doorways.is_empty():
		return
	_doorway_art = DoorwayArt.build(doorways)
	renderer.add_child(_doorway_art)


func _register_occupants() -> void:
	if characters == null:
		return
	for child: Node in characters.get_children():
		if "grid" in child and "cell" in child:
			child.grid = model
			model.move_occupant(child, child.cell)


func _on_dungeon_loaded(data: Resource) -> void:
	var dungeon := data as DungeonData
	if dungeon == null:
		push_warning("TileController: dungeon_loaded carried no DungeonData")
		return
	load_dungeon(dungeon)
