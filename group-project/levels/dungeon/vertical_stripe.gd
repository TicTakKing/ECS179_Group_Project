class_name VerticalStripe extends Subpattern

var left_patterns : Array[Superpattern] = []
var right_patterns : Array[Superpattern] = []


func _init(template : PackedColorArray, template_dimensions : Vector2i, location : Vector2i, pattern_size : int):
	super(template, template_dimensions, location, Vector2i(pattern_size - 1, pattern_size))
	
	copy_constructor = func() -> VerticalStripe:
		return VerticalStripe.new(template, template_dimensions, location, pattern_size)


func copy() -> VerticalStripe:
	var v : VerticalStripe = copy_constructor.call()
	v.left_patterns = left_patterns
	v.right_patterns = right_patterns
	return v
