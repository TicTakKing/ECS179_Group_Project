class_name PatternAnalyzer extends Resource

var superpatterns : Array[Superpattern] = []
var horizontals : Array[HorizontalStripe] = []
var verticals : Array[VerticalStripe] = []

func _init(template : Image, kernel_size : int):
	if template.get_format() != Image.FORMAT_RGBAF or kernel_size < 2:
		return

	var template_width := template.get_width()
	var template_height := template.get_height()
	var template_dimensions := Vector2i(template_width, template_height)
	var template_color_data := template.get_data().to_color_array()

	for j in range(0, template_height):
		var left := _register_vertical(
				VerticalStripe.new(template_color_data, template_dimensions, Vector2i(0, j), kernel_size)
		)
		for i in range(0, template_width):
			var right := _register_vertical(
					VerticalStripe.new(template_color_data, template_dimensions, Vector2i(i + 1, j), kernel_size)
			)
			var upper := _register_horizontal(
					HorizontalStripe.new(template_color_data, template_dimensions, Vector2i(i, j), kernel_size)
			)
			var lower := _register_horizontal(
					HorizontalStripe.new(template_color_data, template_dimensions, Vector2i(i, j + 1), kernel_size)
			)

			_register_superpattern(Superpattern.new(left, right, upper, lower))
			left = right

	for p in superpatterns:
		p.left = p.left.copy()
		p.right = p.right.copy()
		p.upper = p.upper.copy()
		p.lower = p.lower.copy()

func _register_superpattern(s : Superpattern):
	for s2 in superpatterns:
		if s2.left == s.left and s2.right == s.right and s2.upper == s.upper and s2.lower == s.lower:
			s2.weight += 1.0
			s2.w_log_w = s2.weight * log(s2.weight)
			return

	superpatterns.append(s)
	s.left.right_patterns.append(s)
	s.right.left_patterns.append(s)
	s.upper.lower_patterns.append(s)
	s.lower.upper_patterns.append(s)
	return


func _register_vertical(v : VerticalStripe) -> VerticalStripe:
	for v2 in verticals:
		if v2.equals(v):
			return v2

	verticals.append(v)
	return v


func _register_horizontal(h : HorizontalStripe) -> HorizontalStripe:
	for h2 in horizontals:
		if h2.equals(h):
			return h2

	horizontals.append(h)
	return h


func release_patterns() -> void:
	# Copied stripes share these arrays. Clear them to break the references from
	# superpatterns to their stripes and back before releasing the graph.
	for stripe in horizontals:
		stripe.upper_patterns.clear()
		stripe.lower_patterns.clear()
	for stripe in verticals:
		stripe.left_patterns.clear()
		stripe.right_patterns.clear()
	superpatterns.clear()
	horizontals.clear()
	verticals.clear()
