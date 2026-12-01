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
- [x] The UI theme is the project's custom theme, agrees with the numbers in
  `ui/theme/ui_design.gd`, has all five button states visually distinct from each other,
  carries frame margins that match the border width the 9-patch art will imply, and no
  scene anywhere sets a `theme_override_*` property. Covered automatically by
  `ui/tests/theme_contract.tscn` — run `godot --headless --path . ui/tests/theme_contract.tscn`,
  which exits non-zero on failure.
- [x] Ability tooltips read their figures from the same data the command layer checks, are
  composed per hover rather than cached (spending a use moves the next tooltip), never
  report an ability as available when `use_ability()` would refuse it, and drop the uses
  line entirely for an unlimited ability. Covered automatically by
  `ui/tests/tooltip_contract.tscn` — run `godot --headless --path . ui/tests/tooltip_contract.tscn`,
  which exits non-zero on failure.
- [x] The dialogue box is a view: it opens on `dialogue_started` and closes on
  `dialogue_finished`, reveals its line a character at a time with a press skipping it,
  holds the choice rows back until the line has finished, and drives one cursor from
  keyboard, gamepad and mouse alike. Covered automatically by
  `ui/tests/dialogue_contract.tscn` — run `godot --headless --path . ui/tests/dialogue_contract.tscn`,
  which exits non-zero on failure.
- [ ] The dialogue box reads well on screen: corner brackets that look like a frame, a
  speaker tab that sits in the top edge, and a legible line at 640x480. Needs a window —
  run `godot --path . ui/tests/dialogue_look.tscn` and look at the PNG it names. Still the
  placeholder frames and no portrait art, so judge proportion and legibility, not looks.
- [x] The combat HUD drives a real battle through `CombatManager` and nothing else: the
  turn order is initiative order, the unit panel follows the actor's own data, each ability
  button is enabled exactly when `use_ability` would accept it, an out-of-reach swing
  spends nothing, and ending the turn passes it on. Covered automatically by
  `ui/tests/combat_hud_contract.tscn` — run `godot --headless --path . ui/tests/combat_hud_contract.tscn`,
  which exits non-zero on failure. It sets `drive_player_turns` itself; the shipped default
  is off.
- [ ] The combat HUD reads well on screen: three panels round a 640x480 edge with room for
  the fight, a legible pip row, and an armed button that reads as armed. Needs a window —
  run `godot --path . ui/tests/combat_hud_look.tscn` and look at the PNG it names. Combat
  has no camera yet, so the space behind the panels is empty.
- [ ] The pause menu reads well on screen: the scrim separates it from the world without
  hiding it, and the frame art and Gothic font are legible at 640x480. Needs a window —
  run `godot --path . ui/tests/menus_look.tscn` and look at the PNG it names. Game over and
  victory use the same frame and column.
- [x] Every UI surface fits the 640x480 design viewport, with the dialogue box loaded up
  with a long speaker name and four wordy choices, and the HUD's panels do not overlap.
  This is the check that catches a font or margin change. Covered automatically by
  `ui/tests/layout_contract.tscn` — run `godot --headless --path . ui/tests/layout_contract.tscn`,
  which exits non-zero on failure.
- [x] A menu that opens takes the keyboard and a menu that closes gives it back, and every
  menu's buttons form a declared focus ring. The handing back is the one that matters:
  `InputController` stands down while a Control holds the keyboard. Covered automatically
  by `ui/tests/menus_contract.tscn` — run `godot --headless --path . ui/tests/menus_contract.tscn`,
  which exits non-zero on failure.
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

- [ ] `TurnQueue` orders by descending DEX, skips knocked-out actors.
- [ ] `MoveCommand` sets `actor.cell` via `Pathfinder.find_path`.
- [ ] `AbilityCommand` reduces target HP; respects KO.
- [ ] `CommandQueue.execute_all` runs Move then Ability in order.
- [ ] `WaitCommand` is a no-op success path when no foes remain.

## CombatManager

- [ ] `EventBus.encounter_started` → state `COMBAT` → battle loop starts.
- [ ] Default slime encounter can be won by starter Hero.
- [ ] Wipe → `combat_ended(false)` → `GAME_OVER`.
- [ ] Win → heal party → `EXPLORATION`.
- [ ] Snapshot taken at battle start (retry restores pre-fight HP).
- [ ] Leaving `COMBAT` mid-fight aborts `_running` and frees actors.
- [ ] Enemy turns go through `AIPort.build_turn` (stub today; Dominic `AIAction` later).

## AI port (integration with Dominic #13)

- [x] Stub builds Move (only when out of range) + basic-attack AbilityCommand. The move walks
  the `Pathfinder` route, so it detours around walls, and other living fighters' cells are
  blocked. A fighter plugging the only gap means no move and nothing spent (`test_flow.gd`).
- [ ] After merge: convert `AIAction.move_to` / `path` / `ability` / `target` → `MoveCommand` + `AbilityCommand`.
- [x] `Pathfinder` and the AI share one algorithm (`PathGrid`).
- [ ] When the AI is wired in, build `AIBattle` from the same walkable set `Pathfinder` uses.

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
Godot --headless --path group-project ui/tests/theme_contract.tscn
Godot --headless --path group-project ui/tests/tooltip_contract.tscn
Godot --headless --path group-project ui/tests/dialogue_contract.tscn
Godot --headless --path group-project ui/tests/combat_hud_contract.tscn
Godot --headless --path group-project ui/tests/menus_contract.tscn
Godot --headless --path group-project ui/tests/layout_contract.tscn
```

Headless smoke (manual until CI):

```bash
Godot --path group-project --headless --quit-after 2
```

Expect boot lines for AudioManager + Main with no SCRIPT ERROR.
