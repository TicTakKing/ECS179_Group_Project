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
The loader shifts wrapped edge regions into an irregular footprint, opens marked doorways
between regions, and connects remaining edge fragments. Start opens the dungeon once its
floor and encounters are ready. Each map carries two to four regular encounters and a boss
cell at the farthest walking distance from the start.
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
      CGR["GridRenderer<br/>battlefield tiles, torches, and a DungeonBackdrop child for sky past the board edge"]
      GO["GridOverlay"]
      CU2["CellCursor<br/>gated on COMBAT"]
      HF["HitFeedback<br/>flash, hitstop, floating numbers"]
      CA["CombatAnimator<br/>queues fighter movement and attacks"]
      CVS["CharacterVisuals<br/>projected artwork lit by the same sun and torches as exploration, directional cast shadows, replaced at boss phases"]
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
  DNC -->|"sky, sun and torch globals reach the combat sprite shader"| CVS
  DNC -->|"the DungeonBackdrop reads the same sky globals"| CGR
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
> commit/date below in the same commit. Last checked against `9d8cf52` and the changes in this commit on 2026-12-06.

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
- [`group-project/entities/visuals/combat_sprite.gdshader`](group-project/entities/visuals/combat_sprite.gdshader),
  [`group-project/entities/visuals/isosprite3d.gd`](group-project/entities/visuals/isosprite3d.gd),
  and [`group-project/levels/grid/dungeon_backdrop.gdshader`](group-project/levels/grid/dungeon_backdrop.gdshader):
  combat fighters take the same sun, ambient, and raymarched torch light as exploration.
  `IsoSprite3D` reconstructs a world position for each canvas texel from the camera basis
  and `px_per_unit`, so a canvas-item shader can sample a 3D light rig, and the combat
  `GridRenderer` carries a `DungeonBackdrop` plane so sky shows past the board edge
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

#### Competency claim 1: Interaction Design (Mastered, pending player evidence)

I designed the combat HUD around two separate player questions: can this fighter afford the ability, and is the picked cell a legal target? `AbilityButton` answers the first question by reading action cost and remaining uses without duplicating `CombatManager` rules. When an affordable ability has no target in range, the button stays active so the player can arm it and inspect the board; `CombatHud` hands the picked cell to `CombatManager`, reports the specific refusal on the hover readout (out of range, wrong side, or blocked line of sight), and leaves resources unspent. When projected 3D-to-2D combat sprites overlapped cells behind their feet, pointer picking checked the floor tile for valid targets first and fell back to the frontmost visible sprite body rectangle so clicking either the tile or the character selects the right target across all four camera yaws.

To keep button faces clean at 640×480, I placed only the name and use pips on the button and moved numeric rules into `GameTooltip`. Because Godot offers no clean API to dismiss an open tooltip without disturbing hover or focus, `GameTooltip` runs a 0.1-second refresh callable in `PROCESS_MODE_ALWAYS` so live figures update under a stationary pointer. When party rosters expanded past two abilities, the horizontal bar pushed the Actions panel into Unit Info; I replaced it with a wrapping flow container, added explicit wrap-around focus neighbors, and gated focus grabs on `InputController.is_pad_driving()` so keyboard/mouse players never trigger an ability by pressing Space or Enter on a focused button, while pad players pass focus to the grid on arm and return it on cancel or disarm. In exploration, `ExplorationHudLayout` places the `EncounterGuidance` checklist away from projected character bounds and `PartyHud`, checking off tutorial tasks with existing combat-sheet icons.

These choices apply Nielsen's visibility of system status, error prevention, and recognition over recall. Automated contracts verify refused attacks, four-yaw body picking, focus handoff, and three-to-five-ability layouts. To finish Mastery, I still need to observe an unfamiliar player, revise a real usability issue from that session, and re-run the same task.

My contribution was `AbilityButton`, `CombatHud` targeting and hover readouts, `GameTooltip` live refresh, `AbilityBar` wrapping and gamepad focus routing, sprite-body pointer picking, `ExplorationHudLayout`, the `EncounterGuidance` checklist UI, and their contracts. Vijit supplied `CombatManager` rules, `why_not()`, `targets_for()`, `DialogueRunner`, and `menus.tscn`. Dominic fixed dialogue spacing (`#127`) and implemented `TurnOrderBar` name truncation (`6903128`). Macie supplied UI art. Git records Gemini CLI on HUD API integration and focus routing, Claude on the flow-layout revision, and Codex on tooltips, sprite-body pointer picking, and exploration panel layout/checklist icons.

Evidence

- [AbilityButton eligibility, use pips, and refresh callable](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/ui/hud/ability_button.gd#L39-L76)
- [CombatHud sprite-body fallback picking](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/ui/hud/combat_hud.gd#L253-L295) and [GameTooltip live refresh](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/ui/tooltip/game_tooltip.gd#L27-L103)
- [ExplorationHudLayout](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/levels/exploration_hud_layout.gd#L1-L38) and [EncounterGuidance checklist UI](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/levels/encounter_guidance.gd#L42-L98)
- [Combat HUD contract for focus handoff](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/ui/tests/combat_hud_contract.gd#L369-L460) and [invalid target followed by a valid attack](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/ui/tests/combat_hud_contract.gd#L545-L630)
- [Layout contract for wider loadouts](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/ui/tests/layout_contract.gd#L366-L420) and [flow container revision](https://github.com/TicTakKing/ECS179_Group_Project/commit/6d0ce5769b99c4de5908ebcfd25ed846608f7292)
- [HUD API integration](https://github.com/TicTakKing/ECS179_Group_Project/commit/6a7200f7d14110fb1a2a96179fc7607da8ac0cd2), [focus routing](https://github.com/TicTakKing/ECS179_Group_Project/commit/e51c806bec6fca7f4cbce748ba19d49011dca8fa), [tooltip work](https://github.com/TicTakKing/ECS179_Group_Project/commit/550db116c0f458b7910d177de13ed5d16ac96298), [sprite-body picking](https://github.com/TicTakKing/ECS179_Group_Project/commit/18457a0ab68b6830e3e1b47ee6fc79b5d908ad7e), [HUD panel placement](https://github.com/TicTakKing/ECS179_Group_Project/commit/935c01c0e7d0bdcac9e8e283cef0c5628bd05ea4), and [checklist icons](https://github.com/TicTakKing/ECS179_Group_Project/commit/5cbb7fc2bd23debd0016809d14e736e7c04a68b2)
- [Nielsen's usability heuristics](https://www.nngroup.com/articles/ten-usability-heuristics/) and [course expectations for user experience](https://github.com/dr-jam/GameplayProgramming/blob/master/GameProject.md)

Rubric check

- Met: distinct interaction decisions covering affordability vs. target validation, live tooltip refresh, pad-only focus handoff, floor-first/body-fallback pointer picking, and non-overlapping HUD placement.
- Met: automated contracts verify refused commands, 3–5 ability wrapping at 640×480, 4-yaw pointer picking, and focus cycles.
- Missing: unfamiliar-player observation, an observation-driven UI change, and a repeat trial on the revised build (#80). Under the PE3 criterion, do not file as Mastered (or Developed) until #80 runs.

Gaps before filing

Run playtest #80 using the same opening dungeon and first combat encounter with an unfamiliar tester. Ask them to complete the checklist, arm an ability, try an out-of-range target, cancel to move or pick another skill, and end the turn without coaching. Log wrong clicks, recovery times, and misunderstandings (for example, distinguishing a spent action from an out-of-range target, or understanding the recruitment movement lock). Ship one targeted UI fix driven by that observation and retest with a second unfamiliar tester, recording both commit SHAs and before/after captures.

Checkoff prep

- Why can an enabled button still produce a refused attack? `AbilityButton.refresh()` checks `TooltipText.is_payable()` (action budget and remaining uses). Target legality (range, side, line of sight) is evaluated afterward when `CombatHud._on_cell_selected()` calls `CombatManager`, leaving the resource unspent.
- Why does `GameTooltip` refresh every 0.1s instead of closing when resources change? Godot has no dismiss API for active `_make_custom_tooltip` popups; toggling visibility or mouse filter disrupts hover/focus, so `GameTooltip._recompose()` re-evaluates `refresh.call()` on a `PROCESS_MODE_ALWAYS` timer.
- Why gate button focus on `InputController.is_pad_driving()`? A focused `Button` consumes `Space`/`Enter` (`confirm`) and arrow keys, which would fire an ability for keyboard/mouse users and block `InputController` cell stepping.
- How does `CombatHud._fighter_cell_at_pointer()` handle tall sprites overlapping cells behind them? It checks `_input._cell_at_screen(screen)` for a legal floor target first, falling back to `IsoSprite3D.screen_body_rect()` (sorted by `artwork.z_index` and center distance) when no legal floor target was hit (`combat_hud.gd#L255-L280`).

#### Competency claim 2: Engine Usage (Mastered)

I built the engine-level boundaries separating input, projection, lighting, and screen transitions across Godot's rendering and scene systems. First, following the Observer Pattern boundary in the course reading, `InputController` is the single owner of raw `Input` events. Rather than a shared boolean flag where one caller can unlock another's hold, `InputController` tracks a reference count per named lock reason (`camera_yaw`, `unit_mover`, `dice_roll`, `floor_change`), clears transient hover and held axes on lock, requires a repress after release, and routes intents by `GameManager` state. `input_contract` verifies overlapping walk and camera-yaw locks as well as external transition locks.

Second, at a 45-degree orthographic pitch, Godot compresses vertical tile depth by cos(45). I centralized projection math in `IsoMetrics`, configured `CameraRig` at runtime without `@tool` so derived frustum values are never baked into scenes, and paired `screen_to_camera` with `camera_to_screen` so raycasting and unprojected overlays stay aligned. All 3D shaders stretch clip-space Y via `iso_clip()`. That exposed a rendering-pass defect: Godot runs `vertex()` during directional shadow-map generation with light matrices instead of camera matrices, stretching casters in the shadow map and detaching shadows from sprites. I required `IN_SHADOW_PASS` at every `iso_clip()` call site, enforced it via static shader scanning in `iso_mesh_contract`, and verified windowed before/after frames plus deliberate failure injection in `46bb22e2`. Headless `camera_contract` skips frame readback because `frame_post_draw` never renders without a window, and windowed `camera_contract` currently fails nine tile-pitch/riser checks because the newer twilight sky shader renders a gradient inside punched void cells rather than the flat color the probe expects.

Third, `DayNightCycle` duplicates one runtime `Environment` shared by `World` and `Combat` and updates `RenderingServer` global shader parameters (including floor-intersected fog range via `IsoMetrics.screen_to_camera`) without mutating authored resources. `TileAtlas` bakes tangent-space normals and roughness once on CPU, `ActorShadow` casts directional shadows from a `SHADOW_CASTING_SETTING_SHADOWS_ONLY` silhouette mesh through `iso_mesh.tres`, `TransitionController` owns an interruptible layer-100 input barrier across `PAUSE`, and `theme_contract` catches `detect_3d/compress_to` regressions that `project.godot` `importer_defaults` miss on pre-existing `.import` files.

My parts were `InputController`, `IsoMetrics`, `CameraRig`, the `iso_clip()` shadow-pass fix and shader audit, `DayNightCycle`, `TileAtlas` normal/roughness baking, `ActorShadow`, `TransitionController`, and their contract suites. Vijit's `GameManager` provides state, Coen wrote the initial `GridRenderer` and `TileAtlas` shell, and Macie supplied sprite and UI art. Git records Gemini CLI assistance on `InputController`, `transition_contract`, `ActorShadow`, and `TileAtlas` relief normalization; Claude assistance on the shadow-pass fix and `camera_contract`; and Codex assistance on `DayNightCycle`, `TileAtlas` surface baking, and walk-plus-yaw input tests.

Evidence

- [InputController lock ownership and suppression](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/scripts/input_controller.gd#L75-L206) and [input contract for camera lock and release](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/tests/input_contract.gd#L567-L718)
- [IsoMetrics projection and conversions](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/scripts/iso_metrics.gd#L10-L71) and [shader projection guard](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/shaders/iso_stretch.gdshaderinc#L14-L31)
- [Shadow displacement diagnosis, failure injection, and windowed result](https://github.com/TicTakKing/ECS179_Group_Project/commit/46bb22e2fb24b7cf0e9cb751fb0ceca220fa0024)
- [DayNightCycle environment and shader globals](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/scripts/day_night_cycle.gd#L39-L155) ([initial cycle commit](https://github.com/TicTakKing/ECS179_Group_Project/commit/152571dcc93254e7816c3efc9fc7806c891194a3))
- [TileAtlas surface baking](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/scripts/tile_atlas.gd#L73-L143) ([initial baking](https://github.com/TicTakKing/ECS179_Group_Project/commit/9b238ed8e47a2ac28a44c37c457e883f19039af5), [relief normalization](https://github.com/TicTakKing/ECS179_Group_Project/commit/ce11c82f341052175519d3b2c290fbea91cdf515)) and [ActorShadow silhouette casting](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/entities/actor_shadow.gd#L1-L45) ([commit](https://github.com/TicTakKing/ECS179_Group_Project/commit/16e3c552ea4d6dd146e4dab30f1d169e4706d80c))
- [Transition replacement and cleanup](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/scripts/transition_controller.gd#L121-L181), [transition contract across Pause](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/tests/transition_contract.gd#L367-L395), and [integration commit](https://github.com/TicTakKing/ECS179_Group_Project/commit/5fadad768eef0d124f1442514c02282af5799004)
- [Camera test headless vs rendered checks](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/tests/camera_contract.gd#L61-L164) and [course Observer Pattern reading](https://github.com/dr-jam/GameplayProgramming/blob/master/ObserverPattern.md)

Rubric check

- Met: deliberate Godot architecture choices (named lock refcounts, non-`@tool` runtime rig setup, explicit `IN_SHADOW_PASS` guard, `RenderingServer` globals, `SHADOWS_ONLY` proxy mesh, `CanvasLayer` 100 barrier, `importer_defaults` audit).
- Met: failure-path verification across `input_contract`, `transition_contract`, `46bb22e2`, `day_night_contract`, `tile_material_contract`, and `lighting_contract`.
- Partly met: `camera_contract.gd` skips frame readback headless and its windowed probe currently fails 9 `tile pitch` / `riser wall` checks against `dungeon_backdrop.gdshader`'s sky gradient in void holes, so scope the rendered-alignment evidence to `46bb22e2` plus the current passing contracts.

Gaps before filing

Optional if claiming current rendered 32px tile-pitch verification: update `camera_contract.gd`'s probe setup to temporarily override the backdrop gradient during void-cell measurement and re-save passing windowed frames on `origin/Logan`. Also resolve or note the three `#157` follow-ups in `SPEC.md`.

Checkoff prep

- What happens when two callers lock using the same name? The count drops one at a time, keeping the reason active until the last holder releases (`input_controller.gd#L129-L153`).
- Why pass `IN_SHADOW_PASS` at each call instead of defaulting `false`? A defaulted flag lets new shaders silently omit it and stretch casters in the shadow map (`46bb22e2`); requiring the boolean and scanning `common/shaders/` catches omissions statically.
- Why duplicate `world_environment.environment` in `DayNightCycle._ready()`? Assigning one runtime copy to both branches keeps ambient/fog in sync while leaving `game_environment.tres` intact on disk (`day_night_cycle.gd#L39-L43`).
- Why does `camera_contract.tscn` fail its windowed tile-pitch check on `28974a2` when it passed at `46bb22e2`? `camera_contract.gd#L117` expects a uniform flat color in punched `VOID` cells, whereas `dungeon_backdrop.gdshader` draws a twilight sky gradient.

#### Competency claim 3: Game Design Reasoning (Developed)

I designed the exploration flow and spatial constraints connecting the procedural dungeon to dialogue and combat. Under Salen and Zimmerman's Meaningful Play framework and the MDA model, a mechanic produces tactical meaning only if players perceive the choice, cannot bypass or softlock the core party loop accidentally, and see outcomes persist in the world.

Three design problems appeared once Alex's generated dungeons and Vijit's recruitment trees met live movement. First, a solo Hero walking straight past nearby NPCs lost regular fights tuned for a party. In `WorldEntities` and `UnitMover`, I gated exploration walking (`tutorial_movement_locked`) and withheld `EncounterGuidance` floor arrows until the player selects Estragon and recruits Rook, Mira, and Vella. To prevent a softlock if a player declines a tutorial recruit, `WorldEntities` disables the combat option on opening tutorial conversations (`allow_combat = false`) and automatically disables the gate on partial layouts lacking recruits. Second, allowing clicks on any party member let allies wander independently and plug one-tile WFC corridors. I narrowed direct movement control to Estragon so `PartyFollow` trails behind one leader, and added ally yielding in `UnitMover` so followers step into the Hero's vacated cell in single-tile hallways without ever displacing Estragon onto an unintended encounter trigger.

Third, to preserve legible consequences and steady pacing, `WorldEntities` keeps each encounter marker bound across defeat and Retry while removing it on victory, guarantees a baseline `slime_default()` first fight before drawing from Dominic's party-scaled `EncounterData` pool, and converts recruited NPCs into trailing followers while hostile NPCs launch fights with their matching character stats. Inside normal combat, `Battlefield` places `COVER_CELL` `(0, 2)` with walkable lanes on either side so Dominic's wall line-of-sight rule becomes a deliberate flanking choice rather than an empty grid. `world_entities_contract` verifies the gated tutorial, recruit/decline/hostile branches, Retry preservation, narrow-corridor yielding, and floor-trail routing around walls. The design limits are clear: we lack human playtests confirming players understand why walking stays locked during onboarding or view post-tutorial NPC hostility as a real tradeoff against recruiting.

My individual contribution was the `WorldEntities` onboarding gate and encounter lifecycle, `UnitMover`'s leader-only constraint and corridor yielding, `EncounterGuidance` floor arrows, `Battlefield.COVER_CELL` placement, and `world_entities_contract`. Vijit wrote `DialogueRunner`, `PartyManager`, and `CombatManager`. Dominic authored `PathGrid` line-of-sight rules (`#74` / PR `#122`), `EncounterData` pools (`#97` / PR `#124`), and `PartyFollow`. Alex built the WFC dungeon generator. Git records Codex assistance across guidance, yielding, tutorial lock, encounter pool wiring, and `Battlefield` cover.

Evidence

- [WorldEntities tutorial lock and availability fallback](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/levels/world_entities.gd#L80-L120) and [NPC choice outcomes, pool fights, and Retry persistence](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/levels/world_entities.gd#L445-L548)
- [UnitMover leader constraint and narrow-corridor ally yielding](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/levels/unit_mover.gd#L186-L276)
- [EncounterGuidance floor-trail routing](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/levels/encounter_guidance.gd#L221-L249) and [Battlefield.COVER_CELL](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/combat/battlefield.gd#L32-L67)
- [World contract: exploration handoff and hostile cleanup](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/tests/world_entities_contract.gd#L36-L189) and [tutorial lock plus narrow-corridor yielding checks](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/tests/world_entities_contract.gd#L229-L286)
- Commits: [exploration handoff](https://github.com/TicTakKing/ECS179_Group_Project/commit/cb2f03c3028e9eaf4552639dba97ba5d9a37e165), [tutorial lock](https://github.com/TicTakKing/ECS179_Group_Project/commit/d8d587c0ada55d734a98250512279e6f50e719a5), [leader-only control](https://github.com/TicTakKing/ECS179_Group_Project/commit/d772f812dd629fe4b3e5c49dcf0e2947021ee619), [ally yielding](https://github.com/TicTakKing/ECS179_Group_Project/commit/c0cc3035ac2b92c1f62d13af7476f48542ba4250), [encounter pool wiring](https://github.com/TicTakKing/ECS179_Group_Project/commit/734bf66f9f84f3aab085c9261aa9bdeaee8dec4c), and [combat cover placement](https://github.com/TicTakKing/ECS179_Group_Project/commit/3fd0fd8bab3810adb3c4666096938450eafdd80c)
- [Salen and Zimmerman, Rules of Play, Meaningful Play](https://sites.cc.gatech.edu/classes/AY2006/cs4455_spring/documents/sz-unit11.pdf#page=7)

Rubric check

- Met: firsthand design ownership clearly separated from Dominic's line-of-sight rules (`#122`), enemy AI profiles (`#124`), and boss/reinforcement rules (`#163`), and from Vijit's dialogue text.
- Met: grounded in MDA / Meaningful Play theory, with concrete tradeoffs and failure modes (`allow_combat = false` and `_check_tutorial_availability()`).
- Partly met: `world_entities_contract.gd` verifies recruiting Rook/Mira and fighting Vella across fixtures rather than a matched same-NPC recruit-vs-hostility comparison, and no human playtest has yet confirmed players understand the onboarding lock or see a tradeoff for hostility.

Gaps before filing

Run one quick human check (can share playtest `#80`) confirming players understand the opening checklist lock without coaching. Optionally add a matched same-NPC check in `world_entities_contract.gd` comparing recruit vs. fight from the same state.

Checkoff prep

- How do you prevent `tutorial_movement_locked` from softlocking a player? `WorldEntities._on_cell_clicked()` passes `allow_combat = false` for `TUTORIAL_ALLIES` while locked (`world_entities.gd#L454-L459`), and `_check_tutorial_availability()` disables the lock on partial/test layouts (`world_entities.gd#L112-L119`).
- Why restrict exploration control to Estragon and add ally yielding? Moving followers individually split the party and plugged 1-tile corridors; restricting selection keeps `PartyFollow` cohesive, while `_yielding_ally()` excludes `_party_leader` so allies never push Estragon onto an encounter (`unit_mover.gd#L213-L221`).
- What part of line-of-sight is Dominic's vs. yours? Dominic implemented line-of-sight blocking in `PathGrid` and `AbilityData.reaches()` (PR `#122`). My terrain contribution is placing `Battlefield.COVER_CELL` at `(0, 2)` with open flanking lanes (`battlefield.gd#L33-L64`).

#### Competency claim 4: Interaction Loops (Developed)

I built the player-facing tactical loop across each turn: previewing options, stepping, rolling, landing impacts, and updating the board for the next decision. Before commitment, `CombatView` reads `CombatManager.reachable_cells()` and renders reachable tiles, a `Pathfinder` hover route, and—when an ability is armed—only legal attack targets from `CombatManager.targets_for()` and `can_target_cell()` (including wall-cover exclusions and AoE ground targets). After a split move, `combat_state_changed` refreshes the remaining reach layer and tracks the acting fighter when they step outside the `SAFE_EDGE_PX` camera window.

Because `MoveCommand` updates authoritative `actor.cell` immediately while rules stay decoupled from visuals, `CombatAnimator` queues `fighter_moved`, `ability_rolled`, and `ability_used` events in FIFO order without mutating `actor.cell` again. For player abilities, `CombatAnimator` presents the command's actual `Roll` in `DiceOverlay` under a dedicated `dice_roll` input lock and restores focus afterward, then plays the attack animation (firing impact cues on `emit_hit` or on animation completion when no cue exists, and handling boss class-visual swaps in `Character.take_form`). An epoch counter cancels queued playback cleanly on `combat_ended`, scene exit, or `undo_move()`, snapping the sprite back to authoritative `actor.cell`.

At impact, `HitFeedback` layers three cues from the course `Juice.md` reading: a shader `hit_flash` (white on damage, green on heal), unscaled `Engine.time_scale` hitstop guarded by a generation counter and `_exit_tree()` reset, and `IsoMetrics`-projected floating numbers scaled for camera zoom. Together, the updated floor reach, remaining HP numbers, and active turn mark tell the player whether to spend remaining moves, swap targets, or retreat. `combat_view_contract`, `combat_animator_contract`, and `hit_feedback_contract` verify split moves, undo restoration, attack highlight exclusions, FIFO roll-before-impact order, overlapping hitstop, and aborted animations. This stays separate from Vijit and Dominic's `CombatManager` turn rules, dice math, and boss AI logic.

My individual contribution was `CombatView` highlights and turn framing, `CombatAnimator` queueing and `DiceOverlay` integration, `HitFeedback` layered responses, `CellStep` movement stepping, boss form-visual swapping in `Character.take_form`, and all three contract test suites. Vijit and Dominic implemented `CombatManager`, `TurnQueue`, `MoveCommand`, `AbilityCommand`, `Roll`, turn pacing (`#123`), and boss form/reinforcement rules (`#163`). Dominic also built the `DiceOverlay` widget (`ui/dice/dice_overlay.gd`), and Macie authored `CharacterVisuals` and sprite sheets. Git records Gemini CLI assistance on `HitFeedback`, Claude assistance on `CombatAnimator`, and Codex assistance on `DiceOverlay` integration, attack-target highlighting, projected combat sprites, and boss form-visual swapping.

Evidence

- [CombatView reachable/attack layers and turn tracking](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/combat/combat_view.gd#L167-L291) ([turn framing](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/combat/combat_view.gd#L361-L426)) and [attack-target highlight commit](https://github.com/TicTakKing/ECS179_Group_Project/commit/433425cca9a1c08c2102bd745d6f79ba54e75093)
- [CombatAnimator queueing and DiceOverlay orchestration](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/combat/combat_animator.gd#L124-L145) ([playback](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/combat/combat_animator.gd#L271-L479), [animator commit](https://github.com/TicTakKing/ECS179_Group_Project/commit/4036e70b77c67d4009b7c3303c48f329b4f66234), [roll-before-impact commit](https://github.com/TicTakKing/ECS179_Group_Project/commit/9ab791bf36784b23f50287cb0ed0bdfed83c436e))
- [HitFeedback flash, time, and number output](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/combat/hit_feedback.gd#L66-L165) ([commit](https://github.com/TicTakKing/ECS179_Group_Project/commit/2c1c7782656852afa6340d67a1cae51065892f15))
- [CellStep](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/scripts/cell_step.gd#L1-L43) and [Character.take_form visual swap](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/entities/character.gd#L169-L219) ([commit](https://github.com/TicTakKing/ECS179_Group_Project/commit/9cc5359f043fce4c276b81a726bd386598268e8d))
- Contracts: [combat_view_contract.gd](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/tests/combat_view_contract.gd#L195-L237) ([undo/AI checks](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/tests/combat_view_contract.gd#L374-L459)), [combat_animator_contract.gd](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/tests/combat_animator_contract.gd#L430-L525), and [hit_feedback_contract.gd](https://github.com/TicTakKing/ECS179_Group_Project/blob/28974a272a09784c276b81a726bd386598268e8d/group-project/common/tests/hit_feedback_contract.gd#L242-L360)
- [Course Juice reading](https://github.com/dr-jam/GameplayProgramming/blob/master/Juice.md)

Rubric check

- Met: complete repeated player-action and game-response presentation loop.
- Met: verified split moves, undo recovery, wall-cover attack highlights, roll-before-impact focus/pause handling, overlapping hitstop cleanup, and queue aborts.
- Met: clean ownership split between presentation and `CombatManager` rules/AI.
- Outside this claim: Mastery calls for boss interaction design; Dominic owns boss AI/rules (`#163`) while Logan added only the `form_visual` swap hook (`9cc5359f`).

Gaps before filing

No missing implementation for Developed. Record one short gameplay capture showing a split move, armed attack highlight, `DiceOverlay` roll, `HitFeedback`, updated remaining reach, and AI turn camera handoff on `origin/Logan`.

Checkoff prep

- Why does `CombatAnimator._play_move()` tween `position` instead of calling `CellStep.start()`? `MoveCommand` already wrote authoritative `actor.cell = path[-1]` before emitting `fighter_moved`; `CombatAnimator` tweens `position` only and reconciles back to `actor.cell` if `undo_move()` changes it (`combat_animator.gd#L362-L410`).
- How does `CombatAnimator` keep `DiceOverlay` ahead of damage without trapping input? `_on_ability_rolled` enqueues a `roll` item ahead of `ability_used`, `_play_roll()` locks `dice_roll`, releases/hides during `PAUSE`, and restores focus on completion (`combat_animator.gd#L124-L129`, `#L297-L345`).
- What keeps overlapping hits from leaving `Engine.time_scale` below `1.0`? `HitFeedback.trigger_hitstop()` guards restoration with `_hitstop_gen` and `_exit_tree()` resets `Engine.time_scale = 1.0` (`hit_feedback.gd#L58-L103`).
- Why does `CombatView._refresh_attack_layer()` call `CombatManager.targets_for()`? So floor highlights never disagree with `AbilityCommand` wall-cover exclusions (`combat_view.gd#L203-L224`).

#### Evidence overlap and access

Interaction Design owns `AbilityButton`, `CombatHud`, `GameTooltip`, `AbilityBar`, `ExplorationHudLayout`, `EncounterGuidance` checklist UI (`#L42-L98`), and `#80` playtests. Engine Usage owns `InputController`, `IsoMetrics` + `iso_stretch`, `DayNightCycle`, `TileAtlas` baking, `ActorShadow`, `TransitionController`, and `theme_contract.gd` import checks. Game Design Reasoning owns `WorldEntities`, `UnitMover` leader/yielding constraints, `EncounterGuidance` floor-trail routing (`#L221-L249`), and `Battlefield.COVER_CELL`. Interaction Loops owns `CombatView`, `CombatAnimator`, `HitFeedback`, `CellStep`, and `Character.take_form`. None reuse evidence from the 10 already-filed claims (Exercise 2, Exercise 3, `graphics_v3`, `project-lovelace`, `hydro sim`); Interaction Design upgrades Exercise 3 (Developed) using an unrelated Godot 4 project.

Code evidence is pinned to `28974a2` on `origin/Logan` (PR `#150`, not yet merged to `dev` at `845fa30` or `main` at `a1f66d7`; commits `cb2f03c3`, `2c1c7782`, `6a7200f7`, `e51c806b`, `6d0ce576`, `5fadad76`, `46bb22e2`, `550db116`, `4036e70b`, and `c0cc3035` are also on `origin/dev`). The repository is currently private, so make it public or grant grader access before filing. The syllabus recommends one claim from each major domain plus one specialization; this set covers three domains with two UX claims, so confirm the mix with the instructor.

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
