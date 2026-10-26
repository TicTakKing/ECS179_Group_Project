class_name HorizontalStripe extends Subpattern

var upper_patterns : Array[Superpattern] = []
var lower_patterns : Array[Superpattern] = []


func _init(template : PackedColorArray, template_dimensions : Vector2i, location : Vector2i, pattern_size : int):
	super(template, template_dimensions, location, Vector2i(pattern_size, pattern_size - 1))
	
	copy_constructor = func() -> HorizontalStripe:
		return HorizontalStripe.new(template, template_dimensions, location, pattern_size)


func copy() -> HorizontalStripe:
	var h : HorizontalStripe = copy_constructor.call()
	h.upper_patterns = upper_patterns
	h.lower_patterns = lower_patterns
	return h
	
