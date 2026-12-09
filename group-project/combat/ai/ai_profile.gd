class_name AIProfile
extends Resource
## How one kind of fighter weighs its options, so archetypes and difficulty are data rather than code

## Score per point of expected damage, capped at the target's HP so overkill earns nothing
@export var damage_weight := 1.0
## Added in proportion to the chance the hit knocks the target out
@export var knockout_bonus := 10.0
## Scaled by the target's missing HP fraction, so higher values focus wounded targets
@export var focus_wounded_weight := 2.0
## Score per point of HP a heal is expected to restore
@export var heal_weight := 1.0
## Heals are only worth using on someone at or under this fraction of max HP
@export_range(0.0, 1.0) var heal_below := 0.5
## Subtracted when spending an ability with limited uses per dungeon, so they're kept for when they matter
@export var limited_use_cost := 5.0
## Subtracted per grid step moved, so units don't wander for no gain
@export var step_cost := 0.1
## Score per step kept between where it ends up and the nearest foe, so frail ranged fighters attack from far back
@export var keep_away_weight := 0.0
## Picks randomly among this many best turns, 1 always takes the best
@export_range(1, 10) var top_choices := 1
## Score per point of status swing (HP, damage, armor, move) over the effect's turns
@export var status_weight := 1.0
