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
| Audio #15 | AudioManager | fill `play_bgm` / `play_sfx` streams |
| InputController | Everyone | single owner of raw input — subscribe, never read `Input` or add `_input` |
| InputController | Camera rig | `camera_rotate_requested(steps)`, `camera_zoom_requested(steps)` |
| InputController | Movement | `move_axis_changed(Vector2)`, screen-space, deadzoned |
| InputController | Combat / exploration | `cell_hovered(cell)`, `cell_selected(cell)`, `confirm_pressed`, `cancel_pressed`, `pause_pressed` |
| Anything that tweens | InputController | `lock(reason)` / `release(reason)` while a tween or transition owns the screen |

Encounter dict keys: `id`, `enemies` (`id`,`name`,`max_hp`,`speed`), `is_boss`.

Input actions are named in project settings — `move_*`, `confirm`, `cancel`, `pause`,
`select`, `camera_rotate_*`, `camera_zoom_*`. Bind to the action, never to a keycode, and
add new actions there rather than reading keys directly. `InputController.context` follows
`GameManager`, so an intent only fires in the state it belongs to.

Sprite sheets: a `Billboard`'s `size_px` is the full frame region, padding included, not
the character's own size -- the archer's frames are 64x64 around a body that fits 32x32.
Set `baseline_px` to the transparent rows under the feet (17 for the archer) or the sprite
floats above its cell.

Pixel art: set `detect_3d/compress_to=0` on any texture that will appear in the 3D world.
Left at its default, Godot reimports it VRAM-compressed on first 3D use and the art comes
out smeared.
