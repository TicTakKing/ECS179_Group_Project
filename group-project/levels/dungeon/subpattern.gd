@abstract
class_name Subpattern extends Resource

var kernel : Callable
var copy_constructor : Callable
var score : PackedInt32Array


@abstract func copy() -> Subpattern


func _init(template : PackedColorArray, template_dimensions : Vector2i, location : Vector2i, size : Vector2i):
	var scanner := func(i : int, j : int, s : Vector2i) -> Color:
		if i < 0 or j < 0 or i >= s.x or j >= s.y:
			return Color(0,0,0,0)
		return template[(location.x + i) % template_dimensions.x + ((location.y + j) % template_dimensions.y) * template_dimensions.x]
		
	kernel = scanner.bind(size)


func equals(arg : Subpattern) -> bool:
	var size : Vector2i = kernel.get_bound_arguments()[0]
	if size != arg.kernel.get_bound_arguments()[0]:
		return false
	
	for j in range(0, size.y):
		for i in range(0, size.x):
			if not kernel.call(i,j).is_equal_approx(arg.kernel.call(i,j)):
				return false
	
	return true


func write() -> Image:
	var size : Vector2i = kernel.get_bound_arguments()[0]
	var output := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBAF)
	
	for j in range(0, size.y):
		for i in range(0, size.x):
			output.set_pixel(i, j, kernel.call(i,j))
	
	return output
