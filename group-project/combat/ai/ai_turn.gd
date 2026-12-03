class_name AITurn
extends RefCounted
## One fighter's planned turn: walk to move_to, then use the action and bonus action from there

var actor: Character
## Cell the abilities are used from, the actor's own cell when it doesn't move
var move_to: Vector2i
## Null when the turn has no action
var action: AbilityData
var action_target: Character
## Null when the turn has no bonus action
var bonus: AbilityData
var bonus_target: Character
var score := 0.0


func _init(p_actor: Character, p_move_to: Vector2i) -> void:
	actor = p_actor
	move_to = p_move_to
