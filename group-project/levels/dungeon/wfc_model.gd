class_name WFCModel extends Resource

var kernel_size : int
var wave_width : int
var wave_height : int
var output_image : Image
var analyzer : PatternAnalyzer
var weight_counts : PackedInt32Array
var weight_sums : PackedFloat32Array
var w_log_w_sums : PackedFloat32Array
var entropies : PackedFloat32Array
var stack : Array
var stack_size : int
var wave_area : int


func _init(template : Image, width : int, height : int, size : int) -> void:
	wave_width = width
	wave_height = height
	wave_area = width * height
	kernel_size = size
	
	template.convert(Image.FORMAT_RGBAF)
	analyzer = PatternAnalyzer.new(template, kernel_size)


func run(limit : int, generator_seed : int = 0)-> bool:
	_initialize_values()
	
	var rng := RandomNumberGenerator.new()
	if generator_seed == 0:
		rng.randomize()
	else:
		rng.seed = generator_seed
	
	for s in range(0, limit):
		var node := _select_next_node(rng)
		if node < 0:
			break
			
		_collapse(node, rng)
		if _propagate() == false:
			return false
			
	for i in range(0, wave_area):
		var c := Color(0, 0, 0, 0)
		for p in analyzer.superpatterns:
			if p.wave[i] == 0:
				continue
			c += p.to_color() / weight_counts[i]
		output_image.set_pixel(i % wave_width, int(i / wave_width), c)
			
	return true



func _initialize_values():
	var weight_sum : float = 0
	var w_log_w_sum : float = 0
	
	for p in analyzer.superpatterns:
		p.create_wave(wave_area)
		p.create_scores(wave_area)
		weight_sum += p.weight
		w_log_w_sum += p.w_log_w
	
	var initial_entropy := log(weight_sum) - (w_log_w_sum / weight_sum)
	
	weight_counts = []
	weight_sums = []
	w_log_w_sums = []
	entropies = []
	
	weight_counts.resize(wave_area)
	weight_sums.resize(wave_area)
	w_log_w_sums.resize(wave_area)
	entropies.resize(wave_area)
	
	weight_counts.fill(analyzer.superpatterns.size())
	entropies.fill(initial_entropy)
	weight_sums.fill(weight_sum)
	w_log_w_sums.fill(w_log_w_sum)	
	
	stack = []
	stack.resize(128)
	stack_size = 0
	
	output_image = Image.create_empty(wave_width, wave_height, false, Image.FORMAT_RGBAF)
	output_image.fill(Color(1, 0, 0, 1))

func _select_next_node(rng : RandomNumberGenerator) -> int:
	var min_entropy : float = 1000000.0
	var argmin : int = -1
	
	for i in range(0, wave_area):
		if weight_counts[i] <= 1 or entropies[i] >= min_entropy:
			continue
		var noise := rng.randf() / 1000000.0
		if entropies[i] + noise < min_entropy:
			min_entropy = entropies[i] + noise
			argmin = i

	return argmin

func _collapse(node : int, rng : RandomNumberGenerator):
	var distribution : PackedFloat32Array = []
	
	for p in analyzer.superpatterns:
		distribution.append(p.weight * p.wave[node])
		
	var choice := rng.rand_weighted(distribution)
	
	for i in range(0, analyzer.superpatterns.size()):
		var p := analyzer.superpatterns[i]
		if i == choice:
			continue
		elif p.wave[node] == 0:
			continue
		_ban(node, p)


func _ban(node : int, p : Superpattern):
	p.wave[node] = 0
	p.left.score[node] = 0
	p.right.score[node] = 0
	p.upper.score[node] = 0
	p.lower.score[node] = 0
	
	if stack_size >= stack.size():
		stack.resize(int(stack.size() * 1.5))
	
	stack[stack_size] = [node, p]
	stack_size += 1
	
	weight_counts[node] -= 1
	weight_sums[node] -= p.weight
	w_log_w_sums[node] -= p.w_log_w
	
	entropies[node] = log(weight_sums[node]) - (w_log_w_sums[node] / weight_sums[node])


func _propagate():
	while stack_size > 0:
		var node : int = stack[stack_size - 1][0]
		var p : Superpattern = stack[stack_size - 1][1]
		var node2 : int
		var x := node % wave_width
		stack_size -= 1
		
		node2 = node - x + ((x + wave_width - 1) % wave_width)
		for q in p.left.left_patterns:
			q.right.score[node2] -= 1
			if q.right.score[node2] == 0:
				_ban(node2, q)
		
		node2 = node - x + ((x + 1) % wave_width)
		for q in p.right.right_patterns:
			q.left.score[node2] -= 1
			if q.left.score[node2] == 0:
				_ban(node2, q)
		
		node2 = (node + (wave_area - wave_width)) % wave_area
		for q in p.upper.upper_patterns:
			q.lower.score[node2] -= 1
			if q.lower.score[node2] == 0:
				_ban(node2, q)
		
		node2 = (node + wave_width) % wave_area
		for q in p.lower.lower_patterns:
			q.upper.score[node2] -= 1
			if q.upper.score[node2] == 0:
				_ban(node2, q)
	
	return (weight_counts[0] > 0)
