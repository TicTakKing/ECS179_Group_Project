class_name AIAbility
extends Resource
## An attack as the AI sees it: how far it reaches and how hard it hits

@export var display_name := "Strike"
## Grid steps from the user, so 1 to 1 is melee
@export var min_range := 1
@export var max_range := 1
@export var power := 5
## Hit chance in percent
@export_range(0, 100) var accuracy := 100
## Own turns the ability stays unusable after use
@export var cooldown := 0


## Damage on a hit, not yet capped at the defender's HP
func damage(attacker: AIUnit, defender: AIUnit) -> int:
	return maxi(1, power + attacker.attack - defender.defense)


func in_range(from: Vector2i, to: Vector2i) -> bool:
	var steps := PathGrid.distance(from, to)
	return steps >= min_range and steps <= max_range
