class_name AbilityData
extends Resource
## One thing a unit can do on its turn: what it costs, what it can reach and the dice it rolls

## ACTION is the turn's normal attack, BONUS_ACTION its special, each usable once per turn
enum Cost { ACTION, BONUS_ACTION, ACTION_AND_BONUS }
enum Target { ENEMY, ALLY, SELF, CELL }
enum Effect { DAMAGE, HEAL }

@export var id: StringName = &""
@export var display_name: String = ""
@export var cost := Cost.ACTION
## CELL aims at walkable terrain, for area abilities that catch enemies near it
@export var target := Target.ENEMY
@export var effect := Effect.DAMAGE
## Grid steps from the user, 0 to 0 for abilities used on yourself
@export var min_range := 1
@export var max_range := 1
## Blocked by walls between user and target, units never block
@export var needs_clear_line := false
@export var dice_count := 1
@export var dice_sides := 6
## Stat whose modifier adds to the dice total
@export var stat := CharacterStats.Stat.NONE
## Cells around the target also hit, 1 being the 3x3 square, 0 for the target alone
@export var area_radius := 0
## Hit chance in percent
@export_range(0, 100) var accuracy := 100
## Applied to the target on use, if set
@export var status: StatusEffectData


## This ability's dice plus the user's modifier for its stat
func roll(user: CharacterStats, rng: RandomNumberGenerator) -> Roll:
	return Roll.of(dice_count, dice_sides, user.modifier(stat), CharacterStats.STAT_LABELS[stat], rng)


## Mean of roll for user, what the AI scores options with
func average(user: CharacterStats) -> float:
	return Roll.average(dice_count, dice_sides) + user.modifier(stat)


## Grid steps from from to to fall within min_range..max_range
func in_range(from: Vector2i, to: Vector2i) -> bool:
	var steps := absi(from.x - to.x) + absi(from.y - to.y)
	return steps >= min_range and steps <= max_range


## Whether a use from one cell reaches the other, by range and by a clear line when it needs one
## paths is the Pathfinder autoload or a PathGrid, passed in since --script runs compile this before autoloads exist
func reaches(from: Vector2i, to: Vector2i, paths) -> bool:
	return in_range(from, to) and (not needs_clear_line or paths.has_clear_line(from, to))


func can_aim_at_cell(from: Vector2i, to: Vector2i, paths) -> bool:
	return target == Target.CELL and paths.is_walkable(to) and reaches(from, to, paths)

## Aimed at an enemy from right beside them, which the player can pick from further off and walk in for
func is_melee() -> bool:
	return target == Target.ENEMY and max_range <= 1
