class_name WFCProcessor extends Node

var _input_image: Image
var _kernel_size : int
var _output_image : Image

var model_thread : Thread
var mutex : Mutex
var generated : bool
var loaded : bool

signal wfc_finished(output : Image)


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	model_thread = Thread.new()
	mutex = Mutex.new()
	loaded = false
	
	mutex.lock()
	generated = false
	mutex.unlock()


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(_delta: float) -> void:
	if loaded:
		return
	
	if not mutex.try_lock():
		return
	
	if not generated:
		mutex.unlock()
		return
	
	model_thread.wait_to_finish()
	mutex.unlock()
	
	loaded = true
	wfc_finished.emit(_output_image)
	return


func set_inputs(input_image: Image, kernel_size : int):
	mutex.lock()
	_input_image = input_image
	_kernel_size = kernel_size
	mutex.unlock()


func generate(width : int, height : int, processor_seed : int):
	model_thread.start(_generate.bind(_input_image, _kernel_size, width, height, processor_seed))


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
