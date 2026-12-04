class_name DungeonLoader extends Node


@export var template : Image
@export var color_palette : Image
@export var colors_as_array : PackedColorArray
@export var as_array : PackedColorArray
@export var template_as_array : PackedColorArray
@export var generation_seed : int

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	template.convert(Image.FORMAT_RGBAF)
	color_palette.convert(Image.FORMAT_RGBAF)
	var processor := get_child(0) as WFCProcessor
	processor.set_inputs(template, 3)
	processor.wfc_finished.connect(_postprocess)
	processor.generate(48, 48, generation_seed)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


func _postprocess(output : Image):
	as_array = output.get_data().to_color_array()
	colors_as_array = color_palette.get_data().to_color_array()
	template_as_array = template.get_data().to_color_array()
	var palette_array = color_palette.get_data().to_color_array()
	var data := DungeonData.new()
	data.seed_value = generation_seed
	for j in range(0, output.get_height()):
		for i in range(0, output.get_width()):
			var c := output.get_pixel(i, j)
			if c.is_equal_approx(palette_array[0]) or c.is_equal_approx(palette_array[3]):
				data.walkable_cells.append(Vector2i(i, j))
	
	GameManager.load_dungeon(data)
