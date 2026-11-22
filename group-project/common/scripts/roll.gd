class_name Roll
extends RefCounted
## One finished dice roll, holding exactly what the dice overlay shows
## Rolling is kept apart from the animation so rules and tests run without any overlay

var sides: int
var faces: Array[int]
var modifier: int
## STR, DEX, INT or empty, which the overlay labels and colors the dice by
var stat: StringName
var total: int


func _init(p_sides: int, p_faces: Array[int], p_modifier := 0, p_stat: StringName = &"") -> void:
	sides = p_sides
	faces = p_faces
	modifier = p_modifier
	stat = p_stat
	total = modifier
	for face in faces:
		total += face


static func of(count: int, sides: int, modifier: int, stat: StringName, rng: RandomNumberGenerator) -> Roll:
	var faces: Array[int] = []
	for _i in count:
		faces.append(rng.randi_range(1, sides))
	return Roll.new(sides, faces, modifier, stat)


## Mean of count dice with sides faces each, before any modifier
static func average(count: int, sides: int) -> float:
	return count * (sides + 1) / 2.0
