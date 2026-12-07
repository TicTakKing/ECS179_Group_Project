class_name ExplorationHudLayout
extends RefCounted

const MARGIN := 6.0


## Use the panel's usual position if free, otherwise try the previous position
## and nearby clear spaces. The other panel can be included as an obstacle.
static func place(
	viewport: Rect2, size: Vector2, preferred: Vector2, previous: Vector2,
	obstacles: Array[Rect2],
) -> Vector2:
	var top_left := viewport.position + Vector2.ONE * MARGIN
	var bottom_right := (viewport.end - Vector2.ONE * MARGIN - size).max(top_left)
	var anchors: Array[Vector2] = [preferred, previous, top_left, bottom_right,
		Vector2(bottom_right.x, top_left.y), Vector2(top_left.x, bottom_right.y)]
	# Edge-aligned positions also find space between actors when corners are busy.
	for obstacle in obstacles:
		for y in [top_left.y, bottom_right.y]:
			anchors.append(Vector2(obstacle.position.x - size.x, y))
			anchors.append(Vector2(obstacle.end.x, y))
		for x in [top_left.x, bottom_right.x]:
			anchors.append(Vector2(x, obstacle.position.y - size.y))
			anchors.append(Vector2(x, obstacle.end.y))
	var best_position := top_left
	var smallest_overlap := INF
	for anchor in anchors:
		var position := anchor.clamp(top_left, bottom_right).round()
		var candidate := Rect2(position, size)
		var overlap := 0.0
		for obstacle in obstacles:
			overlap += candidate.intersection(obstacle).get_area()
		if overlap < smallest_overlap:
			best_position = position
			smallest_overlap = overlap
		if is_zero_approx(overlap):
			break
	return best_position
