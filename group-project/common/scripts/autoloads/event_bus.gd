extends Node
## Global signal hub. Systems emit here; others connect — no gameplay logic.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


signal state_changed(new_state: int)
signal encounter_started(encounter_data: Dictionary)
signal combat_ended(won: bool)
## Combat: fighters joining a fight already under way, such as a boss's adds, already in the turn order
signal fighters_joined(fighters: Array)
## Combat: actor took another class sheet mid-fight, such as the changeling boss's next form, keeping its share of HP
signal form_changed(actor: Node, form: Resource)
signal dialogue_started(npc_id: StringName)
signal dialogue_finished(outcome: StringName)
## A dialogue line to show: { speaker, text, choices: Array[String], portrait }. The dialogue box listens.
signal dialogue_line(line: Dictionary)
signal party_changed()

## UI / flow hooks (Macie UI + your managers).
signal pause_toggled(is_paused: bool)
signal victory_reached()
signal game_over_reached()
signal boss_encounter_started(encounter_data: Dictionary)
signal action_chosen(actor_id: StringName, command_description: String)
## Combat: a fighter (Character) starts its turn. UI: highlight it; if is_player_side, show actions.
signal turn_started(actor: Node)
## Combat: a stunned fighter's turn passed without it acting
signal turn_skipped(actor: Node)
## An ability's damage knocked `victim` out. Poison ticks and other damage with no ability don't send it
signal killing_blow(killer: Node, victim: Node)
## Combat: anything the combat UI shows changed (a move, an ability, an undo, a turn ending). Re-read CombatManager.
signal combat_state_changed()
## Combat: actor walked path, path[0] being the cell it left, so presentation can replay each step
signal fighter_moved(actor: Node, path: Array[Vector2i])
## Combat: actor was moved from one cell to another in one go, such as by Misty Step, so presentation snaps it across
signal fighter_teleported(actor: Node, from: Vector2i, to: Vector2i)
## Before an ability mutates HP. The combat animator can schedule the visible reaction at impact.
signal ability_resolving(actor: Node, target: Node)
## The actual roll, once per cast, including a multi-target or empty-cell cast.
signal ability_rolled(actor: Node, ability: Resource, roll: Roll)
## Combat: actor used ability on target, amount being the damage after armor or the HP actually healed
signal ability_used(actor: Node, target: Node, ability: Resource, amount: int)
## One cast, with impact entries of { target, amount } for affected fighters.
signal ability_area_used(actor: Node, cell: Vector2i, ability: Resource, impacts: Array)
## Right after ability_used or ability_area_used: HP a feat changed on top of it, as { target, amount }
## entries, so presentation lands a splash or a riposte with the ability that caused it
signal ability_side_impacts(actor: Node, impacts: Array)
## After ability_used or ability_area_used listeners finish. Presentation can close its HP snapshot.
signal ability_resolved(actor: Node, target: Node)
signal transition_requested(kind: StringName)
signal transition_finished(kind: StringName)
signal dungeon_loaded(dungeon_data: Resource)
## A member crossed an XP threshold. They now owe a pick
signal level_up(member: RefCounted, level: int)
## XP each member got for a won fight
signal xp_awarded(share: int)

## Grid hooks (`levels/grid/`). `grid_ready` fires whenever `TileController` creates or swaps
## the world's `GridModel`; connect to the model's own `cell_changed` / `occupancy_changed`
## for finer-grained updates. Cell intents arrive here already resolved against the grid:
## `info` is `GridModel.describe(cell)` -- cell, in_bounds, terrain, walkable, occupants.
signal grid_ready(grid: GridModel)
signal cell_hovered(cell: Vector2i, info: Dictionary)
signal cell_hover_cleared()
signal cell_clicked(cell: Vector2i, info: Dictionary)
