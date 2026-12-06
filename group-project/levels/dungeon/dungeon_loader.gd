class_name DungeonLoader extends Node


@export var template : Image
@export var color_palette : Image
@export var colors_as_array : PackedColorArray
@export var as_array : PackedColorArray
@export var generation_seed : int
@export var feature_seed : int
@export var map_width : int
@export var map_height : int
var disjoint_set : DisjointSet
var shift : PackedByteArray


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
	var area := map_width * map_height
	var data := DungeonData.new()
	var rng := RandomNumberGenerator.new()
	var features : PackedByteArray = []
	var shuffled_array : PackedInt32Array = []
	
	data.seed_value = generation_seed
	rng.seed = feature_seed
	
	as_array = output.get_data().to_color_array()
	colors_as_array = color_palette.get_data().to_color_array()
	disjoint_set = DisjointSet.new(area)
	_unify_regions(map_width, area)
	
	shift = []
	shift.resize(area)
	shift.fill(0)	
	_mark_shifts(map_width, area)
	
	features.resize(area)
	features.fill(0)
	shuffled_array.resize(area)
	for i in range(0, area):
		shuffled_array[i] = i
	for i in range(area - 1, 1, -1):
		var j := rng.randi_range(0, i)
		var temp := shuffled_array[i]
		shuffled_array[i] = shuffled_array[j]
		shuffled_array[j] = temp
	
	for i in range(0, area):
		var j := shuffled_array[i]
		var head := disjoint_set.find(j)
		if as_array[j].is_equal_approx(colors_as_array[2]) and features[head] & 1 == 0:
				as_array[j] = colors_as_array[3]
				features[head] |= 1
			
	for i in range(0, area):
		var head := disjoint_set.find(i)
		var c := as_array[i]
		var x_offset = map_width if shift[head] & 1 == 1 else 0
		var y_offset = map_height if shift[head] & 2 == 2 else 0
		if c.is_equal_approx(colors_as_array[0]) or c.is_equal_approx(colors_as_array[3]):
			data.walkable_cells.append(Vector2i((i % map_width) + x_offset, (i / map_width) + y_offset))
	
	GameManager.load_dungeon(data)
	_debug_print_output(output)

func _unify_regions(line : int, area : int):
	var ext_path_color := colors_as_array[0]
	for i in range(0, area):
		var left_edge := (i % line == 0)
		var right_edge := (i % line == line - 1)
		var lower_edge := (i + line >= area)
		if not right_edge:
			_merge_on_matching_pair(i, i + 1, ext_path_color, as_array[i], as_array[i + 1])
		elif not lower_edge:
			_merge_along_edge(i, i + line, i + 1 - line, i + 1, ext_path_color)
		
		if not lower_edge:
			_merge_on_matching_pair(i, i + line, ext_path_color, as_array[i], as_array[i + line])
		elif not right_edge:
			_merge_along_edge(i, i + 1, i + line - area, i + line + 1 - area, ext_path_color)
		
		if not lower_edge and not right_edge:
			_merge_on_matching_pair(i, i + line + 1, ext_path_color, as_array[i], as_array[i + line + 1])
		
		if not lower_edge and not left_edge:
			_merge_on_matching_pair(i, i + line - 1, ext_path_color, as_array[i], as_array[i + line - 1])


func _merge_on_matching_pair(u : int, v : int, c1 : Color, c2 : Color, c3 : Color):
	var p := c1.is_equal_approx(c2)
	var q := c2.is_equal_approx(c3)
	var r := c3.is_equal_approx(c1)
	if (p or q or r) and not (p and q):
		disjoint_set.union(u, v)


func _merge_along_edge(u1 : int, v1 : int, u2 : int, v2 : int, c : Color):
	var p := as_array[u1].is_equal_approx(c)
	var q := as_array[v1].is_equal_approx(c)
	var r := as_array[u2].is_equal_approx(c)
	var s := as_array[v2].is_equal_approx(c)
	if (p and q) and not (r and s):
		disjoint_set.union(u1, v1)
	elif (r and s) and not (p and q):
		disjoint_set.union(u2, v2)


func _mark_shifts(line, area):
	for i in range(0, line) :
		shift[disjoint_set.find(line * i)] |= 1
		shift[disjoint_set.find(i)] |= 2
		shift[disjoint_set.find(line - 1 + (line * i))] |= 4
		shift[disjoint_set.find(i + (area - line))] |= 8
	
	for i in range(area - 2, -1, -1):
		var head := disjoint_set.find(i)
		if i + line < area:
			if shift[head] & 10 == 0:
				shift[head] |= shift[disjoint_set.find(i + line)] & 10
			if shift[head] & 5 == 0:
				shift[head] |= shift[disjoint_set.find(i + line)] & 5
		if i % line < line - 1:
			if shift[head] & 10 == 0:
				shift[head] |= shift[disjoint_set.find(i + 1)] & 10
			if shift[head] & 5 == 0:
				shift[head] |= shift[disjoint_set.find(i + 1)] & 5


func _debug_print_output(output : Image):
	var test_out := Sprite3D.new()
	add_child(test_out)
	test_out.texture = ImageTexture.create_from_image(output)
	test_out.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	test_out.axis = 1
	test_out.position.y += 5
	
