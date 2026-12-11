class_name DungeonData
extends Resource
## Contract for Alex procgen → your game flow. Fill fields when generator lands.

@export var seed_value: int = 0
@export var rooms: Array[Dictionary] = []
@export var walkable_cells: Array[Vector2i] = []
## Open doorway cell to passage axis (RIGHT for east/west, DOWN for north/south).
@export var doorways: Dictionary[Vector2i, Vector2i] = {}
@export var player_spawn: Vector2i = Vector2i.ZERO
@export var encounter_cells: Array[Vector2i] = []
@export var npc_spawns: Array[Dictionary] = []
## A generated first floor has an exit in place of a boss. Negative coordinates mean no exit.
@export var exit_cell := Vector2i(-1, -1)
## The floor number in endless mode, 0 for story floors
@export var depth := 0
@export var boss_cell: Vector2i = Vector2i.ZERO
@export var boss_encounter: Dictionary = {}
## Endless mode: the boss markers after the first, which is boss_cell. Each fights boss_encounter on its own
@export var extra_boss_cells: Array[Vector2i] = []



func is_valid_layout() -> bool:
	# Real validation (connectivity) lives in procgen; this is a soft gate.
	return not walkable_cells.is_empty() or not rooms.is_empty()
