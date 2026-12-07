class_name UsesPips
extends Control
## A row of pips for a limited ability: one per use the archetype grants, filled for the
## ones still left.
##
## Strong attacks are spell slots refilled at pyres rather than cooldowns (team decision),
## so what the player needs to see is a count, not a timer. A row of pips reads at a glance
## at 640x480 in a way a "2/3" would not, and it costs no font.
##
## Unlimited abilities show nothing at all: an empty row would read as an ability with no
## uses left, which is the opposite of the truth.

## Side of one pip, in design pixels.
const PIP := 3
## Gap between pips.
const GAP := 2
## Inset from the corner of whatever the row is pinned to.
const INSET := 2

var _max_uses: int = 0
var _uses_left: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A bare child of a Button is laid out by nobody, so without this the row sits at the
	# button's origin and spills over its neighbour. Pinned to the bottom-right corner
	# instead, where it is clear of a centred label.
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT, true)
	_place()


## `maximum` of zero or less means unlimited, which draws nothing.
func set_uses(uses_left: int, maximum: int) -> void:
	_max_uses = maxi(0, maximum)
	_uses_left = clampi(uses_left, 0, _max_uses)
	custom_minimum_size = Vector2(
		float(maxi(0, _max_uses * PIP + maxi(0, _max_uses - 1) * GAP)), float(PIP)
	)
	visible = _max_uses > 0
	_place()
	queue_redraw()


## Parks the row in the bottom-right corner of its parent at its own measured size.
func _place() -> void:
	if not is_node_ready():
		return
	var wanted := custom_minimum_size
	offset_left = -wanted.x - INSET
	offset_top = -wanted.y - INSET
	offset_right = -float(INSET)
	offset_bottom = -float(INSET)


func _draw() -> void:
	for i in _max_uses:
		var filled := i < _uses_left
		draw_rect(
			Rect2(float(i * (PIP + GAP)), 0.0, float(PIP), float(PIP)),
			UiDesign.ACCENT if filled else UiDesign.DISABLED
		)
