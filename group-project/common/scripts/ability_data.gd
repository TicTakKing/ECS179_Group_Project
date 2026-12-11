class_name AbilityData
extends Resource
## One thing a unit can do on its turn: what it costs, what it can reach and the dice it rolls

## ACTION is the turn's normal attack, BONUS_ACTION its special, each usable once per turn
enum Cost { ACTION, BONUS_ACTION, ACTION_AND_BONUS }
enum Target { ENEMY, ALLY, SELF, CELL }
## NONE rolls nothing and only applies its status, like Bless
enum Effect { DAMAGE, HEAL, NONE }
## Who an area catches, relative to whoever uses it
enum Affects { ENEMIES, ALLIES, ALL }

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
## What the ability is made of, for synergies. Weapon hits and utility stay NONE. Its status has the
## same element or NONE
@export var element := Element.Type.NONE
## Cells around the target also hit, 1 being the 3x3 square, 0 for the target alone
@export var area_radius := 0
## Who an area catches. Fireball and other attacks stay on ENEMIES
@export var affects := Affects.ENEMIES
## The area's footprint around the aimed cell, out to area_radius
@export var area_shape := GridModel.AreaShape.SQUARE
## Percent chance each target gets the status
@export_range(0, 100) var status_chance := 100
## Removes every harmful status from the target, for Cleanse
@export var cleanses := false
## Applied to the target on use, if set
@export var status: StatusEffectData
## Cells the target is shoved away from the user after the hit, for Gust of Wind. A shove stopped short
## by a wall or another fighter hurts for PUSH_BLOCKED_DICE more
@export var push_distance := 0
## Moves the user to the aimed cell instead of aiming an effect at it, for Misty Step. The cell has to be empty
@export var teleports := false
## Brings a downed ally back at the HP the roll gives, at least 1, with its harmful statuses gone, for Revive.
## The only kind of ability that targets a downed fighter, and it can't target a standing one
@export var revives := false

const PUSH_BLOCKED_DICE := 6


## This ability's dice plus the user's modifier for its stat
## user is a PartyMemberData, which counts its stat feats, or a bare CharacterStats
func roll(user, rng: RandomNumberGenerator) -> Roll:
	return Roll.of(dice_count, dice_sides, user.modifier(stat), CharacterStats.STAT_LABELS[stat], rng)


## Mean of roll for user, what the AI scores options with
func average(user) -> float:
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


## The one-cell step a push from `from` shoves `to` along: the longer axis, with x winning a tie
func push_direction(from: Vector2i, to: Vector2i) -> Vector2i:
	var d := to - from
	if d == Vector2i.ZERO:
		return Vector2i.ZERO
	if absi(d.x) >= absi(d.y):
		return Vector2i(signi(d.x), 0)
	return Vector2i(0, signi(d.y))


## Aimed at an enemy from right beside them, which the player can pick from further off and walk in for
func is_melee() -> bool:
	return target == Target.ENEMY and max_range <= 1


## Whether an area aimed at center catches cell. The same footprint as GridModel.cells_in_area
func area_covers(center: Vector2i, cell: Vector2i) -> bool:
	var d := (cell - center).abs()
	match area_shape:
		GridModel.AreaShape.DIAMOND:
			return d.x + d.y <= area_radius
		GridModel.AreaShape.CROSS:
			return (d.x == 0 or d.y == 0) and maxi(d.x, d.y) <= area_radius
	return maxi(d.x, d.y) <= area_radius


## Whether an area aimed at center reaches cell: inside the footprint, with no wall between them
## Walls stop the spread the same way they stop a clear line, so a cross can't reach past one
## paths is the Pathfinder autoload or a PathGrid, as in reaches()
func area_reaches(center: Vector2i, cell: Vector2i, paths) -> bool:
	return area_covers(center, cell) and (cell == center or paths.has_clear_line(center, cell))
