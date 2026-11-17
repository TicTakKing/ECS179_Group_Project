class_name AbilityData
extends Resource
## Data-driven ability (Combat Rules 11/10): dice + stat, range, limited uses, optional status.

## Which per-turn resources using it spends.
enum Cost { ACTION, BONUS_ACTION, ACTION_AND_BONUS }

@export var id: StringName = &""
@export var display_name: String = ""
@export var cost: Cost = Cost.ACTION
@export var dice_count: int = 1
@export var dice_sides: int = 6
## Stat added to the roll, e.g. &"str" for Sword Attack. Empty = no modifier.
@export var stat: StringName = &""
## True: the roll heals the target instead of damaging it.
@export var heals: bool = false
## Max grid steps to the target. 0 = self only.
@export var range_cells: int = 1
## Uses per dungeon. -1 = unlimited.
@export var max_uses: int = -1
## Applied to the target on use, if set.
@export var status: StatusEffectData


## stats: the user's stat modifiers, e.g. { &"str": 2 }.
func roll(stats: Dictionary) -> int:
	var total: int = stats.get(stat, 0)
	for i in dice_count:
		total += randi_range(1, dice_sides)
	return total


func in_range(from: Vector2i, to: Vector2i) -> bool:
	return absi(from.x - to.x) + absi(from.y - to.y) <= range_cells
