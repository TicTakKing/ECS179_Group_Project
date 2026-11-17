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
| GameManager | PartyManager | `dungeon_loaded` refills every member's per-dungeon ability uses |
| Boss cell | GameManager | `start_boss_encounter()` |
| Macie UI | Main / DialogueRunner | `request_retry`, `choose_recruit` / `choose_fight`, pause |
| Audio #15 | AudioManager | fill `play_bgm` / `play_sfx` streams |

Encounter dict keys: `id`, `enemies` (`id`, `name`, `stats` as a `CharacterStats` preset from `entities/stats/`), `is_boss`.
