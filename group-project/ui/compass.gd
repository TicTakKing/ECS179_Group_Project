class_name Compass
extends Node2D

enum Direction { NORTH, WEST, SOUTH, EAST }
var current_direction: Direction

@export var animation_player : AnimationPlayer


func _ready() -> void:
	hide()
	current_direction = Direction.NORTH


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	if not (GameManager.is_state(GameManager.State.COMBAT) or GameManager.is_state(GameManager.State.EXPLORATION)):
		hide()
		return
	show()
	if Input.is_action_just_pressed("camera_rotate_right"):
		if current_direction == Direction.NORTH:
			animation_player.play("north_to_east")
			current_direction = Direction.EAST
		elif current_direction == Direction.EAST:
			animation_player.play("east_to_south")
			current_direction = Direction.SOUTH
		elif current_direction == Direction.SOUTH:
			animation_player.play("south_to_west")
			current_direction = Direction.WEST
		elif current_direction == Direction.WEST:
			animation_player.play("west_to_north")
			current_direction = Direction.NORTH
	if Input.is_action_just_pressed("camera_rotate_left"):
		if current_direction == Direction.NORTH:
			animation_player.play("north_to_west")
			current_direction = Direction.WEST
		elif current_direction == Direction.WEST:
			animation_player.play("west_to_south")
			current_direction = Direction.SOUTH
		elif current_direction == Direction.SOUTH:
			animation_player.play("south_to_east")
			current_direction = Direction.EAST
		elif current_direction == Direction.EAST:
			animation_player.play("east_to_north")
			current_direction = Direction.NORTH
