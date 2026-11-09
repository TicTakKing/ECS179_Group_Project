extends Node
## STUB pathfinding service.
## Swap internals for AStarGrid2D / Dominic AIGrid / Logan grid without changing callers.
## Call sites: MoveCommand, exploration click-to-move, AI port.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func find_path(from: Vector2i, to: Vector2i, _blocked: Dictionary = {}) -> Array[Vector2i]:
	if from == to:
		return [from] as Array[Vector2i]
	# Stub: pretend a direct step exists. Real impl returns full walkable route.
	var path: Array[Vector2i] = [from, to]
	return path


func is_walkable(_cell: Vector2i) -> bool:
	return true


func distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func neighbors(cell: Vector2i) -> Array[Vector2i]:
	return [
		cell + Vector2i.UP,
		cell + Vector2i.DOWN,
		cell + Vector2i.LEFT,
		cell + Vector2i.RIGHT,
	] as Array[Vector2i]
