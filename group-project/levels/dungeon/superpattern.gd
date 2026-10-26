class_name Superpattern extends Resource

var left : VerticalStripe
var right : VerticalStripe
var upper : HorizontalStripe
var lower : HorizontalStripe
var weight : float = 1.0
var w_log_w : float = 0.0
var wave : PackedByteArray


func _init(left_pattern : VerticalStripe, right_pattern : VerticalStripe, upper_pattern : HorizontalStripe, lower_pattern : HorizontalStripe):
	left = left_pattern
	right = right_pattern
	upper = upper_pattern
	lower = lower_pattern


func create_wave(area : int):
	wave = []
	wave.resize(area)
	wave.fill(1)
	
func create_scores(area : int):
	left.score = []
	right.score = []
	upper.score = []
	lower.score = []
	
	left.score.resize(area)
	right.score.resize(area)
	upper.score.resize(area)
	lower.score.resize(area)
	
	left.score.fill(left.left_patterns.size())
	right.score.fill(right.right_patterns.size())
	upper.score.fill(upper.upper_patterns.size())
	lower.score.fill(lower.lower_patterns.size())


func to_color() -> Color:
	return left.kernel.call(0,0)
