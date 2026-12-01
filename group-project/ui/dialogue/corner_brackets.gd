class_name CornerBrackets
extends Control
## Four L-shaped brackets at the corners of its own rect, with the edges between them left
## open. That is the dialogue box's frame: not a continuous border, so not a 9-patch, so
## not a stylebox in the theme -- it needs a node that knows where the corners are.
##
## `piece` is the top-left corner's art, mirrored into the other three. While it is null
## the brackets are drawn as lines, which is a placeholder for the GUI pixel-art tileset
## and not a style anyone decided on.

## Top-left corner art. The other three corners are this, flipped. Every corner being the
## same texture is what keeps the four of them consistent when the art lands.
@export var piece: Texture2D = null:
	set(value):
		piece = value
		queue_redraw()

## How far each bracket runs along the edge, in design pixels. Ignored once `piece` is set,
## since the art's own size decides it.
@export var arm_length: int = 10:
	set(value):
		arm_length = maxi(1, value)
		queue_redraw()

## Stroke width of the placeholder lines.
@export var thickness: int = 2:
	set(value):
		thickness = maxi(1, value)
		queue_redraw()

@export var color: Color = UiDesign.BORDER:
	set(value):
		color = value
		queue_redraw()


## The four corners, as unit offsets, so each one is both a position and a mirror.
const CORNERS: Array[Vector2i] = [
	Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)
]


func _ready() -> void:
	# The brackets mark the box's extent, so they must never eat a click meant for a choice
	# row underneath them.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	if piece != null:
		_draw_art()
	else:
		_draw_placeholder()


## One texture in four corners. Mirroring by transform rather than by four exported
## textures means the art cannot drift out of agreement with itself.
func _draw_art() -> void:
	var art := piece.get_size()
	for corner: Vector2i in CORNERS:
		var flip := Vector2(1.0 - corner.x * 2.0, 1.0 - corner.y * 2.0)
		var origin := Vector2(corner.x * size.x, corner.y * size.y)
		draw_set_transform(origin, 0.0, flip)
		draw_texture_rect(piece, Rect2(Vector2.ZERO, art), false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_placeholder() -> void:
	var arm := float(mini(arm_length, int(minf(size.x, size.y) / 2.0)))
	var t := float(thickness)
	# Each corner is two rectangles rather than a polyline, so the stroke stays exactly
	# `thickness` pixels wide and lands on whole pixels at every scale factor.
	for corner: Vector2i in CORNERS:
		var x := corner.x * size.x
		var y := corner.y * size.y
		var dx := -1.0 if corner.x == 1 else 1.0
		var dy := -1.0 if corner.y == 1 else 1.0
		draw_rect(_span(x, y, dx * arm, dy * t), color)
		draw_rect(_span(x, y, dx * t, dy * arm), color)


## A rect from a corner outward, normalised so a negative extent still produces a
## positive-size rect that `draw_rect` will fill.
func _span(x: float, y: float, w: float, h: float) -> Rect2:
	return Rect2(minf(x, x + w), minf(y, y + h), absf(w), absf(h))
