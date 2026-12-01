class_name SpeakerTab
extends Control
## The speaker's name in a tab notched into the top-left of the dialogue box, overlapping
## the top edge, with its trailing corner chamfered.
##
## It sizes itself to the name with a minimum width, so a one-word speaker and a long one
## both look deliberate. The chamfer is drawn (and later lives in the art): rotating a node
## to fake it would put the pixel grid at an angle, which is the one thing a pixel-art UI
## cannot survive.

## Narrowest the tab gets, in design pixels, however short the name is.
@export var min_tab_width: int = 48:
	set(value):
		min_tab_width = maxi(0, value)
		_resize()

## How far the trailing edge slopes in across the tab's height.
@export var chamfer: int = 6:
	set(value):
		chamfer = maxi(0, value)
		_resize()
		queue_redraw()

## Space either side of the name.
@export var padding: int = 4:
	set(value):
		padding = maxi(0, value)
		_resize()

@export var fill: Color = UiDesign.PANEL:
	set(value):
		fill = value
		queue_redraw()

@export var border: Color = UiDesign.BORDER:
	set(value):
		border = value
		queue_redraw()

var _label: Label = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = get_node_or_null("Name") as Label
	_resize()


## The name shown. Empty hides the whole tab, because an empty chamfered box reads as a
## graphical glitch rather than as a speaker with no name.
func set_speaker(speaker: String) -> void:
	if _label == null:
		return
	_label.text = speaker
	visible = speaker != ""
	_resize()


func _resize() -> void:
	if _label == null:
		return
	var text := _label.get_combined_minimum_size()
	custom_minimum_size = Vector2(
		maxf(float(min_tab_width), text.x + padding * 2.0 + chamfer),
		text.y + padding
	)
	# The label is a bare child of a Control rather than of a container, so nothing lays it
	# out: it gets its position and its size set here or it draws nothing.
	_label.size = text
	_label.position = Vector2(float(padding), float(padding) * 0.5)


func _draw() -> void:
	# Top edge straight, trailing edge sloping in, so the tab reads as notched into the
	# frame rather than stuck on top of it.
	var points := PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(size.x - chamfer, 0.0),
		Vector2(size.x, size.y),
		Vector2(0.0, size.y),
	])
	draw_colored_polygon(points, fill)
	# Open along the bottom, where the tab meets the box's own top edge.
	draw_polyline(
		PackedVector2Array([points[3], points[0], points[1], points[2]]), border, 1.0
	)
