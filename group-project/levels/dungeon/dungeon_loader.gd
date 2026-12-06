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
	template.convert(Image.FORMAT_RGBAF)
	color_palette.convert(Image.FORMAT_RGBAF)
	var processor := get_child(0) as WFCProcessor
	processor.set_inputs(template, 3)
	processor.wfc_finished.connect(_postprocess)
	processor.generate(map_width, map_height, generation_seed)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


func _postprocess(output : Image):
	var line := map_width
	var area := map_width * map_height
	as_array = output.get_data().to_color_array()
	colors_as_array = color_palette.get_data().to_color_array()
	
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
	
	for i in range(0, line) :
		shift[disjoint_set.find(line * i)] |= 1
		shift[disjoint_set.find(i)] |= 2
		shift[disjoint_set.find(line - 1 + (line * i))] |= 4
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
	
	GameManager.load_dungeon(data)
