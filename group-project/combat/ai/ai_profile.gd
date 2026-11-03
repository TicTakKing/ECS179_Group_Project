class_name AIProfile
extends Resource
## How one kind of enemy weighs its options, so archetypes and difficulty are data rather than code

## Score per point of expected damage, capped at the target's HP so overkill earns nothing
@export var damage_weight := 1.0
## Added when the hit would knock the target out, scaled by hit chance
@export var knockout_bonus := 10.0
## Scaled by the target's missing HP fraction, so higher values focus wounded targets
@export var focus_wounded_weight := 2.0
## Subtracted per grid step moved, so units don't wander for no gain
@export var step_cost := 0.1
## Picks randomly among this many best options, 1 always takes the best
@export_range(1, 10) var top_choices := 1
