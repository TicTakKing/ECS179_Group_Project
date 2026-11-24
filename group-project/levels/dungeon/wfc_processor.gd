class_name WFCProcessor extends Node
var _input_image: Image
var _kernel_size : int
var _output_image : Image

var model_thread : Thread
var mutex : Mutex
var generated : bool
var loaded : bool

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
