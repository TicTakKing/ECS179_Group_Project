class_name AIAction
extends RefCounted
## One turn's decision: where to move, then what to use on whom

var actor: AIUnit
var move_to: Vector2i
## Route from the actor's cell to move_to with both ends included
var path: Array[Vector2i] = []
## Null when the turn is only a move or a wait
var ability: AIAbility
## Null when ability is null
var target: AIUnit
var score := 0.0


func _init(p_actor: AIUnit, p_move_to: Vector2i, p_ability: AIAbility = null, p_target: AIUnit = null) -> void:
	actor = p_actor
	move_to = p_move_to
	ability = p_ability
	target = p_target
