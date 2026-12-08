## Where the exploration camera looks: a weighted middle of the party, leaning a little toward the mouse
class_name PartyCameraAnchor
extends Node3D

@export var party_follow: PartyFollow
@export var rig: CameraRig
@export var leader_weight := 3.0
@export var follower_weight := 1.0
## A follower further off than this counts as being this far, so one left behind can't drag the view
@export var max_follower_pull_cells := 3.0
## The furthest the view leans, as a share of half the screen
@export_range(0.0, 0.5) var lean_fraction := 0.15
## How far toward the screen edge the mouse can go before the view moves
@export_range(0.0, 0.9) var lean_deadzone := 0.25

var _controller: InputController = null
## False until the mouse moves over the window, so a mouse that was never used leans nowhere
var _mouse_inside := false


func _ready() -> void:
	# Before CameraRig, so it reads this frame's position
	process_priority = -1


func bind_input(input: InputController) -> void:
	_controller = input


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_inside = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_inside = false


func _process(_delta: float) -> void:
	refresh()


## Moves the anchor and sets the rig's lean. Main calls this before snapping to it
func refresh() -> void:
	if party_follow == null or not is_instance_valid(party_follow.leader):
		return
	global_position = party_centre()
	if rig != null:
		rig.follow_offset = lean_for(get_viewport().get_mouse_position()) \
				if _lean_allowed() else Vector3.ZERO


func party_centre() -> Vector3:
	var lead := party_follow.leader.global_position
	var pull := Vector3.ZERO
	var total := leader_weight
	for follower in party_follow.followers:
		if not is_instance_valid(follower) or not follower.is_visible_in_tree():
			continue
		var offset: Vector3 = follower.global_position - lead
		pull += offset.limit_length(max_follower_pull_cells * IsoMetrics.CELL) * follower_weight
		total += follower_weight
	return lead + pull / maxf(total, 0.001)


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


func _lean_allowed() -> bool:
	return (_mouse_inside and not rig.is_rotating()
			and GameManager.is_state(GameManager.State.EXPLORATION)
			and (_controller == null or not _controller.is_pad_driving()))
