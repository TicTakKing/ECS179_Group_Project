# Testing notes — Issue #16 game logic spine

Manual debug keys were removed from `main.gd` / `DialogueRunner`.  
Optional cheats live in `common/scripts/debug_harness.gd` (`ENABLED := false`).  
To use: attach that script as a child of `Main` and set `ENABLED = true`.

When we add GUT / GdUnit / Godot test scripts, cover the cases below.

---

## Boot / autoloads

- [ ] Project runs `res://common/scenes/main.tscn` without parse errors.
- [ ] Autoloads exist and are non-null: `EventBus`, `GameManager`, `PartyManager`, `AudioManager`, `Pathfinder`.
- [ ] Boot state is `EXPLORATION`; party seeds with one `"Hero"`.
- [ ] AudioManager crossfades BGM on `state_changed`; missing `res://audio/music/<key>.ogg` is skipped silently.
- [ ] `GameManager.request_pause` sets `get_tree().paused` and emits `pause_toggled`.
- [ ] `load_dungeon(DungeonData)` emits `dungeon_loaded`.
- [ ] `start_boss_encounter()` sets `is_boss` and wins into `VICTORY`.
- [x] `AbilityCommand`: range check, uses per dungeon, heals capped, failed condition spends nothing (`test_flow.gd`).
- [x] Status effects tick once per turn and expire after `duration_turns` (`test_flow.gd`).
- [x] `InputController` gates intents by state. The old `can_explore_move` / `can_open_combat_menu` / `can_advance_dialogue` / `request_pause_if_allowed` helpers are gone; it now emits intent signals and exposes `context`, `lock(reason)` / `release(reason)`. Covered automatically by `common/tests/input_contract.tscn` — run `godot --headless --path . common/tests/input_contract.tscn`, which exits non-zero on failure.
- [x] `Billboard` stands a character on his cell whatever padding his sheet wraps him in, and steps a `SpriteFrames` at the timing the resource declares, including a frame held longer than its neighbours and a one-shot that stops on its last frame. Covered automatically by `common/tests/billboard_contract.tscn` — run `godot --headless --path . common/tests/billboard_contract.tscn`, which exits non-zero on failure.
- [ ] `world.tscn` draws the real art: cobble floor, cut-stone tops over brick risers, and
  three archers standing on their cells playing their idle cycles. Needs a window, since
  `--headless` never reaches `frame_post_draw` — run `godot --path . common/tests/camera_contract.tscn`
  and look at the saved frame, remembering that the contract test itself forces the
  placeholder art back on so it has corner marks and cell borders to measure.

## GameManager transitions

- [ ] Legal: `EXPLORATION → COMBAT`, `COMBAT → EXPLORATION`, `COMBAT → GAME_OVER`, `DIALOGUE → COMBAT`, `GAME_OVER → COMBAT` (retry).
- [ ] Illegal: `EXPLORATION → GAME_OVER` returns `false` and `push_error` (no `state_changed`).
- [ ] `resume_from_pause()` only works while in `PAUSE`.
- [ ] Editing `TRANSITIONS` is the only place that defines legal edges.

## PartyManager

- [ ] `add_member` rejects duplicate ids.
- [ ] `take_snapshot` / `restore_snapshot` deep-copies HP (mutating after snapshot does not change snapshot).
- [ ] `heal_party_after_combat` restores full HP and emits `party_changed`.

## Grid and Pathfinder

- [x] `GridModel` bounds, terrain, area queries (diamond / square / cross), the occupant
  registry, `from_dungeon_data`, and `Pathfinder` over the grid are all covered by
  `common/tests/grid_contract.tscn`. That includes routing around walls, `blocked`, occupants,
  terrain changes, and the no-grid open-floor fallback (one cell per step). The same test covers the world wiring:
  renderer mesh, character registration, `dungeon_loaded` swapping the grid, and click
  resolution. Run `godot --headless --path . common/tests/grid_contract.tscn`, which exits
  non-zero on failure.
- [x] `find_path(a, a)` → `[a]`. `distance` is Manhattan.
- [x] The real grid landed without changing `MoveCommand` call sites.
- [x] `Pathfinder` routes through `PathGrid`, so its BFS is covered by `tests/test_ai.gd` and
  the world-grid wrapper (occupants, `blocked`, terrain changes) by `grid_contract.tscn`.

## Command pattern / TurnQueue

- [x] `TurnQueue` goes highest initiative first, keeps spawn order on ties, and skips knocked out
  fighters (`test_flow.gd`, `test_rules.gd`).
- [x] `MoveCommand` walks the `Pathfinder` route within the move budget and reports it on
  `EventBus.fighter_moved` (`test_flow.gd`).
- [x] `AbilityCommand` lands through armor, refuses knocked out fighters on either end, and reports
  the result on `EventBus.ability_used` (`test_flow.gd`, `test_rules.gd`).
- [x] `CommandQueue.execute_all` runs Move then Ability in order (`test_ai.gd`).
- [x] `WaitCommand` is a no-op when no foes remain (`test_ai.gd`).

## CombatManager

- [x] `EventBus.encounter_started` → state `COMBAT` → battle loop starts (`test_flow.gd`).
- [x] Default slime encounter can be won by starter Hero (`test_rules.gd`).
- [x] A wipe ends in `GAME_OVER` (`test_flow.gd`).
- [x] Win → heal party → `EXPLORATION` (`test_rules.gd`).
- [x] Snapshot taken at battle start, so retry restores pre-fight HP (`test_flow.gd`).
- [x] Leaving `COMBAT` mid-fight aborts `_running` and frees actors (`test_flow.gd`).
- [x] Enemy turns, and party turns while `auto_play_party` is on, go through `AIPort.build_turn`.

## AI port (Dominic #13)

- [x] `AIPort.build_turn` asks `AIController` for a plan and pushes a Move, then the action,
  then the bonus action, or a Wait when there's nothing to do. The move walks the `Pathfinder`
  route, so it detours around walls, and other living fighters' cells are blocked. A fighter
  plugging the only gap means no move and nothing spent (`test_flow.gd`).
- [x] `AIController` plans on the real rules: reach from `Pathfinder.reachable`, damage from
  each ability's exact dice odds through the target's armor, uses and costs checked, heals only
  when low, and an action plus a bonus action in one turn (`test_ai.gd`).
- [x] A Fighter beats a Slime with every turn planned and played through `AIPort` (`test_ai.gd`).
- [x] `Pathfinder` and the AI share one algorithm (`PathGrid`).

## Watching a fight

Both sides are AI-driven, through the real game loop, in four matchups: the Hero alone or with
Rook and Mira, against two slimes or the boss.

- Open `tests/fight_viewer.tscn` and press F6. The fight plays on the grid at a watchable pace,
  with a log alongside, and the buttons along the top restart it as any matchup.
- Or headless, printing the same log:
  `Godot --headless --path group-project --script res://tests/watch_fight.gd -- 2`, where the
  number picks the matchup in the viewer's button order, starting at 0.

## Combat Rules (11/10)

- [x] Initiative = d20 + dex; higher goes first (`test_flow.gd`).
- [x] One action + one bonus action per turn; move budget = `move_range`, can split moves (`test_flow.gd`).
- [x] Player turn API: waits for the player, refuses illegal moves/attacks, `end_turn` passes the turn (`test_flow.gd`).

## Menus / restart

- [x] Menus follow state (pause, game over, victory); Esc only pauses where legal (`test_flow.gd`).
- [x] `GameManager.restart_game()` resets party, reloads Main, returns to exploration (`test_flow.gd`).

## Dialogue / recruit

- [x] `DialogueRunner.request_talk` is ignored unless in `EXPLORATION` (`test_flow.gd`).
- [ ] Recruit adds unique member and returns to `EXPLORATION`.
- [ ] Fight outcome emits `encounter_started` with that NPC as enemy (`DIALOGUE → COMBAT`).
- [ ] Unknown outcome errors and recovers to exploration.

## Retry

- [x] After wipe, `Main.request_retry()` restores snapshot (HP + ability uses) and re-fights the same encounter (`test_flow.gd`).
- [x] Pause mid-fight freezes turns; resume continues the fight (`test_flow.gd`).
- [ ] Retry with no snapshot errors safely.
- [ ] Retry ignored unless state is `GAME_OVER`.

## Character

- [ ] `setup(data, cell, player_side)` wires stats + grid cell.
- [ ] `apply_damage` emits `hp_changed` / `knocked_out` at 0 HP.

## Suggested GdScript test files (future)

| File | Focus |
|------|--------|
| `test_game_manager.gd` | `TRANSITIONS` / `change_state` |
| `test_party_manager.gd` | snapshot / wipe / heal |
| `test_pathfinder.gd` | stub paths + distance |
| `test_turn_queue.gd` | initiative order + KO skip |
| `test_commands.gd` | Move/Ability/Wait execute |
| `test_combat_manager.gd` | win/lose headless battles |
| `test_dialogue_runner.gd` | recruit/fight |
| `test_retry.gd` | snapshot restore then re-fight |

Automated (exits 1 on failure):

```bash
Godot --headless --path group-project --script res://tests/test_flow.gd
Godot --headless --path group-project --script res://tests/test_rules.gd
Godot --headless --path group-project --script res://tests/test_dice.gd
Godot --headless --path group-project --script res://tests/test_ai.gd
```

Headless smoke (manual until CI):

```bash
Godot --path group-project --headless --quit-after 2
```

Expect boot lines for AudioManager + Main with no SCRIPT ERROR.
