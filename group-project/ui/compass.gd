class_name Compass
extends Node2D
## Turns with the exploration camera, showing which way the view faces

## Camera steps in turning-right order, 0 being the view the run starts in
const NAMES: Array[String] = ["north", "east", "south", "west"]

@export var animation_player : AnimationPlayer
const RIGHT_MARGIN := 12.0


@onready var _sprite: Sprite2D = $Sprite2D

var _step := 0


func _ready() -> void:
	hide()
	get_viewport().size_changed.connect(_pin_to_right_edge)
	_pin_to_right_edge()
	var rig := get_node_or_null(^"../../World/CameraRig") as CameraRig
	if rig != null:
		_step = rig.yaw_steps
		rig.yaw_turning.connect(_on_yaw_turning)


func _process(_delta: float) -> void:
	visible = GameManager.is_state(GameManager.State.COMBAT) or GameManager.is_state(GameManager.State.EXPLORATION)

func _pin_to_right_edge() -> void:
	var frame_width := _sprite.texture.get_width() / float(_sprite.hframes) * _sprite.scale.x
	_sprite.position.x = get_viewport().get_visible_rect().size.x - RIGHT_MARGIN - frame_width / 2.0


## Follows the camera's own turns, so a press the camera ignores never moves the compass
func _on_yaw_turning(to_steps: int) -> void:
	var from := _step
	_step = to_steps
	if from == to_steps or animation_player == null:
		return
	var turn := "%s_to_%s" % [NAMES[from], NAMES[to_steps]]
	if animation_player.has_animation(turn):
		animation_player.play(turn)
		return
	# A snap across two steps has no animation of its own, so land on the end of one that arrives there
	animation_player.play("%s_to_%s" % [NAMES[(to_steps + 1) % NAMES.size()], NAMES[to_steps]])
	animation_player.seek(animation_player.current_animation_length, true)
