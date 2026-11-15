class_name DialogueTree
extends Resource
## Branching dialogue asset. Runner reads this later; stub fields for narrative.

@export var id: StringName = &""
@export var npc_id: StringName = &""
## Each entry: { "text": String, "choices": [{ "label": String, "outcome": StringName }] }
@export var nodes: Array[Dictionary] = []
@export var default_outcome: StringName = &"recruit"


func outcome_for_choice(_node_index: int, _choice_index: int) -> StringName:
	# Stub: ignore branches until narrative wires real trees.
	return default_outcome
