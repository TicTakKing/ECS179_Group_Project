# Gogo #

<!-- SCAFFOLD. Adopted from the course template:
     https://github.com/dr-jam/GameplayProgramming/blob/master/ProjectTemplate-README.md
     The two worked example claims are not copied here; read them at that link.
     Everything in bold or in a comment is a prompt to be replaced, not content. -->

Gogo is the working title, named after the Godot character because the game uses Godot.

## Summary ##

A dungeon crawler in Godot 4. You lead a party across a grid one cell at a time, drawn as
32px pixel-art sprites under a fixed 45-degree orthographic camera. The adventurers you
meet underground can be talked into joining you or fought where they stand, and whoever
joins fights beside you afterwards.

Combat is turn-based on simplified D&D rules. Initiative is a d20 plus dexterity, rolled
once when the fight starts. Each fighter gets one action, one bonus action and a movement
budget they can spend either side of acting, so a turn can be move, swing, move. Damage is
dice plus a stat modifier, shrunk by the target's armor. Abilities are data: one `.tres`
per ability carrying its cost, dice, range and area, so the sword, the bow, fireball and
the health potion are one system configured four ways. Knocked-out party members come back
after the fight; losing everyone is a game over you can retry from the snapshot taken when
the fight began. The run ends at a boss.

Not all of that is reachable in the current build. **Gameplay Explanation** below says what
is, and how to get to the rest.

## Project Resources

- Repository: <https://github.com/TicTakKing/ECS179_Group_Project>
- Proposal / initial plan:
  <https://docs.google.com/document/d/1la1EcKJhZNZA5YNdPN-SGL6ileKItbW-5YvH3LnHWxU/edit>
  — core concept, the scene tree we planned, roles and per-role timelines. It was written
  for 2D and the implementation went 3D, so several of the classes in its Figure 1 landed
  under other names or not at all.
- Local Web build: run [`./play-web.sh`](play-web.sh) from the repository root on macOS.
  It exports the current `HEAD` commit, serves it at `http://127.0.0.1:8061/`, and opens
  Firefox. Staged and unstaged edits are left out.
  Press Ctrl+C to stop the server.
- Published Web build: Coen King is handling the itch.io upload in issue #47. The project
  needs itch.io's SharedArrayBuffer setting for the threaded build.
- Trailer: outstanding. Trailer and press kit are Coen King's sub-role. The source video
  file is what gets submitted to Trailers, with a streaming link alongside it if we have one.
- Press Kit: outstanding, Coen King's, to be hosted on GitHub or CS web space.

Still to confirm as posted in Gameplay Programming Project Groups: this repository, the
initial plan, and the progress reports.

## Gameplay Explanation ##

### What a run reaches today

Choose Start or press Enter on the title screen to enter the dungeon. Click the hero and then
a floor cell to walk there. Click Rook, Mira, or Vella to talk and recruit them. Walk
onto an encounter cell or the boss cell to start a fight. Regular encounters draw from a
pool of enemy groups based on party size. Victory clears the encounter and Retry restores
the same fight after a defeat.
The camera follows the hero as you walk, so floor beyond the starting view becomes clickable.
Select Hero or a recruited ally and click a destination. Another ally can start walking
before the first arrives. Fight and Boss labels mark combat entry points.
The view expands to fit the window and keeps the hero in frame while you turn the camera.
Unrecruited NPCs leave the route open if you end the conversation. If they turn hostile,
their combat sprite comes from the same character definition used for recruitment.

The title screen stays visible while the dungeon loader runs WFC in the background.
The loader opens marked doorways between regions and connects remaining edge fragments.
Start opens the dungeon once its floor and encounters are ready. The 48×48 map has two
regular encounters and a boss cell at the farthest walking distance from the start.
Restart clears the old dungeon and chooses a different seed. The authored floor is
available if generation fails.

The slime uses the melee enemy sprite. The boss uses the archer sprite
as a stand-in. Ally and Enemy labels identify fighters on the board, and A/E badges
mark the turn order. Arm an ability, then click the fighter you want to target. The
hover readout explains when a wall or another targeting rule blocks the attack.

### Controls

Every binding is an input action in `project.godot`, so all of it rebinds in one place.

| | Mouse and keyboard | Gamepad |
|---|---|---|
| Pick a cell or a unit | left click | step the cursor onto it, then A |
| Step the cell cursor, in a fight | WASD or the arrow keys | left stick or d-pad |
| Confirm | Space or Enter | A |
| Cancel, or disarm an armed ability | Backspace or right click | B |
| Pause | Escape | Start |
| Rotate the camera 90 degrees, including while walking | Q and E | the shoulder buttons |
| Zoom | the mouse wheel, or `=` and `-` | the triggers |

In exploration the movement keys do nothing yet: they emit a movement intent that nothing
subscribes to, and walking is point-and-click. In a fight those same keys and the stick
step the cell cursor, which is what lets a whole fight be played with no mouse in the room.
Targeting is split in two throughout: the ability bar arms an ability and the grid picks
the target, so with nothing armed a picked cell is a move instead.

### Combat, and how to win one

Initiative is `randi_range(1, 20) + dexterity`, rolled once per fighter when the fight
starts, highest first, ties kept in spawn order. On your turn you have one action, one
bonus action, and a movement budget equal to your `move_range` in grid steps, spendable
either side of acting, so move, swing, move is legal; `CombatManager.undo_move()` takes
steps back until you act.

An attack rolls its dice plus the user's modifier for its stat, and armor shrinks the
result along a curve (`10 / (10 + armor)`) instead of subtracting from it, so no amount of
armor makes anything immune and a landed hit always takes at least 1 HP. Every shipped
ability has 100 accuracy, so attacks do not miss. A party member at 0 HP is knocked out for
the rest of the fight and comes back healed when it ends; an enemy at 0 HP is gone for
good. Lose the whole party and the game-over screen retries the same encounter from the
snapshot taken when it began. Beat the boss and you win.

The four party characters, from
[`group-project/entities/stats/`](group-project/entities/stats/) and
[`group-project/combat/abilities/`](group-project/combat/abilities/):

| | HP | Armor | Move | Action | Other ability |
|---|---|---|---|---|---|
| Hero (Fighter) | 24 | 4 | 5 | Sword, 2d6+STR, adjacent only | Health Potion, 2d6 on himself, twice per dungeon |
| Rook (Archer) | 16 | 2 | 6 | Bow, 2d4+DEX, out to 10 cells | Health Potion, once per dungeon |
| Mira (Healer) | 14 | 1 | 4 | Smite, 1d8+INT, out to 5 cells | Mend, 2d4+INT, bonus action, three times per dungeon |
| Vella (Mage) | 12 | 0 | 4 | Zap, 1d10+INT, out to 8 cells | Fireball, 8d6+INT against enemies in a 3×3, both actions, once per dungeon |

Use the Hero's armor to close into melee while Rook, Mira, and Vella attack from farther back.
Save the single use of Fireball for a cluster of enemies. Health Potion uses a bonus
action, so the Hero and Rook can still attack on a turn when they heal. Limited ability
uses refill when `PartyManager` loads a dungeon.


**Add it here if you did work that should be factored into your grade but does not fit easily into the proscribed roles! Please include links to resources and descriptions of game-related material that does not fit into roles here.**

# Code Structure #

Two views of how the game is wired: what is alive at runtime, and the path a single click
takes through it. Godot's project root is [`group-project/`](group-project/), so every
`res://` path below is relative to that folder.

## What is alive at runtime

Five autoloads exist for the whole run. `main.tscn` is the only scene that is ever loaded:
`Main` keeps both branches mounted and toggles visibility between them.

```mermaid
flowchart TB
  subgraph auto["Autoloads: alive for the whole run"]
    GM["GameManager<br/>states + TRANSITIONS<br/>boot and restart at title screen"]
    EB["EventBus<br/>signals only, no logic"]
    PM["PartyManager<br/>roster, snapshot, retry"]
    PF["Pathfinder<br/>paths over the live GridModel"]
    AU["AudioManager"]
  end

  subgraph scene["main.tscn: the only scene that runs"]
    MAIN["Main"]
    IN["InputController<br/>sole owner of raw input"]
    DNC["DayNightCycle<br/>four-minute light orbit across title sky and gameplay; paused during PAUSE"]
    DR["DialogueRunner<br/>recruit / fight"]

    subgraph world["World: levels/world.tscn"]
      TC["TileController<br/>owns the world GridModel"]
      GR["GridRenderer<br/>batched tiles with a shared surface atlas, torches and sky"]
      DOORS["Doorways<br/>extruded pixel-art leaves beside walkable openings"]
      CR1["CameraRig<br/>45° ortho + zoom + yaw + bounds"]
      CU1["CellCursor<br/>gated on EXPLORATION"]
      UM["UnitMover<br/>Estragon’s exploration walks after recruitment tutorial"]
      PFW["PartyFollow<br/>followers trail Hero"]
      WE["WorldEntities<br/>spawn placement, dialogue and encounter triggers"]
      GUIDE["EncounterGuidance<br/>tutorial checklist, floor arrows and panel placement"]
      DL["DungeonLoader / WFCProcessor<br/>generates the randomly seeded first floor at the title screen"]
      CHS["Characters<br/>wall-clipped projected art with directional cast shadows"]
      WL["WorldLighting/SunLight<br/>single-split shadows"]
    end

    subgraph fight["Combat: combat/combat.tscn"]
      CM["CombatManager<br/>turns, budgets, animation pacing, win/lose"]
      TQ["TurnQueue"]
      CQ["CommandQueue<br/>Move / Ability / Wait"]
      AIP["AIPort → ai_controller"]
      BF["Battlefield<br/>owns terrain-only GridModel and wall cover"]
      CR2["CameraRig<br/>zoom + yaw + follow + bounds"]
      CV["CombatView<br/>camera, movement and attack highlights, side labels"]
      GO["GridOverlay"]
      CU2["CellCursor<br/>gated on COMBAT"]
      HF["HitFeedback<br/>flash, hitstop, floating numbers"]
      CA["CombatAnimator<br/>queues fighter movement and attacks"]
      CVS["CharacterVisuals<br/>projected artwork and directional cast shadows, replaced at boss phases"]
      DICE["DiceLayer / DiceOverlay<br/>shows the player roll before impact"]
      CL["CombatLighting/SunLight<br/>single-split shadows"]
    end

    subgraph hudlayer["UI: CanvasLayer"]
      HUD["CombatHud<br/>turn order, abilities, hover and optional autoplay"]
      PH["PartyHud<br/>out-of-combat party list"]
      MEN["Menus<br/>main menu (with animated sky) / pause / game over / victory"]
      STATS["PauseMenu / PartyPanel<br/>live stats and selectable roster"]
      DB["DialogueBox"]
    end

    TR["Transition<br/>fade + dungeon wipe (layer 100)"]
  end

  GM -->|"state_changed"| MAIN
  MAIN -->|"shown in EXPLORATION"| world
  MAIN -->|"shown in COMBAT"| fight
  MAIN -->|"binds cursor, mover, follow, rig, and menus"| IN
  MAIN -->|"follows Hero and refreshes bounds on world grid_ready"| CR1
  UM -->|"move_started / step_taken / move_finished / ally_yielded"| PFW
  CV -->|"binds combat cursor and rig"| IN
  EB -.->|"every system subscribes; nobody reaches across the tree"| scene
  EB -->|"transition_requested"| TR
  EB -->|"grid_ready / dialogue_finished / combat_ended"| WE
  TC -->|"installs fixed world door meshes with the grid"| DOORS
  WE -->|"places recruits and encounter markers on grid cells"| CHS
  WE -->|"updates the route from Hero to the next fight"| GUIDE
  WE -->|"Hero steps onto the marked floor exit"| DL
  CM -->|"waits until the animation queue drains"| CA
  CA -->|"plays and faces fighter animations"| CVS
  CA -->|"presents ability_rolled before attack impact"| DICE
  DL -->|"load_dungeon(data) after validation"| GM
  DL -->|"generation_finished after the floor is installed"| MEN
  IN -->|"confirm_pressed on the title screen"| MEN
  IN -->|"day_night_preview_requested"| DNC
  DNC -->|"updates sun angle and ambient light"| WL
  DNC -->|"updates sun angle and ambient light"| CL
  MEN -->|"opens the first occupied stat card on pause"| STATS
```

## The path a click takes

`InputController` reads `Input` and publishes cell intents. `CellCursor` resolves
them against the active `GridModel` for exploration clicks and hover feedback.
`CombatHud` takes selections directly from `InputController` and sends commands to
`CombatManager`.

```mermaid
flowchart TB
  MOUSE["mouse / keyboard / gamepad"] --> IN["InputController"]
  IN -->|"cell_selected / cell_hovered"| CUR
  IN -->|"cell_selected(cell)"| HUD["CombatHud<br/>in COMBAT (+ hover readout)"]
  IN -.->|"armed mouse targeting: legal floor target or projected sprite body"| HUD
  CUR["CellCursor<br/>drops off-map cells, attaches cell info"]
  CUR -->|"EventBus.cell_clicked(cell, info)"| UM["UnitMover<br/>in EXPLORATION"]
  CUR -->|"EventBus.cell_clicked(cell, info)"| WE["WorldEntities"]
  WE -->|"request_talk(npc_id)"| DR["DialogueRunner"]
  UM -->|"step_taken(unit, cell)"| WE
  WE -->|"start_boss_encounter()"| GM["GameManager"]
  WE -->|"encounter_started"| EB["EventBus"]
  CUR -->|"EventBus.cell_hovered(cell, info)"| HUD
  CUR -->|"EventBus.cell_hovered(cell, info)"| CV["CombatView"]
  HUD -->|"move_current(cell)<br/>use_ability(ability, target) / use_ability_at(ability, cell)"| CM["CombatManager"]
  HUD -->|"request_party_autoplay()"| CM
  CM --> CQ["CommandQueue<br/>MoveCommand / AbilityCommand"]
  CQ -->|"find_path, other fighters blocked"| PF["Pathfinder"]
  CQ -->|"sets cell"| CH["Character<br/>places via IsoMetrics (combat grid is terrain-only)"]
  CH -->|"hp_changed (direct changes)"| HF["HitFeedback<br/>flash, hitstop, numbers"]
  CQ -->|"fighter_moved(path)<br/>ability_rolled / ability_resolving<br/>ability_used / ability_area_used / ability_resolved"| EB
  CA -->|"emits on target at impact"| HIT["Character.ability_impact_presented"]
  HIT --> HF
  HIT --> CVS
  EB --> CA["CombatAnimator<br/>step tweens, attack anims"]
  CA -->|"play(walk / attack / idle), face()"| CVS["CharacterVisuals"]
  CM -->|"turn_started<br/>combat_state_changed"| EB
  EB --> HUD
  EB --> CV
  HUD -->|"ability_armed_changed"| CV
  CV -->|"movement reach, legal attack targets, hover, turn mark"| GO["GridOverlay"]
  CV -->|"follow, teleport snap, zoom-to-fit"| CR2["Combat CameraRig"]
  AIP["AIPort<br/>enemy turns"] --> CQ
```

## Where things live

```
group-project/
  common/scripts/autoloads/   the five globals above
  common/scripts/             InputController, DialogueRunner, TransitionController, IsoMetrics, PathGrid, Roll, ShaderLighting
  common/scripts/SHARED_INTERFACES.md   the contract between tracks (read before adding a signal)
  common/scenes/main.tscn     the scene that runs
  common/shaders/             tile, billboard (hit flash, derived normals), iso_mesh.tres, lighting.gdshaderinc,
                              selection marker, grid overlay, transition (fade/wipe)
  levels/                     camera_rig.gd, unit_mover.gd, party_follow.gd, world_entities.gd, world.tscn
  levels/grid/                GridModel, TileType, renderer, overlay, cursor, TileController
  common/scripts/cell_step.gd the one per-cell step: UnitMover and Character share it
  levels/dungeon/             WFC generation, validation, DungeonData handoff
  combat/                     CombatManager, CombatView, CombatAnimator, HitFeedback, Battlefield, TurnQueue, CommandQueue, commands/, ai/
  combat/abilities/*.tres     one resource per ability: cost, dice, stat, range
  entities/                   Character, ExplorationCharacter, CharacterDefinition, visuals/ (CharacterVisuals, IsoSprite3D)
  entities/characters/*.tres  hero, rook, mira, vella, slime, boss
  entities/stats/*.tres       stat presets and their ability lists
  dialogue/*.json             conversation trees; rook and mira are recruitable
  ui/                         theme/, hud/, party/, menus, tooltip/, dice/, pause/
  */tests/*_contract.gd       headless (and windowed) contract suites (see tests/TESTING.md)
  ui/party/*_contract.gd      out-of-combat party HUD contract suite
```

One `Character` scene handles every character by loading a `CharacterDefinition` and a
`CharacterStats` preset, so `slime.tres` and `boss.tres` need no separate scenes.

> **Keep these diagrams current.** They are documentation of how the game is wired, and a
> stale diagram costs more than no diagram. If you rename a node, move a system between
> branches, add or remove a signal on `EventBus`, or add/reorganize a folder or contract
> suite, update the diagrams, the folder map, your contribution list, and the `Last checked`
> commit/date below in the same commit. Last checked against `a8f71c3` and the changes in this commit on 2026-12-06.

# External Code, Ideas, and Structure #

If your project contains code that: 1) your team did not write, and 2) does not fit cleanly into a role, please document it in this section. Please include the author of the code, where to find the code, and note which scripts, folders, or other files that comprise the external contribution. Additionally, include the license for the external code that permits you to use it. You do not need to include the license for code provided by the instruction team.

If you used tutorials or other intellectual guidance to create aspects of your project, include reference to that information as well.

## External art

Coen King purchased the character and environment packs. Macie Gard picked the
character art. The CraftPix licence files point to the publisher's terms at
<https://craftpix.net/file-licenses/>.

- Character art: CraftPix sprite sheets for the
  [archer](group-project/common/assets/characters/archer/sprite_sheets/LICENSE.txt),
  [hero](group-project/common/assets/characters/hero/sprite_sheets/License.txt),
  [healer](group-project/common/assets/characters/healer/sprite_sheets/License.txt), and
  [mage](group-project/common/assets/characters/mage/sprite_sheets/License.txt).
- Environment art: the CraftPix Epic RPG World Old Prison tileset, under
  [`group-project/common/assets/environment/old_prison/`](group-project/common/assets/environment/old_prison/).
  150 PNGs mirrored out of the team Drive, with the artist's own two notes files kept as
  `PACK_NOTES.txt` and a `MANIFEST.tsv` mapping every slugified repo path back to the Drive
  name it came from. Only `tileset_terrain.png` and `wall_2_3_tiles_tall.png` are used so
  far. Licence:
  [`old_prison/LICENSE.txt`](group-project/common/assets/environment/old_prison/LICENSE.txt),
  and that folder's
  [`README.md`](group-project/common/assets/environment/old_prison/README.md) records that
  redistribution of the raw files is restricted, which is why they stay inside the repo
- UI art and the Simplified Gothic font, under
  [`group-project/ui/assets/`](group-project/ui/assets/). The three sheets
  (`combat_sheet.png`, `dialogue_sheet.png`, `pause_sheet.png`) are Macie's work for this
  project. The font carries the same CraftPix licence line:
  [`fonts/LICENSE.txt`](group-project/ui/assets/fonts/LICENSE.txt)

## Generative AI

Parts of this project were written with an AI coding assistant. The submission guide asks
that this be distinguished from work written by hand, so each claim should say what was
figured out and what was generated and then reviewed.

# Team Member Contributions

This section be repeated once for each team member. Each team member should provide their name and GitHub user information.

Each member fills in their own section below. One `Competency Claim` block per claim,
using the template further down; a role title or a feature list is not evidence on its own.

## Logan Hillyer

**GitHub:** `12to-the12`

### Main Role

Interface / UI design. The project-wide `Theme`, the combat HUD, and tooltips.

- [`group-project/ui/theme/`](group-project/ui/theme/): one `Theme` registered as
  `gui/theme/custom`, so every Control inherits it and nothing needs a `theme_override_*`
- [`group-project/ui/hud/`](group-project/ui/hud/): turn order bar, unit panel, ability
  bar with uses pips and gamepad focus ring, hover step-cost/target readout, End turn
- [`group-project/ui/tooltip/`](group-project/ui/tooltip/): tooltips composed from live
  data, re-composing while open
- [`group-project/ui/party/`](group-project/ui/party/): out-of-combat party list driven by
  `PartyManager` and `EventBus.party_changed`
- [`party_panel.gd`](group-project/ui/pause/party_panel.gd) hides the previous member's stats
  when the pointer moves directly to another member.
- [`GameManager`](group-project/common/scripts/autoloads/game_manager.gd) opens the title screen
  on boot and restart. Start enters exploration.

### Sub-Role

Input handling, camera setup, character movement, graphics, and performance. See
[`AGENTS.md`](AGENTS.md) for the area split.

- [`group-project/common/scripts/input_controller.gd`](group-project/common/scripts/input_controller.gd):
  mouse, keyboard, and gamepad intents, named locks, and d-pad cell cursor stepping
- [`group-project/levels/unit_mover.gd`](group-project/levels/unit_mover.gd): click a
  unit, click a cell, and it walks there
- [`group-project/levels/camera_rig.gd`](group-project/levels/camera_rig.gd): orthographic
  45-degree camera rig (`IsoMetrics`), clamped discrete zoom, 90-degree step yaw rotation,
  damped follow, teleport snap, and level-bounds clamping
- [`billboard_sprite.gdshader`](group-project/common/shaders/billboard_sprite.gdshader) reads
  the main camera basis directly. World and combat sun lights use a depth bias of `0.03`.
- [`archer_visuals.tscn`](group-project/entities/visuals/archer_visuals.tscn) loads the death
  sprite sheet for each of the four facings.
- Archer, healer, and mage attack animations emit `hit` on the impact frame. The boss uses
  the archer scene as a stand-in.
- [`group-project/combat/combat_view.gd`](group-project/combat/combat_view.gd),
  [`group-project/combat/battlefield.gd`](group-project/combat/battlefield.gd),
  [`group-project/levels/grid/grid_overlay.gd`](group-project/levels/grid/grid_overlay.gd), and
  [`group-project/common/shaders/grid_overlay.gdshader`](group-project/common/shaders/grid_overlay.gdshader):
  combat camera view, terrain-only battlefield floor, and single-mesh move/path/hover overlay
- [`group-project/common/shaders/selection_marker.gdshader`](group-project/common/shaders/selection_marker.gdshader)
- [`group-project/common/shaders/transition.gdshader`](group-project/common/shaders/transition.gdshader) and
  [`group-project/common/scripts/transition_controller.gd`](group-project/common/scripts/transition_controller.gd):
  full-screen fade and directional dungeon-entry wipe driven from `EventBus.transition_requested`
- [`group-project/combat/combat_animator.gd`](group-project/combat/combat_animator.gd):
  queued fighter movement and attacks, with a timeout so a stalled animation cannot
  block later turns
- [`group-project/entities/visuals/character_visuals.gd`](group-project/entities/visuals/character_visuals.gd):
  swaps frame counts before the texture so sprites stay centered when switching
  animations during a combat step
- [`group-project/combat/hit_feedback.gd`](group-project/combat/hit_feedback.gd) and
  [`group-project/common/shaders/billboard_sprite.gdshader`](group-project/common/shaders/billboard_sprite.gdshader):
  hit flash, unscaled hitstop, and `IsoMetrics`-projected floating damage/heal numbers
- [`group-project/common/shaders/lighting.gdshaderinc`](group-project/common/shaders/lighting.gdshaderinc),
  [`group-project/common/shaders/tile.gdshader`](group-project/common/shaders/tile.gdshader),
  [`group-project/common/shaders/iso_mesh.gdshader`](group-project/common/shaders/iso_mesh.gdshader),
  [`group-project/common/scripts/shader_lighting.gd`](group-project/common/scripts/shader_lighting.gd),
  [`group-project/common/scenes/game_environment.tres`](group-project/common/scenes/game_environment.tres),
  and [`group-project/levels/grid/grid_renderer.gd`](group-project/levels/grid/grid_renderer.gd):
  shaped `N.L` and `LIGHT_COLOR` diffuse accumulation, procedural sprite normals and rim
  light, floor specular, warm dungeon environment, and R8 grid-raymarched shader torches
- [`group-project/entities/character.gd`](group-project/entities/character.gd): `IsoMetrics`
  cell placement and `step_to()` / `walk_path()`
- [`group-project/export_presets.cfg`](group-project/export_presets.cfg) and
  [`group-project/common/tests/perf_budget_contract.gd`](group-project/common/tests/perf_budget_contract.gd):
  Web export test/doc exclusion filter, single-mesh draw checks, and 60 FPS budget contract

### Contributions outside of roles.

- [`group-project/ui/tests/state_rig.tscn`](group-project/ui/tests/state_rig.tscn): a
  tester rig that hosts the real `main.tscn` and routes through `GameManager.TRANSITIONS`
  to reach every state, plus a viewer for the UI sheets
- [`WorldEntities`](group-project/levels/world_entities.gd) places generated dungeon actors
  and connects world clicks and movement to dialogue and combat.
- the headless contract suite under `group-project/*/tests/`, and
  [`group-project/tests/TESTING.md`](group-project/tests/TESTING.md)

### Joint contributions.

- [PR #34](https://github.com/TicTakKing/ECS179_Group_Project/pull/34) merged Logan's
  `#25`, `#35`, `#36`, and `#38` branches into `dev` after Vijit's
  [PR #33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33) (`Add UI elements`).
  Four conflicts in
  [`group-project/common/scenes/main.tscn`](group-project/common/scenes/main.tscn)
  (`DialogueBox` and `CombatHud`) and `Main._ready()` in
  [`group-project/common/scripts/main.gd`](group-project/common/scripts/main.gd)
  (dialogue-box wiring, `UnitMover` binding, and the `F1-F4` debug hook) were resolved
  additively with nothing of Vijit's changed, placing both `DialogueBox` and `CombatHud`
  between `UI` and `Menus` so menus draw on top.
- Ahead of that merge (`1ba0a97`), Logan stood down on `ui/menus.gd`, `ui/menus.tscn`, and
  `ui/dialogue/` so Vijit's `#33` versions stayed authoritative, keeping `CombatHud`,
  `TurnOrderBar`, `TooltipText`, the project `Theme`, `InputController`, `UnitMover`,
  `state_rig.tscn`, and the contract tests. Moving `CombatHud`, `TurnOrderBar`, and
  `TooltipText` onto Vijit's `CombatManager` APIs (`turn_order()`, `turn_status()`,
  `targets_for()`, `why_not()`) and deduplicating the UI sheets and font into
  `group-project/ui/assets/` followed after PR #34 in `#78` (`92fd83b`, `6a7200f`).
- Two merge defects git did not flag as conflicts were caught and fixed on the merge
  (`9fce88a`): `main.tscn`'s `load_steps` stayed at `9` when both sides raised `8` to
  `9` for ten total resources (which silently drops a resource at load, fixed to `10`),
  and Vijit's three new sheets under `group-project/ui/assets/` (`combat_sheet.png`,
  `dialogue_sheet.png`, `pause_sheet.png`) arrived with `detect_3d/compress_to=1` because
  they predated `importer_defaults` in
  [`group-project/project.godot`](group-project/project.godot) (caught by
  [`group-project/ui/tests/theme_contract.tscn`](group-project/ui/tests/theme_contract.tscn)
  and patched to `0`).
- [`group-project/common/scripts/SHARED_INTERFACES.md`](group-project/common/scripts/SHARED_INTERFACES.md)
  documents the cross-track contracts: the `GameManager` state machine (`state_changed`,
  `TRANSITIONS`), `EventBus` signals, `InputController` as the single raw-input owner
  with named `lock(reason)` / `release(reason)` gates, `GridModel`, `Pathfinder`
  (`PathGrid`), `Billboard` (`size_px`, `body_px`, `footprint_px()`), and camera
  contracts, `detect_3d/compress_to=0` on textures used in 3D, no `#` comments in
  `.tscn`/`.tres` files (checked by
  [`group-project/common/tests/scene_contract.tscn`](group-project/common/tests/scene_contract.tscn)),
  and the split between combat view/HUD (`current_actor`, `move_current`, `use_ability`,
  `end_turn`, `auto_play_party = false`) and `CombatManager` rules.

### Competency Claims

> Claim template preserved in [`readme.md.template`](readme.md.template).

#### Competency claim 1: Interaction Design (Mastery, pending player evidence)

I designed the combat HUD so the player can answer two different questions: can I afford this ability, and is this cell a valid target? The button answers the first question by reading the actor's action cost and remaining uses. An ability can be affordable when the cell I want to attack is out of range. In that case the combat HUD handles the targeting attempt, and the contract exercises the refused attempt followed by a valid attack. The refusal leaves the resource unspent. This distinction lets a player arm an affordable ability and look for a legal target.

On the button face I kept the name and use pips. I moved rules details into a tooltip built from the ability and live actor. An open tooltip refreshes while the pointer stays still, so it can reflect an action or use being spent without requiring the player to re-hover. When I expanded the HUD beyond the Fighter's two abilities, the original horizontal container pushed the Actions panel toward Unit Info. I switched to a flow container with explicit directional focus neighbors and added checks for three, four, and five abilities at 640×480. The same bar hands focus to the board when a pad player arms an ability and brings focus back on cancel.

These changes apply Nielsen's visibility of system status, error prevention, and recognition over recall. The tests show how the interface reacts to input and state. I still need to observe someone unfamiliar with it, revise a specific interaction based on what they do, and repeat the same task on the revised build.

My contribution was the HUD interaction, tooltip composition and focus handoff, and the related contracts. Vijit supplied the combat rules and the dialogue and menu implementations. Macie supplied UI art. Git records Gemini CLI on HUD API and focus changes, Claude on the flow-layout revision, and Codex on later tooltips and this evidence audit. The recorded assistance includes drafting code and tests.

Evidence

- [AbilityButton eligibility, use pips, and refresh callable](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/ui/hud/ability_button.gd#L39-L76)
- [GameTooltip live refresh and width handling](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/ui/tooltip/game_tooltip.gd#L27-L103)
- [Combat HUD contract for focus handoff](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/ui/tests/combat_hud_contract.gd#L361-L446) and [invalid target followed by a valid attack](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/ui/tests/combat_hud_contract.gd#L563-L615)
- [Layout contract for wider loadouts](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/ui/tests/layout_contract.gd#L320-L362) and [flow container revision](https://github.com/TicTakKing/ECS179_Group_Project/commit/6d0ce5769b99c4de5908ebcfd25ed846608f7292)
- [HUD API integration and Gemini CLI credit](https://github.com/TicTakKing/ECS179_Group_Project/commit/6a7200f7d14110fb1a2a96179fc7607da8ac0cd2), [focus routing](https://github.com/TicTakKing/ECS179_Group_Project/commit/e51c806bec6fca7f4cbce748ba19d49011dca8fa), and [later tooltip work](https://github.com/TicTakKing/ECS179_Group_Project/commit/550db116c0f458b7910d177de13ed5d16ac96298)
- [Nielsen's usability heuristics](https://www.nngroup.com/articles/ten-usability-heuristics/) and [course expectations for user experience](https://github.com/dr-jam/GameplayProgramming/blob/master/GameProject.md)

Rubric check

- Met: made an interaction change that affects availability, targeting, feedback, and recovery.
- Met: read live state and exercised ordinary and refused actions, layout growth, and focus handoff in contracts.
- Missing: unfamiliar player trial evidence, an observation-driven change, and a repeat trial. The technical iteration supports the design account. Under the supplied PE3 criterion, even Developed needs the unfamiliar-player trial.

Gaps before filing

Use the same encounter and fixed loadout for both passes. Ask a new tester to identify an available action, spend it, explain the disabled button, try an out-of-range target, cancel to choose another ability, and complete the turn. Let them work without instruction. Write down wrong clicks, time to recover, and what they thought the interface was telling them. If the tester can't distinguish a spent action from an invalid target, revise the specific cue they missed. Repeat the tasks with the same fixture and an unfamiliar tester on the second build. Record both commit IDs, the response counts, and one before-and-after clip or screenshot.

Checkoff prep

- Why can a bright button still lead to a refused attack? AbilityButton checks actor affordability. The HUD and command validate the chosen target afterward.
- What changes if a hover survives an ability use? The tooltip's refresh callable recomposes the current figures and refusal.
- Why did a third button move the whole panel? The earlier horizontal layout grew its minimum width. The flow layout wraps inside the panel.

#### Competency claim 2: Engine Usage (Mastery)

I built an input boundary and projection contract for a Godot game that shares a view between camera motion, a tactical grid, and flat UI. A walk and a camera turn can each suspend interaction. If either could unlock a shared boolean, a player could select a stale cell while the other operation still owned the view. InputController keeps a count per lock name, clears transient input and hover when locking, and waits for a held control to be released before movement can resume. State selects the gameplay context. Engine consumers work from signals and lock ownership. The input contract checks context changes, overlapping lock ownership, blocked input during yaw, and routing after release. This is the dependency boundary discussed in the course Observer Pattern reading.

At 45 degrees, Godot's normal orthographic projection compresses the tile depth on screen. I kept the camera orthographic, defined the scale in IsoMetrics, and applied the inverse pitch to clip-space Y for world shaders. Screen-to-camera and camera-to-screen are paired so a mouse ray and projected label still point to the rendered cell. I set up the rig at runtime to avoid storing the same derived projection values in both scenes.

The screen-space fix exposed a second engine pass. The light's shadow pass uses the light matrices, so the same stretch displaced casters in the shadow map. I made callers pass the engine's shadow-pass flag and added a shader audit. The fix commit records windowed comparisons with and without the guard and a deliberate false flag to verify that the audit fails. The current headless camera contract exercises rig behavior and scan arithmetic. The reported tile-count failure needs a current windowed check. My claim rests on input ownership and the diagnosed shadow-pass defect.

I also built a reusable transition controller. The same CanvasLayer drives the fade and wipe, owns the active tween and screen input barrier, and clears them when idle. The integration contract interrupts a wipe during Pause and checks that only the replacement emits completion and that the underlying UI is clickable again.

My parts were input routing, IsoMetrics and shader integration, the transition controller, and their tests. Vijit's GameManager provides state. The rig and shader work uses Godot's projection and rendering passes; sprite art is credited separately. Git records Gemini assistance on input and transition work and Claude assistance on the shadow-pass patch and tests. Codex checked evidence and drafted this account.

Evidence

- [InputController lock ownership and suppression](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/common/scripts/input_controller.gd#L108-L171) and [input contract for camera lock and release](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/common/tests/input_contract.gd#L569-L606)
- [IsoMetrics projection and paired coordinate conversions](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/common/scripts/iso_metrics.gd#L10-L72) and [shader projection guard](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/common/shaders/iso_stretch.gdshaderinc#L14-L31)
- [shadow displacement diagnosis, failure injection, and windowed result](https://github.com/TicTakKing/ECS179_Group_Project/commit/46bb22e2fb24b7cf0e9cb751fb0ceca220fa0024)
- [Transition replacement and cleanup](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/common/scripts/transition_controller.gd#L121-L182) and [transition contract across Pause](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/common/tests/transition_contract.gd#L342-L391)
- [Transition integration and recorded verification](https://github.com/TicTakKing/ECS179_Group_Project/commit/5fadad768eef0d124f1442514c02282af5799004)
- [Camera test headless versus rendered checks](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/common/tests/camera_contract.gd#L49-L111) and [course Observer Pattern reading](https://github.com/dr-jam/GameplayProgramming/blob/master/ObserverPattern.md)

Rubric check

- Met: chose explicit Godot signal and rendering-pass ownership for a changed problem.
- Met: justified lock counts against a flag and paired projection math against separate per-scene values.
- Met: diagnosed ordinary and failure paths, checked interrupted transitions, and recorded an actual before/after for the shadow defect.
- Partly met: the current rendered-frame check is unverified. Headless coverage and the historical shadow comparison address different questions.

Gaps before filing

Confirm the instructor can open the repository. For any claim about current 32-pixel rendered alignment, rerun the windowed camera contract and save the tile-count output and frames at the pinned build. A failure there would narrow the claim to the evaluated input and shadow behavior.

Checkoff prep

- What happens when two callers lock using the same name? The count drops one at a time. The reason remains active until the last holder releases.
- Why pass IN_SHADOW_PASS at each call? A view matrix inside the light pass describes the light. Stretching caster coordinates there misaligns them with the receivers.
- Why doesn't a headless camera pass prove tile pitch on screen? It skips frame readback. It still checks rig and scan arithmetic.

#### Competency claim 3: Game Design Reasoning (Developed, pending matched comparison)

I connected exploration choices to outcomes that persist in the dungeon. Before my world integration, the debug hooks could start Rook's dialogue or a test fight. I made an NPC's cell a normal way to start the conversation and tied each result back to the same world marker. Recruitment converts the world actor into a follower. If the conversation starts combat, the marker stays associated with the encounter through a loss and can be removed after a win. The player can leave exploration with a new party member or enter a fight over the same kind of encounter, and the world reflects the choice when control returns.

Salen and Zimmerman's Meaningful Play reading gives me two questions to ask here: can the player tell what their choice did, and does it matter outside the immediate menu? The follower on the floor is one cue, and the changed roster carries into later fights. Choosing hostility makes the adventurer a current opponent and removes the world actor on victory. The contract verifies Rook's recruitment and Vella's hostile outcome as separate steps. That evidence demonstrates both integration paths. A matched comparison of the same NPC decision is still missing. The obvious weakness is that adding an ally can dominate fighting them if the game offers no reason to take the fight. I would check whether players can explain a reason for each choice before claiming the design creates a balanced tradeoff.

Vijit wrote the underlying dialogue and party systems, and Dominic authored the line-of-sight implementation. My evidence concerns the connection between the authored choices, the exploration actor, and the subsequent state in play. The dialogue choice and line-of-sight rule are teammate work. Codex assisted with the exploration implementation, contract, and this draft. I still need to confirm which encounter-design decisions I made personally and can defend before filing this claim.

Evidence

- [WorldEntities handles NPC click, choice outcomes, and encounter cleanup](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/levels/world_entities.gd#L222-L268)
- [World contract verifies recruit, then hostile NPC and cleanup](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/common/tests/world_entities_contract.gd#L31-L76)
- [Normal exploration handoff](https://github.com/TicTakKing/ECS179_Group_Project/commit/cb2f03c3028e9eaf4552639dba97ba5d9a37e165)
- [Salen and Zimmerman, Rules of Play, Meaningful Play](https://sites.cc.gatech.edu/classes/AY2006/cs4455_spring/documents/sz-unit11.pdf#page=7)

Rubric check

- Partly met: supplied an implementation that exposes an existing choice in normal play and gives it persistent consequences. Ownership of the original mechanic and choice is shared.
- Partly met: the tests distinguish two outcomes across NPCs. There is no pinned, same-NPC comparison or observation that players see a tradeoff.
- Met: explained immediate feedback and later consequences, with a concrete weakness.
- Missing: firsthand design ownership and evidence for a substantial revision beyond integration. Do not file this as Developed until the comparison and ownership are clear.

Gaps before filing

Start twice from the same state with Rook. Recruit him once, then choose hostility from the same dialogue on the second run. Record the resulting roster and on-map actor, what happens in the next regular battle, and whether either choice imposes a meaningful cost. If recruitment simply dominates, own one small terrain or encounter change that creates a real choice and compare it against the current encounter. A line-of-sight alternative would require my own documented encounter or terrain design plus two playable outcomes, such as spending movement to open a shot versus holding position and taking another action. Dominic's rules, on their own, cannot support my claim.

Checkoff prep

- Who made the choice and who made it reachable? Vijit's dialogue and roster own the choice. WorldEntities connects it to the normal world click and updates the actor.
- What does the player see immediately after recruiting? Dialogue closes and the same actor becomes a follower.
- What is missing from the current comparison? It recruits Rook and fights Vella. A controlled comparison would repeat one NPC's dialogue from the same save state.

#### Competency claim 4: Interaction Loops (Developed)

I built the combat presentation cycle around the player reconsidering their next move. Hovering over a reachable cell traces a route. When the move is committed, the command sets the authoritative destination and publishes the path. CombatAnimator replays the steps visually without changing that authoritative cell again. CombatView updates the reachable floor after a move, so the player can see what is still available on a split move turn. When a new turn begins, the view tracks the next actor. The turn marker is in the combat overlay because its original home in the exploration branch disappears when the fight opens.

I added the attack response to the same cycle. The animator listens for the impact cue, with a completion fallback for attacks without it. Hit feedback can flash the target, briefly stop time on damage, and show the amount above the target. The resulting position and damage amount give the player information to use on the next choice. This is the course Juice reading's layered feedback idea applied to an action the player repeats each turn. The layers answer separate questions about location, timing, and the amount of change.

The combat-view contract checks path preview, a smaller reachable set after spending movement, restoration after undo, and clearing the player preview on AI turns. The animator commit documents coverage for interruptions, cell invariants, and both impact timings. The hit-feedback contract checks overlapping hitstop cleanup and projected numbers. A tradeoff is that commands can be authoritative before the presentation finishes, so the animator must reconcile interrupted playback without rewinding the rules. My part is the presentation cycle and its response paths. Vijit and Dominic own the combat commands, turn logic, and AI. Git records Gemini CLI assistance on hit feedback, Claude assistance on the animator, and Codex help with later impact work and this evidence audit.

Evidence

- [CombatView reachable layers and path preview](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/combat/combat_view.gd#L161-L258) and [turn camera routing and refresh](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/combat/combat_view.gd#L326-L349)
- [CombatAnimator visual movement and impact](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/combat/combat_animator.gd#L228-L359) and [animator design and regression cases](https://github.com/TicTakKing/ECS179_Group_Project/commit/4036e70b77c67d4009b7c3303c48f329b4f66234)
- [HitFeedback flash, time, and number output](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/combat/hit_feedback.gd#L65-L145)
- [Combat view regression for move, undo, and AI turns](https://github.com/TicTakKing/ECS179_Group_Project/blob/5ed8019e8dc406b38a4b94817a54c0bce6db4e0d/group-project/common/tests/combat_view_contract.gd#L345-L429)
- [Hit feedback implementation and credit](https://github.com/TicTakKing/ECS179_Group_Project/commit/2c1c7782656852afa6340d67a1cae51065892f15)
- [Course Juice reading](https://github.com/dr-jam/GameplayProgramming/blob/master/Juice.md)

Rubric check

- Met: substantially changed the repeated player-action and game-response cycle.
- Met: verified normal use, changed movement budget, and interruption or fallback behavior.
- Met: distinguished presentation ownership from the underlying rules.
- Outside this claim: the Mastery rubric calls for a boss interaction. Dominic owns boss AI and behavior.

Gaps before filing

No missing implementation for Developed. A short capture of move, attack feedback, remaining movement, and the turn handoff would complement the contracts. Keep the capture on the pinned branch and confirm the instructor can access the links.

Checkoff prep

- What is authoritative during the move animation? The command's destination cell. The animation replays position without spending movement twice.
- When does the overlay change after a move? CombatView reads the reachable set again on combat_state_changed.
- How can an animation emit no impact cue and still finish the interaction? The animator uses its completion fallback and clears interrupted playback.

#### Evidence overlap and access

The Interaction Design claim owns HUD availability, tooltips, focus, and the player-study evidence. Engine Usage owns input lock semantics and the renderer's projection boundary. Interaction Loops owns spatial previews, combat animation, impact feedback, and turn framing. Game Design Reasoning uses only exploration consequences and WorldEntities. Where one system calls another, its evidence is used once for the competency it supports. These claims do not use the previous camera exercise, Aegis exercise, Rust ray tracer, jam game, or hydro simulator evidence. Interaction Design is a proposed upgrade of a previously verified competency using a separate project and code.

Code evidence is pinned to 5ed8019e on origin/Logan. This project is private. GitHub's authenticated API can resolve the pinned files on origin/Logan. A grader without repository access cannot open any of the project permalinks. I could verify the public course repository and cited readings. The claims-policy Google Doc could not be fetched in this session, so I used the copy supplied in the assignment prompt. The syllabus recommends one claim from each major domain and one specialization for the final project. This set has three domains and two UX claims, so confirm the proposed four-claim mix with the instructor. Confirm any unrecorded teammate, tutorial, or AI assistance before filing.

## Coen King

**GitHub:** `TicTakKing`

### Main Role
### Sub-Role
### Contributions outside of roles.
### Joint contributions.

## Vijit Dua

**GitHub:** `vijitdua`

### Main Role
### Sub-Role
### Contributions outside of roles.
### Joint contributions.

## Dominic Aung

**GitHub:** `DommyMM`

### Main Role

AI and Behavior Designer ([#13](https://github.com/TicTakKing/ECS179_Group_Project/issues/13)), plus the turn based combat ([#11](https://github.com/TicTakKing/ECS179_Group_Project/issues/11)). Every enemy, the changeling boss, and the party plan their turns through the same system.

- [`combat/ai/ai_controller.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/ai/ai_controller.gd#L20-L62) plans a full turn by scoring every action and bonus action on every target from every cell the fighter can reach, then picks the best.
- [`combat/ai/ai_profile.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/ai/ai_profile.gd) is how a kind of fighter weighs its options. The Spitter keeps its distance and the Shaman heals early ([#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124)).
- [`common/scripts/roll.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/common/scripts/roll.gd#L39-L52) and [`character_stats.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/common/scripts/character_stats.gd) are the dice odds and class sheets ([#20](https://github.com/TicTakKing/ECS179_Group_Project/pull/20)).
- [`common/scripts/path_grid.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/common/scripts/path_grid.gd) is the one pathfinding grid that combat, the AI and exploration all use. It also decides line of sight ([#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122)).
- The changeling boss is in [`combat_manager.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/combat_manager.gd#L314-L372). At 75, 50 and 25% HP it changes form (archer, then mage, then healer) and keeps the same percentage of its HP ([`take_form`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/common/scripts/party_member_data.gd#L65-L89)). At half HP it calls reinforcements: each NPC you didn't recruit, or five generic monsters if you recruited everyone ([#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163)).
- [`levels/party_follow.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/levels/party_follow.gd) walks recruited followers behind the Hero in exploration ([#59](https://github.com/TicTakKing/ECS179_Group_Project/pull/59), [#83](https://github.com/TicTakKing/ECS179_Group_Project/pull/83)).

How an AI turn is planned:

```mermaid
flowchart LR
    start([AI turn]) --> reach[Cells it can reach]
    reach --> score[Score each action and bonus action on each target from the dice odds through armor]
    score --> any{A cell both reach from?}
    any -- yes --> pick[Best turn: expected damage or healing, minus steps walked, plus distance kept for a skirmisher]
    any -- no --> walk[Walk toward the nearest enemy]
    pick --> port[Queue the move, the action and the bonus action as commands]
    walk --> port
    port --> rules[Each command checks the rules again as it runs]
```

The AI scores over the exact odds of every dice total ([`Roll.distribution`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/common/scripts/roll.gd#L39-L52)), each run through the target's armor, instead of the average roll ([`_value`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/ai/ai_controller.gd#L126-L156)). An average hides how armor can cut a small hit to nothing, and the chance of a knockout, so an AI working from averages swings small dice at heavy armor and misses kills it could have taken. Vijit asked for scoring through armor in his [#20](https://github.com/TicTakKing/ECS179_Group_Project/pull/20) review, and [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48) took it to the full odds.

Where it connects: it plans on Vijit's `CombatManager`, `TurnQueue` and commands ([#16](https://github.com/TicTakKing/ECS179_Group_Project/issues/16)), and announces moves, attacks, reinforcements and form changes on `EventBus`, which Logan's animations and HUD play. It reads `PartyManager` to know who you recruited, and Logan's `world_entities.gd` ([#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113)) starts these fights from the map.

Tuning notes, from boss fights played through the game with the AI on both sides, 24 per row, 48 for the full party with backups:

| Party | Joins the boss at half HP | Won before backups | Won with backups |
|---|---|---|---|
| Hero alone | Rook, Mira and Vella | 0/24 | 0/24 |
| Hero and Rook | Mira and Vella | 0/24 | 0/24 |
| Hero, Rook and Mira | Vella | 12/24 | 12/24 |
| All four | nobody, so five backup monsters | 24/24 | 36/48 |

The first three rows can't change, since an NPC joins and no backup is called. Recruiting helps at every step, and a full party now has a real fight of about seven rounds. A lone Hero wins every ordinary enemy group except the one with a Shaman (17 of 20), and `EncounterData.random_regular()` only offers that one once someone has joined ([#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124)).

### Sub-Role

Analytics and Instrumentation. I built tools that play fights through the game with both sides on the AI and record what happens, then used the numbers to make design calls.

- [`tests/fight_viewer.tscn`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/tests/fight_viewer.tscn) shows a fight step by step, and [`tests/watch_fight.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/tests/watch_fight.gd) prints one without a window. Both read the combat events through [`tests/fight_stage.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/tests/fight_stage.gd) ([#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48)).
- **Can the party you have at each point win each fight?** The boss runs showed a solo Hero can't win, which is what makes recruiting matter, and that a full party won every time, which led to the backup monsters ([#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163)). Runs of the ordinary fights set their order from easiest to hardest, and which ones a lone Hero can meet ([#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124)).
- **Does the screen keep up with the fight?** A counter in the boss fight found 5 of 6 turns starting while earlier animations were still playing. [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123) holds each turn until its animations finish, and `test_boss` checks it stays at 0.

### Contributions outside of roles.

- [#116](https://github.com/TicTakKing/ECS179_Group_Project/issues/116) and [#120](https://github.com/TicTakKing/ECS179_Group_Project/pull/120): run from the command line, the AI, rules and boss test suites compiled before the game's global scripts existed, so they failed on a fresh checkout. They now load after startup and fail loudly when they can't.
- [#127](https://github.com/TicTakKing/ECS179_Group_Project/issues/127) and [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128): the dialogue box padding from my [#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33) review, plus a third line of text it silently dropped.

### Joint contributions.

- **Combat, split with Logan** ([#49](https://github.com/TicTakKing/ECS179_Group_Project/issues/49#issuecomment-7398301501)): Logan owns what you see in a fight (camera, board, animations), and I own the rules, turn order and AI. The two sides talk through two events, a fighter moved and an ability was used, so either could change without breaking the other. When his animations and my turn loop disagreed on timing, the fix was [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123).
- **The boss, with Macie** ([#56](https://github.com/TicTakKing/ECS179_Group_Project/issues/56)): when Macie asked on our Discord what the enemies and the boss could do, I proposed that Rook or Mira would join the boss if you didn't recruit them. Macie brought the team's boss story, a changeling that takes the party's forms and uses their skills, and the plan to make every enemy an adventurer from the CraftPix set instead of a slime. I turned the changeling into systems: forms at 75, 50 and 25%, one HP bar across them, and the reinforcements.
- **The festival build, with Logan** ([#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113)): Logan merged everyone's branches and wired the map to start my fights and the boss. I reviewed where it touched my code, and he changed all three points I raised ([`52e8a11`](https://github.com/TicTakKing/ECS179_Group_Project/commit/52e8a11)).

### Competency Claims

#### Competency Claim: System Interrelations (Mastered)

**Claim.** I can design systems that change each other's outcomes on purpose, and check the consequences. In our game, who you recruit changes the boss fight. Every NPC you leave behind fights for the boss, and if you recruit all three it calls generic monsters instead. The enemy AI plans on the same rules and commands as the player, so a rule change reaches both sides at once.

**Technical approach.**

- The boss checks its HP thresholds between turns in `CombatManager` ([`_call_adds` and `_take_forms`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/combat_manager.gd#L314-L362)), never in the middle of a move. When one hit takes it past half HP, it calls its reinforcements before it changes form, because changing form rounds its HP up and could lift it back over the line.
- [`take_form`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/common/scripts/party_member_data.gd#L65-L89) swaps the boss's class sheet and keeps the same percentage of HP, rounding up so a form change never knocks out a boss that was standing.
- Each reinforcement names an NPC who joins only if you didn't recruit them ([`_recruited`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/combat_manager.gd#L363-L372)). When nobody joins because you recruited everyone, the boss calls its backup monsters instead ([#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163)). So your recruit choices decide who you fight. Reinforcements take their place in the turn order by initiative ([`TurnQueue.add`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/turn_queue.gd#L26-L39)) and are announced as they join, so the turn bar shows them where they'll actually act.
- One line-of-sight check serves the rules, the AI's scoring and Logan's range overlay, so the AI never plans a shot the rules refuse ([#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122)).
- Alternatives: the first version ([#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69)) had the boss call two slimes at half HP. We had no slime art, Macie's plan made every enemy an adventurer, and generic slimes weren't unique or challenging. Inspired by Undertale's choices with consequences, I wanted recruiting to matter: leave Rook, Mira or Vella behind and they fight for the boss, recruit everyone and the fight is easier, as it should be. I also weighed a fresh HP bar for each form. With the NPCs you left behind already joining, four bars felt like fighting too many people and made the boss too strong, so it keeps one bar across forms.

**Development and iteration.** The reinforcements started as two slimes. Logan's review found them landing on knocked-out fighters' cells and the turn bar listing two arrivals in the wrong order, which I fixed with tests that fail on the old behavior ([#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99)). Then I tied the reinforcements to recruiting and made the boss a changeling ([#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100), [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121)). Simulated fights then showed the top end was a sure thing: a full party won all 24 fights, in about two rounds. I first tried a stand-in monster for each NPC you recruited, but that took the three-member fight from 12 wins in 24 to 1 and still left the full party at 24 of 24. So the boss calls backup only when you've recruited everyone, and five backup monsters brought the full party to 36 wins in 48 ([#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163)). Recruiting still helps at every step, but a full party no longer walks through the boss.

**Testing and evaluation.** `test_boss` checks that reinforcements join once, that a boss knocked out from full HP calls none, that forms follow the thresholds, and who joins for each set of recruits. The tuning table under Main Role shows the consequence before and after the backups. Limits: the numbers are AI against AI, not players, the fight board has no walls yet so line of sight never blocks, and the festival playtests still have to confirm the boss feels fair.

**My contribution and assistance.** The recruit-or-fight rule was mine, proposed on our Discord before the changeling story was settled, and so was giving a full party backup monsters to fight once the numbers came back. The changeling concept and the adventurer sprites were Macie's. Vijit built the character files and the `CombatManager` and commands I extended, and Logan wired the map in [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113). Claude Code wrote most of the code and tests from my direction, ran the batches of simulated fights, and proposed where the line-of-sight check lives. I made the design decisions and reviewed the changes and results.

#### Competency Claim: Versioning and Team Development (Developed)

**Claim.** I can work through a shared repo's branches, pull requests and issues, and keep my work mergeable while five other people change the same files.

**How.** Each feature went on its own branch from `dev` and into a pull request that links its issue, from [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48) through [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128). Before opening one, I checked that it merged cleanly with teammates' open branches and said so in the description. When one pull request needed another first, I stacked them ([#120](https://github.com/TicTakKing/ECS179_Group_Project/pull/120), [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121), [#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122), [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124)) and gave the merge order.

**What changed.** Logan's combat view ([#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7421749570)) would have broken dev's AI tests on its own, so I ran them with it merged, found why, and posted the order the two needed. I closed issues with what shipped ([#11](https://github.com/TicTakKing/ECS179_Group_Project/issues/11), [#52](https://github.com/TicTakKing/ECS179_Group_Project/issues/52), [#56](https://github.com/TicTakKing/ECS179_Group_Project/issues/56)) and settled [#73](https://github.com/TicTakKing/ECS179_Group_Project/issues/73) with the format already in use. When the festival build had no way into a fight, I offered on [#50](https://github.com/TicTakKing/ECS179_Group_Project/issues/50) to build the triggers. Logan built them in [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113) and carried my commits into his integration unchanged, and TicTak merged it all on Dec 6.

**Testing.** Every pull request lists the test suites and test scenes I ran on it, and whether it merges cleanly with the other open ones.

**My contribution and assistance.** Claude Code ran the git and `gh` commands and drafted the pull request descriptions. I chose how to split and stack the work, and when to open each one.

#### Competency Claim: Code Standards and Review (Developed)

**Claim.** I can give and use specific review feedback, and write code that the next person can change safely.

- **Used:** Vijit's line comments on [#20](https://github.com/TicTakKing/ECS179_Group_Project/pull/20), including scoring the AI through armor, which [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48) did. Logan's review of [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69), fixed in [#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99).
- **Gave:** my [#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33) review flagged the dialogue box's tight padding. I filed [#127](https://github.com/TicTakKing/ECS179_Group_Project/issues/127) with measurements and fixed it in [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128): two spacing constants instead of six hand-placed positions, the text style in a Theme variation instead of set on each label, and a test scene that fails if a long message loses a line again.
- **Also gave:** a [review of [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113)](https://github.com/TicTakKing/ECS179_Group_Project/pull/113#pullrequestreview-6213439090) with three line comments where it meets my code. Logan changed all three the same afternoon ([`52e8a11`](https://github.com/TicTakKing/ECS179_Group_Project/commit/52e8a11)):
  - [picking a fight by its place in a list](https://github.com/TicTakKing/ECS179_Group_Project/pull/113#discussion_r4819048057) became a named `EncounterData.spitter_pack()`, so reordering the list can't change it
  - [the rules saving and restoring a value only the animations read](https://github.com/TicTakKing/ECS179_Group_Project/pull/113#discussion_r4819048062) became an `ability_resolved` signal, so the animation code manages its own state
  - [world labels styled one by one](https://github.com/TicTakKing/ECS179_Group_Project/pull/113#discussion_r4819048064) became a `WorldLabel` Theme variation

**My contribution and assistance.** Claude measured the dialogue box, found the hand-placed positions and the dropped third line, and drafted the [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113) comments, which I edited before posting. The padding problem and the call to fix it were mine.

#### Competency Claim: Interaction Loops (Mastered)

**Claim.** The loop is: explore, recruit or fight the NPCs you meet, take on fights sized to your party, then face a boss whose fight depends on who you recruited. Inside a fight you act and the AI answers in ways you can read. The Spitter backs off, the Shaman heals early, the boss changes form, and its reinforcements appear on the turn bar where they'll act. Each turn plays out before the next starts.

- **Evidence:** [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69) and [#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99) (reinforcements on the turn bar), [#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100) (the forms), [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123) (pacing), [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124) (readable enemy behavior), [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113) (all of it in normal play).
- **Pending:** festival observations. Do players notice the boss changing form and the reinforcements joining, do they connect it to who they recruited, and do they react when the Spitter backs off?

**My contribution and assistance.** The loop's consequence, recruit them or face them at the boss, was my design. Claude Code wrote most of the code from my direction and proposed holding each turn until its animations finish ([#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123)).

#### Evidence overlap

System Interrelations owns how the systems connect: [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48), [#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100), [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121), [#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122), [#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163). Interaction Loops owns what the player sees and how the game answers: [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69), [#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99), [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123), [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124). Code Standards owns the reviews and [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128), and Versioning owns the process. The repo has to be public before graders can open these links.

## Alex Miller

**GitHub:** `alxmiller0145`

### Main Role
### Sub-Role
### Contributions outside of roles.
### Joint contributions.

## Macie Gard

**GitHub:** `mogarducdavis`

### Main Role
### Sub-Role
### Contributions outside of roles.
### Joint contributions.

<!-- ROSTER: settled 2026-12-05 from `git shortlog -sne --all`. Six people, six sections,
     and every one of them now has commits of their own: Logan Hillyer, Coen King (who
     commits under two identities -- TicTakKing's noreply address for web merges and
     coenking3134@gmail.com locally), vijitdua, Dominic (authoring as "Dominic A"
     <dominic.aks01@gmail.com>; DommyMM is the account the Kanban board uses),
     alxmiller0145 and mogarducdavis. The last two were the ones in doubt and are no
     longer: Alex has 14 commits on origin/Alex going back to 2026-10-26, Macie 10 on
     origin/Macie.
     `Coco` is not a seventh person. origin/Coco points at 0a3b5b3, a merge commit of
     Coen's that dev already contains, and carries nothing of its own --
     `git log origin/dev..origin/Coco` is empty. The GridRenderer that the team's notes
     attribute to "Coco" was committed by Coen King in 9d81099.
     The raw claim template is saved in `readme.md.template`. -->
