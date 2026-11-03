class_name PatternAnalyzer extends Resource
var superpatterns : Array[Superpattern] = []
var horizontals : Array[HorizontalStripe] = []
var verticals : Array[VerticalStripe] = []

func _init():
	pass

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
