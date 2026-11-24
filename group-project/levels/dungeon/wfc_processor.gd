class_name WFCProcessor extends Node
var _input_image: Image
var _kernel_size : int
var _output_image : Image

var model_thread : Thread
var mutex : Mutex
var generated : bool
var loaded : bool

func _ready() -> void:
	model_thread = Thread.new()
	mutex = Mutex.new()
	loaded = false
	
	mutex.lock()
	generated = false
	mutex.unlock()
	model_thread.start(_generate.bind(_input_image, _kernel_size,64, 64, 3))



func _generate(template : Image, size : int, width : int, height : int, processor_seed : int):
	mutex.lock()
	var wfcmodel := WFCModel.new(template, width, height, size)
	var rng = RandomNumberGenerator.new()
	rng.seed = processor_seed
	var success := false
	while not success:
		success = wfcmodel.run(width * height, rng.randi() | 1)
	
	_output_image = Image.create_empty(width, height, false, Image.FORMAT_RGBAF)
	_output_image.copy_from(wfcmodel.output_image)
	generated = true
	mutex.unlock()
