class_name AIUnit
extends RefCounted
## One combatant as the AI sees it, filled in from whatever combat uses for characters

enum Team { PARTY, ENEMY }

var display_name: String
var team: Team
var cell: Vector2i
var max_hp := 20
var hp := 20
var attack := 0
var defense := 0
## Grid steps per turn
var move_range := 4
var abilities: Array[AIAbility] = []
## Own turns left before each ability is usable again, missing means ready
var cooldowns: Dictionary[AIAbility, int] = {}


func _init(p_display_name: String, p_team: Team, p_cell: Vector2i) -> void:
	display_name = p_display_name
	team = p_team
	cell = p_cell


## Knocked out party members and dead enemies both read as down
func is_down() -> bool:
	return hp <= 0


func ready_abilities() -> Array[AIAbility]:
	var ready: Array[AIAbility] = []
	for ability in abilities:
		if cooldowns.get(ability, 0) == 0:
			ready.append(ability)
	return ready
