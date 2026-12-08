## A point for a CameraRig to follow, plus a small lean toward the mouse
## Subclasses say where the point goes and when the mouse may lean the view
class_name CameraAnchor
extends Node3D

@export var rig: CameraRig
## The furthest the view leans, as a share of half the screen
@export_range(0.0, 0.5) var lean_fraction := 0.15
## How far toward the screen edge the mouse can go before the view moves
@export_range(0.0, 0.9) var lean_deadzone := 0.25
## How quickly the lean eases toward the mouse (1/s). Lower is slower
@export var lean_speed := 2.0

var _controller: InputController = null
## False until the mouse moves over the window, so a mouse that was never used leans nowhere
var _mouse_inside := false


func _ready() -> void:
	# Before CombatView (-1), which grows the arena floor to where this is, and before
	# CameraRig (0), which follows it
	process_priority = -2


func bind_input(input: InputController) -> void:
	_controller = input


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_inside = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_inside = false

func _process(delta: float) -> void:
	refresh(delta)


## Moves the anchor and sets the rig's lean. Call it before pointing a rig at this node
## The lean is only written while the rig follows this anchor, because the world rig has two
## anchors that could follow it: this one in exploration, the combat one in an in-place fight
func refresh(delta := 0.0) -> void:
	var centre: Variant = _centre()
	if centre == null:
		return
	global_position = centre
	if rig != null and rig.follow_target() == self:
		var wanted := lean_for(get_viewport().get_mouse_position()) \
				if _lean_allowed() else Vector3.ZERO
		rig.follow_offset = rig.follow_offset.lerp(wanted, 1.0 - exp(-lean_speed * delta))


## Where the anchor goes, or null to stay where it is
func _centre() -> Variant:
	return null


## Whether the mouse may lean the view. Subclasses add their own conditions with super()
func _lean_allowed() -> bool:
	return (_mouse_inside and rig != null and not rig.is_rotating()
			and (_controller == null or not _controller.is_pad_driving()))


## The ground offset for a mouse at this screen position
## Measured from the middle of the screen, never from the cell under the mouse: that cell moves
## with the camera, so the camera would chase it forever
func lean_for(mouse: Vector2) -> Vector3:
	var half_view := get_viewport().get_visible_rect().size * 0.5
	var push := (mouse - half_view) / half_view
	var length := push.length()
	if length <= lean_deadzone:
		return Vector3.ZERO
	push *= minf((length - lean_deadzone) / (1.0 - lean_deadzone), 1.0) / length
	# Flattened camera axes, so the lean stays right after a quarter turn
	var camera := rig.get_node(^"Camera3D") as Camera3D
	var right := camera.global_basis.x
	var down := camera.global_basis.z
	right.y = 0.0
	down.y = 0.0
	var reach := rig.screen_span() * 0.5 * lean_fraction
	return right.normalized() * push.x * reach.x + down.normalized() * push.y * reach.y
