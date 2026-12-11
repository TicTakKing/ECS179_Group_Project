# Testing notes — Issue #16 game logic spine

Manual debug keys were removed from `main.gd` / `DialogueRunner`.  
Optional cheats live in `common/scripts/debug_harness.gd` (`ENABLED := false`).  
To use: attach that script as a child of `Main` and set `ENABLED = true`.

When we add GUT / GdUnit / Godot test scripts, cover the cases below.

---

## Boot / autoloads

- [ ] Project runs `res://common/scenes/main.tscn` without parse errors.
- [ ] Autoloads exist and are non-null: `EventBus`, `GameManager`, `PartyManager`, `AudioManager`, `SfxDirector`, `Pathfinder`.
- [ ] The game boots into `MAIN_MENU` with one `"Hero"` in the party. Start enters `EXPLORATION`.
- [ ] AudioManager crossfades BGM on `state_changed`; missing `res://audio/music/<key>.ogg` is skipped silently.
- [x] Every ability makes a sound, every key `SfxDirector` plays has a file at `res://audio/sfx/<key>.wav`, and effects play on an `Sfx` bus that saves with the other volumes (`test_flow.gd`). The Effects slider sets that bus (`ui/tests/main_menu_contract.tscn`). Nodes the boot scene starts with (menu buttons, the walker, the fight's animator and dice) get their sounds too, which only shows when that scene is the one the game boots into: `godot --headless --path . common/tests/sfx_boot_contract.tscn`.
- [ ] `GameManager.request_pause` sets `get_tree().paused` and emits `pause_toggled`.
- [ ] `load_dungeon(DungeonData)` emits `dungeon_loaded`.
- [ ] `start_boss_encounter()` sets `is_boss` and wins into `VICTORY`.
- [x] `AbilityCommand`: range check, uses per dungeon, heals capped, failed condition spends nothing (`test_flow.gd`).
- [x] Status effects count down at the end of their carrier's turn, so a 1-turn Stun skips exactly one turn and Bless 3 covers three of its hits, and expire after `duration_turns` (`test_flow.gd`). Their effects are in the section on abilities, XP and feats below.
- [x] `InputController` gates intents by state. The old `can_explore_move` / `can_open_combat_menu` / `can_advance_dialogue` / `request_pause_if_allowed` helpers are gone; it now emits intent signals and exposes `context`, `lock(reason)` / `release(reason)`. Also verifies end-to-end `CameraRig` zoom (`camera_zoom_in` / `camera_zoom_out` clamping to `[ZOOM_MIN, ZOOM_MAX]`) and yaw rotation (`camera_rotate_left` / `camera_rotate_right` holding `CameraRig.LOCK_ROTATE` until `yaw_landed`), plus external `InputController` locks blocking camera zoom and rotation. Covered automatically by `common/tests/input_contract.tscn` — run `godot --headless --path . common/tests/input_contract.tscn`, which exits non-zero on failure.
- [x] `Billboard` stands a character on his cell whatever padding his sheet wraps him in, steps a `SpriteFrames` at the timing the resource declares (including a frame held longer than its neighbours), stops one-shots (`attack_down`) on their last frame and emits `animation_finished` once, keeps all four archer idle facings (`idle_down`, `idle_left`, `idle_right`, `idle_up`) at the same 1.5s cycle duration, and starts looped idles at reproducible cell-hashed phases (`phase_from_cell`) while unphased billboards and one-shots start on frame 0. Covered automatically by `common/tests/billboard_contract.tscn` — run `godot --headless --path . common/tests/billboard_contract.tscn`, which exits non-zero on failure.
- [x] The UI theme is the project's custom theme, agrees with the numbers in
  `ui/theme/ui_design.gd`, has all five button states visually distinct from each other,
  carries frame margins that match the border width the 9-patch art will imply, and no
  scene anywhere sets a `theme_override_*` property. Covered automatically by
  `ui/tests/theme_contract.tscn` — run `godot --headless --path . ui/tests/theme_contract.tscn`,
  which exits non-zero on failure.
- [x] Ability tooltips read their figures from the same data the command layer checks, are
  composed per hover rather than cached (spending a use moves the next tooltip), never
  report an ability as available when `use_ability()` would refuse it, drop the uses
  line entirely for an unlimited ability, autowrap long `Description` and `Unavailable`
  text within `GameTooltip.MAX_WIDTH`, and refresh live on open `AbilityButton` tooltips
  across spent costs, spent uses, `why_not()` refusals, and freed actor/combat
  references. Covered automatically by `ui/tests/tooltip_contract.tscn` — run
  `godot --headless --path . ui/tests/tooltip_contract.tscn`, which exits non-zero on
  failure.
- [x] The combat HUD drives a real battle through `CombatManager` and nothing else: the
  turn order is initiative order, the unit panel follows the actor's own data, each ability
  button is enabled exactly when `use_ability` would accept it, an out-of-reach swing
  spends nothing, and ending the turn passes it on. Covered automatically by
  `ui/tests/combat_hud_contract.tscn` — run `godot --headless --path . ui/tests/combat_hud_contract.tscn`,
  which exits non-zero on failure. It sets `drive_player_turns` itself; the script's default
  is off and `main.tscn` overrides it on, now that combat has a view to pick cells against.
- [x] A fight can be played with no mouse in the room: a d-pad direction steps the cell
  cursor, starting from the acting fighter's cell when nothing has pointed at the board yet,
  `confirm` picks the cell the cursor is standing on, the step follows the view when the rig
  is turned, and a lock puts the cursor out. The pause menus take Escape and the pad's B
  button as `InputController` intents instead of reading them, so `ui/menus.gd` implements no
  `_unhandled_input` of its own. Covered automatically by `common/tests/input_contract.tscn`
  — run `godot --headless --path . common/tests/input_contract.tscn`, which exits non-zero on
  failure.
- [x] The ability bar can be driven without a mouse: its buttons name their focus neighbours
  and wrap, the first one the actor can afford takes the keyboard when a player turn starts,
  and the keyboard goes back to the world when the turn's decision moves to the board
  (arming, or cancelling out of the bar) and when the turn ends. The handing back is the half
  that breaks silently — `InputController` stands down while any Control holds the keyboard.
  Covered automatically by `ui/tests/combat_hud_contract.tscn` — run
  `godot --headless --path . ui/tests/combat_hud_contract.tscn`, which exits non-zero on
  failure.
- [ ] The combat HUD reads well on screen: three panels round a 640x480 edge with room for
  the fight, a legible pip row, and an armed button that reads as armed. Needs a window —
  run `godot --path . ui/tests/combat_hud_look.tscn` and look at the PNG it names. The
  fighters behind the panels are still invisible: the enemy definitions carry no `visual`
  (#60, #62).
- [x] A fight has a view: the combat camera is the one in use and is framed off `IsoMetrics`,
  the board is floor under every pixel of it, a cell under the cursor resolves to that cell
  through `IsoMetrics.screen_to_camera`, and picking one moves the fighter whose turn it is.
  The battlefield grid displaces the world's for the fight and hands it back afterwards.
  Covered automatically by `common/tests/combat_view_contract.tscn` — run
  `godot --headless --path . common/tests/combat_view_contract.tscn`, which exits non-zero on
  failure. Run it with a window as well and it measures the rendered frame and saves it.
- [x] Every shipping UI surface fits the 640x480 design viewport without overlapping
  panels or controls and stays exclusively visible in its own state: `MainMenu`,
  `PartyHud` (1 member, 3 members, and 0-member `"No party"` row), `PauseMenu` (buttons,
  title, and visible `PartyPanel` children), `VictoryMenu`, `CombatHud` (turn order, unit
  info, ability bar, and `HoverInfo`), and `GameOverMenu`. This is the check that catches
  a font or margin change. Covered automatically by `ui/tests/layout_contract.tscn` — run
  `godot --headless --path . ui/tests/layout_contract.tscn`, which exits non-zero on
  failure.
- [x] The camera/grid contract (`IsoMetrics`) holds: orthogonal 45-degree rig configuration
  is checked headless and windowed, and windowed runs verify 20x15 cells across/down, 32px
  tile pitch, 32px sprite bounds, and 32px riser walls (`common/tests/camera_contract.tscn`
  — `--headless` checks the rig and skips frame readback cleanly; run without `--headless`
  to check rendered pixels).
- [x] Facing follows the camera (#203): at each of the four yaw steps, an exploration unit
  walking each grid direction plays the sheet row for the way that walk points on screen, a
  unit standing still swaps rows as the view turns, and a combat `CharacterVisuals` does the
  same. The expected row is read off the camera projection, not off
  `IsoMetrics.screen_direction`. Covered by `common/tests/camera_contract.tscn` (headless).
- [ ] `world.tscn` draws the real art cleanly by eye: cobble floor, cut-stone tops over
  brick risers, and three archers standing on their cells playing their idle cycles. Needs
  a window (`godot --path . common/tests/camera_contract.tscn` swaps placeholder art back
  on to measure; run `world.tscn` or `main.tscn` directly to inspect the real art).
- [x] No `.tscn` or `.tres` file carries `#` comments (Godot's text parser does not treat
  `#` as a comment — it silently drops the following property or `[node]` header, or fails
  to parse before a section header), every `.tscn` parses cleanly as a `PackedScene`,
  `world.tscn` + `combat.tscn` `SunLight` both load with single-split shadows
  (`directional_shadow_mode == 0`, not default `2`), and shipped 3D scenes (`main.tscn`,
  `world.tscn`, `combat.tscn`, `Character.tscn`) carry zero `StandardMaterial3D`,
  `ORMMaterial3D`, or `Label3D` while every 3D `ShaderMaterial` (serialized and live)
  uses `iso_stretch.gdshaderinc` or `iso_clip(`. Covered automatically by
  `common/tests/scene_contract.tscn` — run
  `godot --headless --path . common/tests/scene_contract.tscn`, which exits non-zero on
  failure.
- [x] Screen transitions (`TransitionController` + `common/shaders/transition.gdshader`)
  render on layer 100 (`PROCESS_MODE_ALWAYS`), map `&"fade"` to alpha fade and `&"wipe"` /
  `&"dungeon_wipe"` / `&"dungeon_entry"` to directional wipe, block pointer input only while
  active, emit `EventBus.transition_finished(kind)`, and reset cleanly on interruption or
  tree exit. Covered automatically by `common/tests/transition_contract.tscn` — run
  `godot --headless --path . common/tests/transition_contract.tscn`, which exits non-zero
  on failure.
- [x] Hit and damage feedback (`HitFeedback` + `billboard_sprite.gdshader` `hit_flash`)
  suppresses `Character.setup()`'s initial `hp_changed`, flashes `Billboard` targets and
  mounted `SpriteBase3D` (`AnimatedSprite3D`) children, triggers hitstop on damage and
  restores `Engine.time_scale` cleanly across overlaps, `state_changed` exits, and
  `_exit_tree()`, projects floating damage/heal numbers via
  `IsoMetrics.camera_to_screen()` with zero `theme_override_*` properties, and scales
  label `scale`, centered `pivot_offset`, and `float_distance_px` with `CameraRig.zoom`
  (with bare orthogonal `Camera3D.size` fallback). Covered automatically by
  `common/tests/hit_feedback_contract.tscn` — run
  `godot --headless --path . common/tests/hit_feedback_contract.tscn`, which exits
  non-zero on failure.
- [x] `CombatAnimator` (`combat/combat_animator.gd`, mounted in `combat.tscn`) replays
  `EventBus.fighter_moved` step by step along the path it is handed, facing each step and
  holding `walk` until the last one, and plays `ability_used` as `attack` or `bigattack` for
  damage and as no animation at all for a heal, emitting `hit_landed` on the animation's
  `emit_hit()` method track where one exists and on completion where it does not. Nothing
  consumes `hit_landed` yet: `AbilityCommand` applies damage before it publishes the event,
  so a target's flash and number still come from `hp_changed` and arrive before the swing.
  A fighter that joins a fight under way needs nothing of its own, since `Character.setup()`
  has already mounted its visual. Queued events run one at a time in FIFO order, so a move
  and an attack emitted on the same frame do not overlap, and the actor never teleports
  ahead of its walk. `Character.cell` stays authoritative throughout: the animator tweens
  `position` only, and an undone move or a `combat_state_changed` that contradicts the
  destination puts the actor back on its cell. `combat_ended`, leaving `COMBAT`, a freed
  actor, and `hurt` / `death` interrupting an in-flight swing all drain without hanging,
  while `PAUSE` leaves playback alone. Covered automatically by
  `common/tests/combat_animator_contract.tscn` — run
  `godot --headless --path . common/tests/combat_animator_contract.tscn`, which exits
  non-zero on failure.
- [x] The shipped `CharacterVisuals` scenes (`archer`, `hero`, `healer`, `mage`) each carry
  one non-default `AnimationLibrary` of `<state>_<facing>` animations whose `texture`,
  `hframes` and `vframes` keys sit at t=0 and whose `frame_coords` stay inside the sheet,
  loop on `idle` / `walk` / `run` and not on the one-shots, over a 32x32 `body_px` and the
  `billboard_sprite.gdshader` material; `character_visuals.tscn` itself carries no art or
  library. At runtime a `CharacterDefinition` mounts its visual before the first
  `hp_changed` (so setup does not read as a hit), `face()` turns without leaving `idle`,
  `play_and_wait(&"attack")` emits `hit` and returns to `idle`, a non-lethal hit plays
  `hurt` and a lethal one stays in `death`, and a declared one-shot that the library is
  missing still resolves instead of hanging. Two art gaps are printed as notes rather than
  failed: the healer's `attack_uo` typo (#106) and the archer's four `death_*` animations,
  whose sheet tracks carry no keys (#110). Covered automatically by
  `common/tests/visuals_contract.tscn` — run
  `godot --headless --path . common/tests/visuals_contract.tscn`, which exits non-zero on
  failure.
- [x] Performance budget and Web export filter (`export_presets.cfg`, `GridRenderer`,
  `GridOverlay`, runtime `_process` hot paths, `EXPLORATION` / `COMBAT` CPU frame step
  budgets <= 16.67 ms at 60 FPS, plus 40x40 `PathGrid.reachable()` multi-unit burst and
  40x40 `GridOverlay.rebuild()` single-mesh benchmarks) are covered automatically by
  `common/tests/perf_budget_contract.tscn` — run
  `godot --headless --path . common/tests/perf_budget_contract.tscn`, which exits non-zero
  on failure.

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
  terrain changes, and the no-grid open-floor fallback (one cell per step). The same test
  covers `GridOverlay` layer priority / clearing, the world wiring (renderer mesh,
  character registration, `dungeon_loaded` swapping the grid, click resolution), and
  `CellCursor.active_state` gating and state isolation (clearing hover on `state_changed`,
  ignoring hover/click outside `active_state`, and default `-1` active across states). Run
  `godot --headless --path . common/tests/grid_contract.tscn`, which exits non-zero on
  failure.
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
- [x] No turn starts until `CombatAnimator` has played the ones before it, so damage never shows ahead
  of the swings still playing. `pace_to_animations` turns this off for checks that only want the
  outcome, and `watch_fight.gd` (`test_boss.gd`).

## AI port (Dominic #13)

- [x] `AIPort.build_turn` asks `AIController` for a plan and pushes a Move, then the action,
  then the bonus action, or a Wait when there's nothing to do. The move walks the `Pathfinder`
  route, so it detours around walls, and other living fighters' cells are blocked. A fighter
  plugging the only gap means no move and nothing spent (`test_flow.gd`).
- [x] `AIController` plans on the real rules: reach from `Pathfinder.reachable`, damage from
  each ability's exact dice odds through the target's armor, uses and costs checked, heals only
  when low, and an action plus a bonus action in one turn (`test_ai.gd`).
- [x] A Fighter beats a Slime with every turn planned and played through `AIPort` (`test_ai.gd`).
- [x] Walls block abilities that need a clear line and fighters never do. `AbilityCommand` and the AI
  both ask `AbilityData.reaches()`, so an archer behind a pillar steps out before it shoots.
  The line reads the same from either end (`test_ai.gd`).
- [x] `Pathfinder` and the AI share one algorithm (`PathGrid`).
- [x] A class sheet can carry its own `AIProfile`, which `AIPort` plays it by. The Spitter backs off
  to the edge of its range before it spits, and the Shaman mends allies from three quarters HP, where
  the shared profile waits for half (`test_ai.gd`).
- [x] `EncounterData.regular_pool()` holds five ordinary fights, easiest first, each with distinct
  ids. `random_regular()` gives a lone Hero only the three easiest, and each member opens one more
  (`test_rules.gd`).

## Watching a fight

Both sides are AI-driven, through the real game loop, in four matchups: the Hero alone or with
Rook, Mira and Vella, against two monsters or the boss.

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
- [x] Restart resets the party and reloads Main at the title screen. Start enters exploration again (`test_flow.gd`).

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

## Boss fight (#56)

- [x] An enemy entry with `adds` and `adds_at` calls its adds once, at the end of the turn that
  drops it to that fraction of its HP. They land on free cells beside it, never on a fighter
  or a downed body, and slot into the turn order by initiative, without starting a new round
  early. One slotted in behind the round's last fighter still acts that round. A caller
  knocked out from above the threshold brings none (`test_boss.gd`).
- [x] The HUD's turn bar shows adds in their turn order places, with downed fighters kept
  (`test_boss.gd`).
- [x] The boss takes the archer, mage and healer forms at 75, 50 and 25% HP, keeping its share
  of HP rounded up, never knocked out by a change, and a blow past several thresholds goes
  straight to the deepest form. Rook, Mira and Vella join it at half HP unless the party recruited
  them (`test_boss.gd`).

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

## Run the import pass first, or nothing will work

`.godot/` is generated and gitignored, so a fresh clone — or any checkout where you have
not opened the project in the editor yet — has no global script class cache. Without it
every `class_name` in the project is an unknown identifier, the scene fails to parse, the
autoloads come up `Nil`, and Godot **hangs instead of exiting**. You get a command that
never returns and no useful error, which is the worst way to lose twenty minutes.

Run this once after cloning, after switching branches onto new scripts, and after adding
any `class_name`:

```bash
Godot --headless --path group-project --editor --quit
```

It also imports the textures and fonts, which the project theme needs at load time. Then
the commands below work.

### Batch verification (contract scenes + `test_flow.gd`)

Run **both** every `*_contract.tscn` scene and `tests/test_flow.gd` together when verifying a change. Running only the `.tscn` contract scenes misses `SceneTree` game-flow regressions (ability commands, status expiry, AI pathing, pause/retry/restart, menus, dialogue):

```bash
Godot --headless --path group-project --script res://tests/test_flow.gd
Godot --headless --path group-project --script res://tests/test_rules.gd
Godot --headless --path group-project --script res://tests/test_dice.gd
Godot --headless --path group-project --script res://tests/test_ai.gd
Godot --headless --path group-project --script res://tests/test_boss.gd
Godot --headless --path group-project ui/tests/theme_contract.tscn
Godot --headless --path group-project ui/tests/tooltip_contract.tscn
# From the repository root (substitute `/Applications/Godot.app/Contents/MacOS/Godot` on macOS if `Godot` is not on PATH):
set -e
Godot --headless --path group-project --script tests/test_flow.gd
Godot --headless --path group-project --script tests/test_rules.gd
Godot --headless --path group-project --script tests/test_dice.gd
Godot --headless --path group-project --script tests/test_ai.gd
for scene in group-project/common/tests/*_contract.tscn group-project/ui/party/party_hud_contract.tscn group-project/ui/tests/*_contract.tscn; do
  Godot --headless --path group-project "${scene#group-project/}"
done
```

Individual automated targets (all exit non-zero on failure):

```bash
# SceneTree test scripts
Godot --headless --path group-project --script tests/test_flow.gd
Godot --headless --path group-project --script tests/test_rules.gd
Godot --headless --path group-project --script tests/test_dice.gd
Godot --headless --path group-project --script tests/test_ai.gd

# Headless contract scenes
Godot --headless --path group-project common/tests/billboard_contract.tscn
Godot --headless --path group-project common/tests/camera_contract.tscn
Godot --headless --path group-project common/tests/character_placement_contract.tscn
Godot --headless --path group-project common/tests/combat_animator_contract.tscn
Godot --headless --path group-project common/tests/combat_view_contract.tscn
Godot --headless --path group-project common/tests/grid_contract.tscn
Godot --headless --path group-project common/tests/hit_feedback_contract.tscn
Godot --headless --path group-project common/tests/input_contract.tscn
Godot --headless --path group-project common/tests/iso_mesh_contract.tscn
Godot --headless --path group-project common/tests/lighting_contract.tscn
Godot --headless --path group-project common/tests/party_follow_contract.tscn
Godot --headless --path group-project common/tests/perf_budget_contract.tscn
Godot --headless --path group-project common/tests/scene_contract.tscn
Godot --headless --path group-project common/tests/transition_contract.tscn
Godot --headless --path group-project common/tests/unit_mover_contract.tscn
Godot --headless --path group-project common/tests/visuals_contract.tscn
Godot --headless --path group-project ui/party/party_hud_contract.tscn
Godot --headless --path group-project ui/tests/combat_hud_contract.tscn
Godot --headless --path group-project ui/tests/layout_contract.tscn
Godot --headless --path group-project ui/tests/main_menu_contract.tscn
Godot --headless --path group-project ui/tests/state_rig_contract.tscn
Godot --headless --path group-project ui/tests/theme_contract.tscn
Godot --headless --path group-project ui/tests/tooltip_contract.tscn
```

Headless smoke (manual until CI):

```bash
Godot --path group-project --headless --quit-after 2
```

Expect boot lines for AudioManager + Main with no SCRIPT ERROR.

## Tester rig (#35)

`ui/tests/state_rig.tscn` walks the game through every `GameManager` state by clicking,
hosting the real `common/scenes/main.tscn` so each state shows the shipping UI:

```
godot --path . ui/tests/state_rig.tscn
```

The drawer on the right drives it (including `Preview dialogue`, which routes to `EXPLORATION`
and starts Rook's conversation in `DialogueRunner`). A state more than one hop away is
reached by walking the shortest legal route through `GameManager.TRANSITIONS` — the rig
never writes `current_state`, so anything illegal in the game is illegal there. Its Sheets
tab shows Macie's combat, dialogue and pause sheets with every region the code names boxed
over the art, read live out of the project `Theme` and `TurnOrderBar`.

- [x] Routing reaches every state, proposes no transition the table disallows, and never
  routes a state to itself; the sheet overlay reads its regions off the live theme and
  every one falls inside the sheet it came from; every sheet in `SHEETS` resolves and
  loads; and `STATE_NOTES` / `SHEETS` cover every `GameManager.State` with no stale
  missing-surface claims. Covered automatically by `ui/tests/state_rig_contract.tscn` —
  run `godot --headless --path . ui/tests/state_rig_contract.tscn`, which exits non-zero
  on failure.
- `ui/tests/state_rig_look.tscn` saves a frame of each mode to `user://state_rig_*.png`,
  for the parts no assertion can judge: whether the drawer leaves room for the game, and
  whether a boxed region sits over the art it names. Needs a window.

All three sheets (`combat_sheet.png`, `dialogue_sheet.png`, `pause_sheet.png`) live in
`ui/assets/` and are resolved there by `state_rig.gd`.

## Click to select, click to move (#36)

`UnitMover` on `levels/world.tscn` owns the exploration gesture: click a unit to select
it, click a floor cell to walk it there along the `Pathfinder` route. In combat the same
two clicks are `CombatHud`'s and go through `CombatManager`, so the mover stands down to
marking whoever is acting — two owners of one gesture is how a unit gets moved twice.

- [x] A walk is the whole route one cell at a time, never a jump; the cell is set before
  the tween, so the grid's occupancy registry is right at every step rather than only at
  the end; an unreachable cell is refused without moving anything; the gesture is dead in
  every state but exploration; combat's mark does not follow the actor back out into the
  world; and a walk holds input and gives it back, including when a context change cuts
  it short. Covered automatically by `common/tests/unit_mover_contract.tscn` — run
  `godot --headless --path . common/tests/unit_mover_contract.tscn`, which exits non-zero
  on failure.

Moving a fighter during a battle is the same two clicks, but they go through
`CombatHud._on_cell_selected` and `CombatManager.move_current` rather than the mover, and
they have their own cover now that combat has a camera: `combat_view_contract.tscn`
resolves a cell under the cursor and checks that picking it moves whoever is acting.

## Followers (#52)

`PartyFollow` on `levels/world.tscn` walks each follower into the cell the unit ahead of it
just left, stepping through `UnitMover` so followers face and tween like any walk.

- [x] The line follows one cell at a time, and no two units ever share a cell. A follower out
  of line walks back into place once the leader stops, and the ones behind follow its steps.
  A recruit added with `add_follower` joins the back, and one freed without
  `remove_follower` drops out.
- [x] Only a catch-up holds input, so a walk with the line intact gives it straight back. A
  catch-up gives input back when it ends, when exploration ends, or when a follower is walled
  in, and leaves followers standing idle.
- [x] A walk cut short by a change of state, such as a fight or a conversation starting
  mid-walk, sets nobody off, during it or once back in exploration.
- Covered automatically by `common/tests/party_follow_contract.tscn`, which exits non-zero on
  failure.

## Testing abilities, XP and feats

How to make them is in `combat/EDITOR_GUIDE.md`, and what exists is in `combat/abilities/README.md` and `combat/feats/README.md`. All of these run headless.

- [x] Statuses read through the character: armor, damage, movement, Stun, HP over time. Reapplying refreshes to the longer duration, only `stacks` adds a copy, and Cleanse removes the harmful ones (`test_flow.gd`, `_test_status_effect_rules`).
- [x] An area catches by its shape (square, diamond, cross) and by `affects` (enemies, allies, everyone), and a wall stops its spread (`test_flow.gd`, `_test_area_affects_and_shapes`, `_test_area_blocked_by_walls`).
- [x] The area footprint is previewed on hover, cut off by walls, and cleared when the pointer leaves, the ability is cancelled or a single-target ability is armed (`common/tests/combat_view_contract.tscn`).
- [x] Tooltips read their figures from the ability: shape, who an area catches, status and its chance, status-only abilities, Cleanse, and a learned ability's uses (`ui/tests/tooltip_contract.tscn`).
- [x] The roll pop-up shows only the dice, with no caption text (`common/tests/combat_animator_contract.tscn`).
- [x] XP: a won fight shares its enemies' XP, a level-up owes a pick, a recruit joins with a quarter of the lowest XP, a hostile NPC is worth far more, and a retry keeps XP, level and picks (`test_flow.gd`, `_test_xp_and_level_ups`; `test_rules.gd`).
- [x] Level-up offers: the same run offers the same cards, `requires`, `requires_any` and `min_level` gate them, tags make a card likelier, and a taken ability or feat joins the member (`test_flow.gd`, `_test_level_up_offers`, `_test_level_up_requirements`).
- [x] The level-up picker opens over exploration with three cards, one member at a time, closes when every pick is made, and shows a focus highlight only for the keyboard and pad (`test_flow.gd`, `_test_level_up_picker`). `LEVEL_UP` is the last game state and only leads back to exploration (`_test_level_up_state`).
- [x] Every feat has a check of its numbers and its limits: Shatter, Momentum, Juggernaut, Splinter and Riposte (`_test_shatter`, `_test_feat_hooks`) and the other 19 (`_test_fighter_feats`, `_test_archer_feats`, `_test_healer_feats`, `_test_mage_feats`, `_test_any_class_feats`), all in `test_flow.gd`.
- [x] A feat's side damage resolves with its shot but shows its number when the shot lands (`common/tests/combat_animator_contract.tscn`).
- [x] A Stun's skipped turn floats "Stunned" over the fighter (`common/tests/hit_feedback_contract.tscn`).
- [x] A downed fighter whose HP comes back, from a heal or a Regen tick, stands up again, and one nothing heals stays down (`common/tests/visuals_contract.tscn`).
- [x] The endless class sheets (`entities/stats/endless/`) have +1 in the class's damage stat and 0 elsewhere, their own max HP, the story sheet's armor, loadout and pool, and each character joins on the story sheet or the endless one when asked (`test_rules.gd`, `_test_endless_sheets`).
- [x] +1 stat feats count on the member, not the shared sheet: modifier, rolls, initiative and max HP, stacking, and a wounded member gains the HP without a full heal. Endless sheets offer them at feat levels and again after taking one, ordinary feats once, and story sheets never (`test_flow.gd`, `_test_stat_feats`, `_test_endless_level_up_offers`).
- [x] Every elemental ability has its element (its damage type), its status, if any, is the same element or none, and Zap, Lightning Lance, Smite and Radiance deal elemental damage with no status. Fireball burns 50% of the time, and Ensnaring Shot keeps a plain Slow (`test_rules.gd`, `_test_elements`). Shatter fires on Freezing and ignores a plain Slow (`test_flow.gd`, `_test_shatter`).
- [x] A tooltip names the element, and a +1 stat feat shows in the damage span (`ui/tests/tooltip_contract.tscn`).
- [x] Endless mode's numbers (`common/endless_config.tres`): small floors that grow to a cap, a boss floor every few floors with company later, enemy levels and extra fighters. A boss floor's pack has distinct bosses with their forms and XP and none of the story boss's recruit-based adds (`test_rules.gd`, `_test_endless_config`).
- [x] Enemies learn one ability per level from their sheet's pool, in the order it unlocks them, with their uses and never a feat, and the same run draws the same ones (`test_rules.gd`, `_test_enemy_leveling`). A run rolls each recruit's first floor in range and the same from the same seed, and offers only recruits whose floor has come who aren't in the party or beaten (`_test_endless_run`).
- [x] The Endless button sits under Start in the pad's focus ring (`ui/tests/main_menu_contract.tscn`).
- [x] Endless end to end (`test_flow.gd`, `_test_endless_mode`):
  - The button starts a run on a small floor 1 with an exit and no boss, the hero on the endless sheet (+1 STR, 20 HP). Story mode keeps the story sheet and stops at level 4.
  - The exit leads to floors of the size the config gives. Floor 5 has one boss standing where an ordinary fight would, floor 15 has two, and floor 6 none, with its enemies marked level 2.
  - A floor holds only the recruits whose floor has come, who haven't joined or lost.
  - Endless levels need less XP than story's and go on past level 4. A recruit joins at the party's lowest level (or a level below with the lag set) owing a pick per level it skipped.
  - Each level-up adds `hp_per_level` max HP, arriving at full HP. A snapshot keeps it, a downed member gains it without standing back up, and story level-ups add nothing (`_test_level_hp`).
  - Every 2 DEX is 1 armor (added to the sheet's, shrinking hits, counting a +1 DEX feat) and every 3 INT is 1 damage on a damaging ability's hit, never on a heal, and the tooltip's damage span includes it. Story mode has neither (`_test_stat_passives`).
  - An ability that knocks an enemy out sends a killing blow, and the one who landed it earns a share of the victim's XP on top of the split. An enemy's kill earns nothing (`_test_endless_killing_blows`).
  - Revive targets a downed ally and only one, brings them back on its roll (at least 1 HP) without their harmful statuses, and costs the healer's action. In a fight its button says "No downed ally in range" until someone falls (`_test_revive`, `_test_revive_in_a_fight`).
  - Beating a boss doesn't end the run and pays its XP with the killing blow's bonus. The game over panel shows the floor reached, and restarting returns to story mode.

## Testing encounters

Start a run, click an NPC to talk, and walk the hero onto a regular encounter or the boss cell to fight.
`common/tests/dungeon_generation_contract.tscn` exercises this route on the generated dungeon.

To watch the AI play both sides, use `tests/fight_viewer.tscn` or the headless `tests/watch_fight.gd` command documented above.
