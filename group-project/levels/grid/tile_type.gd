## The terrain kinds a grid cell can hold, and what each one means to the rest of the game.
##
## Gameplay meaning only: whether a cell can be walked on and how tall it stands. How a
## terrain *looks* is `TileAtlas`'s business, so the art can change without the rules
## changing, and a generator can produce terrain ids without knowing anything about art.
## Adding a terrain is one entry here plus, if it is drawn, one row mapping in `TileAtlas`.
class_name TileType
extends Object

enum Id {
	VOID,  ## Outside the map: not walkable, not drawn.
	FLOOR,  ## Ground level, walkable.
	WALL,  ## A one-cell-tall solid block.
}

const _INFO: Dictionary = {
	Id.VOID: {"name": &"void", "walkable": false, "height": 0, "drawn": false},
	Id.FLOOR: {"name": &"floor", "walkable": true, "height": 0, "drawn": true},
	Id.WALL: {"name": &"wall", "walkable": false, "height": 1, "drawn": true},
}


static func is_walkable(id: int) -> bool:
	return _INFO[id]["walkable"]


## Height of the cell's top face, in whole cell units above the grid plane.
static func height(id: int) -> int:
	return _INFO[id]["height"]


static func is_drawn(id: int) -> bool:
	return _INFO[id]["drawn"]


static func name_of(id: int) -> StringName:
	return _INFO[id]["name"]
