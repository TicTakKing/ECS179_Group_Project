class_name DungeonLoader extends Node


@export var template : Image
@export var color_palette : Image
@export var colors_as_array : PackedColorArray
@export var as_array : PackedColorArray
@export var generation_seed : int
@export var map_width : int
@export var map_height : int

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	var processor := get_child(0) as WFCProcessor
	processor.set_inputs(template, 3)
	processor.wfc_finished.connect(_postprocess)
	processor.generate(map_width, map_height, generation_seed)

func _postprocess(output: Image) -> void:
	if output == null or output.get_size() != Vector2i(map_width, map_height):
		push_warning("Dungeon generation failed. Keeping the existing map.")
		return
	if color_palette == null or color_palette.get_width() * color_palette.get_height() < 4:
		push_warning("Dungeon color palette is incomplete. Keeping the existing map.")
		return

	var line := map_width
	var area := map_width * map_height
	as_array = output.get_data().to_color_array()
	var palette := color_palette.duplicate() as Image
	palette.convert(Image.FORMAT_RGBAF)
	colors_as_array = palette.get_data().to_color_array()

	var data := DungeonData.new()
	data.seed_value = generation_seed

	var disjoint_set = DisjointSet.new(area)
	for i in range(0, area):
		var c := as_array[i]
		if c.is_equal_approx(colors_as_array[0]):
			continue

		var left_edge := (i % line == 0)
		var right_edge := (i % line == line - 1)
		var lower_edge := (i + line >= area)
		if not right_edge:
			if c.is_equal_approx(as_array[i + 1]):
				disjoint_set.union(i, i + 1)
		if not lower_edge:
			if c.is_equal_approx(as_array[i + line]):
				disjoint_set.union(i, (i + line) % (area))
		if not lower_edge and not right_edge:
			if c.is_equal_approx(as_array[i + line + 1]):
				disjoint_set.union(i, i + line + 1)
		if not lower_edge and not left_edge:
			if c.is_equal_approx(as_array[i + line - 1]):
				disjoint_set.union(i, i + line - 1)

	var shift : PackedByteArray = []
	shift.resize(area)
	shift.fill(0)

	for i in range(map_height):
		shift[disjoint_set.find(line * i)] |= 1
		shift[disjoint_set.find(line - 1 + (line * i))] |= 4
	for i in range(line):
		shift[disjoint_set.find(i)] |= 2
		shift[disjoint_set.find(i + (area - line))] |= 8

	for i in range(area - 2, -1, -1):
		var head := disjoint_set.find(i)
		if i + line < area and shift[head] & 10 == 0:
			shift[head] |= shift[disjoint_set.find(i + line)] & 10
		if i % line < line - 1 and shift[head] & 5 == 0:
			shift[head] |= shift[disjoint_set.find(i + 1)] & 5

	for i in range(0, area):
		var head := disjoint_set.find(i)
		var c := as_array[i]
		var x_offset = map_width if shift[head] & 1 == 1 else 0
		var y_offset = map_height if shift[head] & 2 == 2 else 0
		if c.is_equal_approx(colors_as_array[0]) or c.is_equal_approx(colors_as_array[3]):
			data.walkable_cells.append(Vector2i((i % line) + x_offset, (i / line) + y_offset))

	if not _is_connected(data.walkable_cells):
		push_warning("Generated dungeon has no connected walkable layout. Keeping the existing map.")
		return
	if not data.walkable_cells.has(data.player_spawn):
		data.player_spawn = data.walkable_cells[0]
	GameManager.load_dungeon(data)


static func _is_connected(cells: Array[Vector2i]) -> bool:
	if cells.is_empty():
		return false
	var unvisited: Dictionary[Vector2i, bool] = {}
	for cell in cells:
		unvisited[cell] = true
	var frontier: Array[Vector2i] = [cells[0]]
	unvisited.erase(cells[0])
	while not frontier.is_empty():
		var cell: Vector2i = frontier.pop_back()
		for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var neighbor := cell + direction
			if unvisited.erase(neighbor):
				frontier.append(neighbor)
	return unvisited.is_empty()
