class_name WFCProcessor extends Node

signal wfc_finished(output: Image)

const MAX_ATTEMPTS := 4

var _input_image: Image
var _kernel_size: int
var _model_thread := Thread.new()


func _ready() -> void:
	# The world is hidden and disabled at the title screen, but the worker still finishes there.
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func _process(_delta: float) -> void:
	if _model_thread.is_alive():
		return
	set_process(false)
	var output := _model_thread.wait_to_finish() as Image
	wfc_finished.emit(output)


func _exit_tree() -> void:
	set_process(false)
	if _model_thread.is_started():
		_model_thread.wait_to_finish()


func set_inputs(input_image: Image, kernel_size: int) -> void:
	_input_image = input_image
	_kernel_size = kernel_size


func generate(width: int, height: int, seed_value: int) -> void:
	if _model_thread.is_started():
		return
	if (_input_image == null or _input_image.is_empty() or _kernel_size < 2
			or _input_image.get_width() < _kernel_size or _input_image.get_height() < _kernel_size
			or width <= 0 or height <= 0):
		wfc_finished.emit(null)
		return
	var template := _input_image.duplicate() as Image
	var worker := _generate.bind(template, _kernel_size, width, height, seed_value)
	if _model_thread.start(worker) != OK:
		wfc_finished.emit(null)
		return
	set_process(true)


static func _generate(template: Image, size: int, width: int, height: int, seed_value: int) -> Image:
	var model := WFCModel.new(template, width, height, size)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var output: Image
	for _attempt in MAX_ATTEMPTS:
		if model.run(width * height, rng):
			output = model.output_image
			break
	model.analyzer.release_patterns()
	return output
