# Shared interfaces (Vijit / issue #16)

Contracts other tracks should plug into. Prefer `EventBus` signals over hard node paths.

| Producer | Consumer | Contract |
|----------|----------|----------|
| Exploration / Logan | Game logic | `EventBus.encounter_started(dict)` |
| DialogueRunner | Combat | fight outcome → `encounter_started` |
| CombatManager | UI / Audio | `combat_ended(won)` |
| GameManager | Everyone | `state_changed`, `TRANSITIONS` |
| PartyManager | Combat / UI | `party_changed`, snapshot APIs |
| Pathfinder | MoveCommand / AI | `find_path`, `is_walkable`, `distance` |
| AIPort | Dominic #13 | map `AIAction` → `CommandQueue` |
| Alex procgen | GameManager | `DungeonData` → `load_dungeon` |
| Boss cell | GameManager | `start_boss_encounter()` |
| Macie UI | Main / DialogueRunner | `request_retry`, `choose_recruit` / `choose_fight`, pause |
| Macie UI | `ui/menus.tscn` | pause / game over / victory menus already wired; restyle nodes, keep names |
| Logan combat UI | CombatManager | `EventBus.turn_started(actor)`, `current_actor`, `move_current(cell)`, `use_ability(ability, target)`, `end_turn()`; set `auto_play_party = false` |
| Audio #15 | AudioManager | drop files at `res://audio/music/<key>.ogg` / `res://audio/sfx/<key>.ogg` |
| Anyone adding abilities | AbilityData | new `.tres` in `common/data/abilities/` (dice, stat, range, uses) |

Encounter dict keys: `id`, `enemies` (`id`,`name`,`max_hp`, optional `stats` e.g. `{&"str": 1, &"dex": 2}`), `is_boss`.
