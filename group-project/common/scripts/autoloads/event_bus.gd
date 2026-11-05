extends Node
## Global signal hub. Systems emit here; others connect — no gameplay logic.

signal state_changed(new_state: int)
signal encounter_started(encounter_data: Dictionary)
signal combat_ended(won: bool)
signal dialogue_started(npc_id: StringName)
signal dialogue_finished(outcome: StringName)
signal party_changed()
