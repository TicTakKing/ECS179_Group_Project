class_name Unlockable
extends Resource
## One card a class can be offered on level-up: a new ability or a feat

@export var min_level := 2
@export var weight := 1.0
## Picks that share a tag make each other likelier, so a run builds toward something
@export var tags: Array[StringName] = []
## Only offered once all of these have been taken
@export var requires: Array[Unlockable] = []
## Uses per dungeon for a limited ability, 0 for unlimited
@export var uses := 0
## Set exactly one of these two
@export var ability: AbilityData
@export var feat: Resource  # a Feat. Typed as Resource until the Feat class exists
