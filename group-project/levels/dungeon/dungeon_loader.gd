class_name DungeonLoader extends Node


@export var template : Image
@export var color_palette : Image
@export var as_array : PackedColorArray

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	var processor := get_child(0) as WFCProcessor
	processor.set_inputs(template, 3)
	processor.wfc_finished.connect(_postprocess)
	processor.generate(64, 64, 999999)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


func _postprocess(output : Image):
	as_array = output.get_data().to_color_array()
	
