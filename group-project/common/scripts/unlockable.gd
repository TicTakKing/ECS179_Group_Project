class_name Unlockable
extends Resource
## One card a class can be offered on level-up: a new ability or a feat

@export var min_level := 2
@export var weight := 1.0
## How many times one member can take this card, 0 for no limit. +1 stat feats are repeatable
@export var max_takes := 1
## Picks that share a tag make each other likelier, so a run builds toward something
@export var tags: Array[StringName] = []
## Only offered once all of these have been taken
@export var requires: Array[Unlockable] = []
## Only offered once at least one of these has been taken, e.g. Shatter needs a way to Freeze
@export var requires_any: Array[Unlockable] = []
## Uses per dungeon for a limited ability, 0 for unlimited
@export var uses := 0
## Set exactly one of these two
@export var ability: AbilityData
@export var feat: Feat
