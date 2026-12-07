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
      UM["UnitMover<br/>Estragon’s exploration walks after hero selection"]
      PFW["PartyFollow<br/>followers trail Hero"]
      WE["WorldEntities<br/>spawn placement, dialogue and line-of-sight encounters"]
      GUIDE["EncounterGuidance<br/>tutorial checklist, first-fight arrows and floor-exit marker"]
      DL["DungeonLoader / WFCProcessor<br/>generates floors and spaces optional recruits by walking distance"]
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
      HUD["CombatHud<br/>turn order, abilities, hover and dev-key autoplay"]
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
  WE -->|"updates tutorial, first-fight trail and floor-exit guidance"| GUIDE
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
  WE -->|"find_group() on a hero step"| AGGRO["AggroQuery"]
  WE -->|"start_boss_encounter()"| GM["GameManager"]
  WE -->|"encounter_started"| EB["EventBus"]
  CUR -->|"EventBus.cell_hovered(cell, info)"| HUD
  CUR -->|"EventBus.cell_hovered(cell, info)"| CV["CombatView"]
  HUD -->|"move_current(cell)<br/>use_ability(ability, target) / use_ability_at(ability, cell)"| CM["CombatManager"]
  IN -->|"party_autoplay_toggle_requested"| HUD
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
  common/scripts/             InputController, DialogueRunner, TransitionController, IsoMetrics, PathGrid, AggroQuery, Roll, ShaderLighting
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
  dialogue/*.json             conversation trees for Rook, Mira and Vella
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
> commit/date below in the same commit. Last checked against `7f44198` and the changes in this commit on 2026-12-06.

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

## External music

One track per game state in [`group-project/audio/music/`](group-project/audio/music/),
cut into seamless loops and levelled to the same loudness. Which section of which song each
file is, and every license, is in
[`audio/music/CREDITS.md`](group-project/audio/music/CREDITS.md).

- Music by AdhesiveWombat (<https://soundcloud.com/adhesivewombat>): title screen ("Just a
  Bit of Skyrim") and victory ("Kelp"). Free for non-commercial games with credit.
- "Dark 8bit song" (exploration) by sauer2, CC0
  (<https://opengameart.org/content/dark-8bit-song>).
- "Mercury" (fights) and "BossMain" (boss) by SketchyLogic, from *NES Shooter Music*, CC0
  (<https://opengameart.org/content/nes-shooter-music-5-tracks-3-jingles>).
- "Game Over - Diamond Dust" by NBJDLukasAbsolute, CC0
  (<https://opengameart.org/content/game-over-diamond-dust>).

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
  and connects world clicks and movement to dialogue and combat. Selecting Estragon unlocks
  tutorial movement. Players can talk to or recruit allies at their own pace.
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

#### Competency claim 1: Interaction Design (Mastered)


I designed the Combat HUD (using Macie's blueprint and artwork). In play, it became apparent that it was really difficult to distinguish between enemies and friends. It was also difficult to visualize the range that you could move within, as well as what combatants were within range of your selected attack. My solution to both issues discovered through playtesting was to selectively illuminate valid squares, in different shades. Now movement illuminates blue, and attackable illuminates orange. This is a perfect example of Nielsen's visibility of system status. 

Tooltips were another design decision worth talking about. Presenting information in tooltips was chosen instead of having it part of the UI. This decision was made so that the UI remained cleaner, while still offering up all necessary information.

The tutorial is also in engine, which keeps it seamless, this is better that a tutorial that just reads like documetation. The player originally was allowed to move from the start, but has since been restricted to completing the full intro tutorial before they can even move a step, which makes for a better gameplay experience.





##### Evidence:

Telling friends from enemies, the first thing play turned up:

- [`27f4268`](https://github.com/TicTakKing/ECS179_Group_Project/commit/27f4268) makes combat targets and fighter sides readable
- [`32d1dc0`](https://github.com/TicTakKing/ECS179_Group_Project/commit/32d1dc0) marks Estragon as the player on the battlefield, since every ally read alike

Illuminating the valid squares, in two shades:

- [`f8da056`](https://github.com/TicTakKing/ECS179_Group_Project/commit/f8da056) tints the cells the active fighter can reach, the path a hover would walk, and the hovered cell itself, as named layers in one mesh
- [`433425c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/433425c) highlights legal attack targets when an ability is armed, read from the same checks that accept the command

Tooltips instead of a busier panel:

- [`550db11`](https://github.com/TicTakKing/ECS179_Group_Project/commit/550db11) adds the combat HUD tooltips
- [`4ece7c8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4ece7c8) wraps long refusal text and verifies the live ability tooltips
- [`6a7200f`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6a7200f) moves the HUD onto `CombatManager`'s own APIs, so the panel never keeps a second copy of a rule

The tutorial in engine, and the movement restriction:

- [`d8d587c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/d8d587c) holds walking until the opening recruitment is done
- [`0686fac`](https://github.com/TicTakKing/ECS179_Group_Project/commit/0686fac) reveals the route only after Estragon is selected and the party recruited
- [`5cbb7fc`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5cbb7fc) checks off each tutorial action with the existing UI icons as the player does it
- [`0bbc0ab`](https://github.com/TicTakKing/ECS179_Group_Project/commit/0bbc0ab) sizes the panel to its wrapped text after a launch showed it stretching off screen

#### Competency claim 2: Engine Usage (Developed)
Input needs to be distributed between a number of different readers, with a number of different contexts to be managed. instead of having every component that reads input track whether or not it should be active, while contending over locks on the different sources; a single InputContrller was used to broker signals. It takes the form of a pub sub architecture, where readers only get an input signal if it lies within their specific context. This allows all contextual switches to be centralized and avoids fighting over locks.


I pushed hard for us to go with a 3d world with 2d assets. The original game was going to be a 2d dungeon crawler, but running a 3d world with 2d assets allowed us to take advantage of the engine's graphical capabilities that aren't possible in 2d. things like shadows, normals, and relighting

There was a lot of debate over billboards vs sprite3d, both seemed like viable ways to represent a 2d asset in 3d space. The original character art was added using billboards, but we had to switch to Sprite3D in order to make use of animation trees. The result is significantly better because of the animation support.

##### Evidence

One broker for input, rather than every reader deciding for itself:

- [`61c4522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/61c4522) makes `InputController` the only thing that reads `Input`, publishes intent rather than actions, follows `GameManager` for context, and counts lock reasons so two holders of the same name cannot unlock each other
- [`e51c806`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e51c806) routes the gamepad cell cursor and menu intent through the same broker

A 3D world drawn with 2D art, for the lighting it buys:

- [`291cf2e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/291cf2e) adds shaped lighting, normals derived for the sprites, and raymarched torches
- [`46bb22e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/46bb22e) fixes the shadow pass, where Godot runs `vertex()` with light matrices instead of camera matrices and detached every sprite's shadow from its feet

Representing a 2D asset in 3D space:

- [`41c177c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/41c177c) carries a frame's sheet region to the shader as a uniform, because binding an `AtlasTexture` to a `sampler2D` silently binds the whole sheet
- [`d7f82a7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/d7f82a7) treats a padded sheet as the character inside it, so feet land on the cell
- [`5ed7306`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5ed7306) draws combat characters as projected 2D sprites instead of camera-facing billboards
- [`7bc0e95`](https://github.com/TicTakKing/ECS179_Group_Project/commit/7bc0e95) clips those sprites behind foreground walls

#### Competency claim 3: Game Design Reasoning (Mastered)
Balancing games is hard. This game is a turn based dungeon crawler with a recruitment mechaninc. We wanted to invenctivize player to explore the dungeon before fighting the boss, but we didn't want to burden them with the need to recruit every single potential party member in order to do so. A team member ran simulations of combat between Estragon and the Boss, and confirmed that Estragon loses every time alone, and wins every time with all party members, which means that players can choose to risk fighting the boss anywhere between those two points, but aren't guaranteed a win unless they recruit every potential party member, and then play well (at least as well as our test bench combat ai).



##### Evidence

Making the choice reachable at all, which it was not before:

- [`cb2f03c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/cb2f03c) spawns the NPCs on the map and starts conversations from exploration clicks. Until this, a normal run could not begin a conversation, so nobody ever met the decision
- [`a5932ac`](https://github.com/TicTakKing/ECS179_Group_Project/commit/a5932ac) has the early adventurers suggest recruiting the others
- [`242a4be`](https://github.com/TicTakKing/ECS179_Group_Project/commit/242a4be) puts the recruitment prompt in the opening objective and fades the guidance arrows by distance

How much the game insists:

- [`d8d587c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/d8d587c) gates walking on the opening recruitment, and keeps a declined recruit on the map to talk to again
- [`0686fac`](https://github.com/TicTakKing/ECS179_Group_Project/commit/0686fac) withholds the route to the first fight until the party is assembled

What the choice costs, measured by Dominic:

- [#50](https://github.com/TicTakKing/ECS179_Group_Project/issues/50) records 20 simulated boss fights each way: a lone Estragon lost all 20, the full party won all 20
- [#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163) is the boss calling whoever you left behind, or five backups if you recruited everyone

#### Competency claim 4: Interaction Loops (Developed)
Combat is turn by turn based, based on the initiative level of the character. It cycles between each, and allows you to spend a pool of points taking actions, either moving, attacking, or taking potions. It continue until all of the characters on one side are eliminated, either the enemies, resulting in a win condition, or Estragon and Allies, the loss condition. The game has a number of overlays that show the player what tiles are eligible to move to, as well as whats eligible for attacks. As characters are eliminated the turns get tighter, until you're only playing with a couple characters and turns go by quickly. Movement range shrinks as points are spent, and eligible targets change as they go out of range.

The initiative order, the action and movement pools, potions, and the win and loss
conditions are Vijit's `CombatManager`. What follows is the cycle built on top of it: what
the player is shown, when it updates, and what the game does back.

Showing which tiles are eligible:

- [`f8da056`](https://github.com/TicTakKing/ECS179_Group_Project/commit/f8da056) draws the reachable cells, the route a hover would walk, and the hovered cell itself, as named layers merged into one mesh
- [`433425c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/433425c) replaces the walk preview with legal attack targets once an ability is armed, read from the same check that accepts the command

The ranges changing as the turn is spent:

- [`f8da056`](https://github.com/TicTakKing/ECS179_Group_Project/commit/f8da056) re-queries the reach after every step, so the shrinking pool is on the board before the next decision. The contract pins it: 59 cells, 37 after one step, 59 again after an undo
- [`dd92f7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/dd92f7c) keeps those layers in step with the fight's own state through a pause and back
- [`6108918`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6108918) ends the turn once the last movement point is spent

Whose turn it is, as the roster thins:

- [`4cbb4f2`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4cbb4f2) gives the turn order bar Macie's markers
- [`6a7200f`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6a7200f) moves the bar and the ability bar onto `CombatManager`'s own APIs, so neither keeps a second copy of the turn order or of what a fighter can still afford
- [`6d0ce57`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6d0ce57) wraps the ability bar so a third ability does not push the panel off screen

Taking an action, and the response:

- [`9ab791b`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9ab791b) shows the actual roll before the hit lands
- [`2c1c778`](https://github.com/TicTakKing/ECS179_Group_Project/commit/2c1c778) adds the hit flash, hitstop and floating numbers
- [`8868c91`](https://github.com/TicTakKing/ECS179_Group_Project/commit/8868c91) scales those numbers and their float distance with camera zoom
- [`4036e70`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4036e70) queues the walk and the swing so a move and an attack in one resolution stop drawing on top of each other
- [`4b5b3d6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4b5b3d6) stops a potion picking an attack animation, which had the hero turn and swing at the ally being healed
- [`71625c1`](https://github.com/TicTakKing/ECS179_Group_Project/commit/71625c1) recovers from a stalled attack animation so one bad frame cannot block every later turn

## Coen King

**GitHub:** `TicTakKing`

### Main Role
### Sub-Role
### Contributions outside of roles.
### Joint contributions.

## Vijit Dua

**GitHub:** `vijitdua`

### Main Role

Game logic. I built the game's spine and its combat rules: the `GameManager` state machine
with one table of allowed transitions, the `EventBus` signal hub, `PartyManager`, the
`CombatManager` turn loop, `TurnQueue`, and the command objects every action goes through
([#18](https://github.com/TicTakKing/ECS179_Group_Project/pull/18), [#30](https://github.com/TicTakKing/ECS179_Group_Project/pull/30)). Combat follows the rules the team agreed on
in our 11/10 meeting. Turn order is decided by a dice roll plus each fighter's dexterity. On
your turn you get one attack, one extra quick move like drinking a potion, and a set number
of steps you can take before and after attacking.

### Sub-Role

Audio. `AudioManager` plays one track per game state with crossfades, ducks under pause and
dialogue, and gives boss fights their own track. I picked and cut the music
([#210](https://github.com/TicTakKing/ECS179_Group_Project/pull/210), [#211](https://github.com/TicTakKing/ECS179_Group_Project/pull/211)); sources and licenses are in
[`audio/music/CREDITS.md`](group-project/audio/music/CREDITS.md).

### Contributions outside of roles.

- Menus: the pause screen's party panel and the game over / victory screens, built from
  Macie's UI sheets ([#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33)).
- The dialogue box and the dialogue system behind it: a queue of lines, with one JSON file per
  NPC in [`dialogue/`](group-project/dialogue/) ([#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33)).
- One definition file per character in
  [`entities/characters/`](group-project/entities/characters/) (name, portrait, class).
- The queries the combat HUD reads: `turn_order()`, `turn_status()`, `reachable_cells()`,
  `targets_for()`, `why_not()`.

### Joint contributions.

- Merged Dominic's stat presets and dice ([#20](https://github.com/TicTakKing/ECS179_Group_Project/pull/20)) into my combat rules, keeping
  his data model and my turn rules ([`1bb7973`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1bb7973)).
- Reviewed Coen's grid ([#32](https://github.com/TicTakKing/ECS179_Group_Project/pull/32)), added the fix it needed, and merged it.
- Logan's combat HUD drives turns through my `CombatManager` calls.

### Competency Claims

#### Interaction Loops: Developed

##### Implementation
I built the combat turn loop the player repeats every fight: pick a move or an ability, the
game accepts or refuses it, the board and HUD update, and you decide again until you end your
turn. Then the next fighter goes, and the fight ends in a win, or a loss you can retry.

- [`93ecc51`](https://github.com/TicTakKing/ECS179_Group_Project/commit/93ecc51): one action, one bonus action and a split movement budget
  per turn. A move or ability that isn't allowed is refused and spends nothing. Also fixes
  pause mid-fight (it used to end the fight and soft-lock) and retry (it used to fight a
  default slime instead of the same enemies).
- [`1c18d21`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1c18d21): `why_not(ability)` says why an ability can't be used right
  now ("No action left", "No target in range"), `turn_status()` marks who has acted this
  round, and `combat_state_changed` tells the HUD to redraw after every action.
- [`130a1e0`](https://github.com/TicTakKing/ECS179_Group_Project/commit/130a1e0): the player can't walk through or stop on another fighter,
  the same rule the enemy AI follows.
- [`combat_manager.gd`](group-project/combat/combat_manager.gd): `move_current`, `use_ability`,
  `end_turn` and the queries above.

##### Reasoning
The Combat Rules say a failed condition must not use up the action. That makes trying free,
so the loop has to tell you why something didn't work, or the player just clicks again.
`why_not()` is the answer to that, and the HUD tooltips show it in red. Splitting movement
around the action (move, attack, move) gives each turn more than one decision. The retry loop
puts you back in the same fight with the party as it was when the fight began, so losing
costs a minute instead of the whole run.

##### Demonstration
1. Start a run and walk onto a "Fight" cell.
2. Hover Sword while the enemy is out of reach: it's greyed out and the tooltip says why.
   Move next to the enemy, attack, then use the rest of your movement.
3. Press Esc mid-fight, wait, press Esc again: the fight resumes where it stopped.
4. Lose a fight (F8 hands your turns to the AI) and press Retry: same enemies, HP restored.

##### Results
`test_flow` covers the loop: refused actions spend nothing, move-attack-move, pausing mid-fight,
retrying the same fight, and the HUD queries
([`_test_player_turn_api`](group-project/tests/test_flow_runner.gd)). Logan's combat HUD
drives every player turn through these three calls and nothing else. The weakness: I built
`undo_move()` too, but the HUD doesn't have an undo button yet.

##### Assistance
I designed the turn loop from the team's Combat Rules and chose the rules for refusing actions
and retrying. Claude Code wrote much of the code and tests from my direction. I reviewed it,
ran the tests and played the fights.

---

#### Code Standards and Review: Developed

##### Implementation
I review teammates' pull requests against the rules we agreed on and run the test suites
before approving. When a fix is small I push it to their branch myself instead of blocking
them.

- [#20 review](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#pullrequestreview-6013400779) of Dominic's stat presets and AI: I
  ran all three suites, then requested two changes and logged three follow-ups.
  - [Turn order ties](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#discussion_r4659064699): tied fighters could swap order
    between fights because Godot's `sort_custom` isn't stable.
  - [Heal log](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#discussion_r4659064704): it reported the dice roll, not the HP
    actually healed once healing caps at max HP.
  - [AI scoring](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#discussion_r4659064707): the AI should score attacks through the
    real dice and armor numbers, or it misjudges knockouts.
- [`e9702db`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e9702db): my fix for the first two, pushed to his branch.
- [#32](https://github.com/TicTakKing/ECS179_Group_Project/pull/32), Coen's grid: I found that a player move could still pass through or
  stop on an enemy, fixed it with a test in [`130a1e0`](https://github.com/TicTakKing/ECS179_Group_Project/commit/130a1e0), and merged.

##### Reasoning
I split each review into blocking and non-blocking, so a teammate knows what has to change
now and what can wait for the next PR. Every finding names the file and line, the failure
case, and a fix. I only approve after running the tests, so the review checks behavior and not
just how the code reads.

##### Demonstration
Open the #20 review and the three inline comments linked above, then
[`e9702db`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e9702db) for the fixes. For #32, open [`130a1e0`](https://github.com/TicTakKing/ECS179_Group_Project/commit/130a1e0)
and run `test_flow`: `_test_moves_blocked_by_fighters` covers the case I found.

##### Results
The AI-scoring follow-up landed in Dominic's [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48), and he credits my review in
his section below. Tie-breaking by spawn order made turn order the same in every fight with
tied initiative, and the tests in `test_flow` and `test_rules` pass with both fixes.

##### Assistance
For #20 I chose what to flag and what to fix; Claude Code helped me read the diff, run the
suites and draft the wording, and I checked each finding against the code before posting. For
#32, Claude Code did the review pass and wrote the fix and its test at my request; I decided to
add the fix to Coen's branch and merge it.

---

#### Versioning and Team Development: Developed

##### Implementation
- [`1bb7973`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1bb7973): `dev` had taken Dominic's data model (stat presets,
  `AbilityData` with dice, armor) while my branch had the turn rules built on the old model.
  Merging touched 419 files. I kept his data model and rebuilt my turn rules on it instead of
  keeping two models, ported the tests to his presets, and only merged once all four suites
  and the contract scenes passed.
- [#32](https://github.com/TicTakKing/ECS179_Group_Project/pull/32): I reviewed Coen's branch in a separate git worktree so my own unfinished
  work stayed untouched, pushed my fix to his branch, merged, and removed the worktree.
- [#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33): after review I squashed the follow-up commits into one and pushed with
  `--force-with-lease`, so the PR read as one change and I couldn't overwrite anyone else's
  pushes.
- One branch and one PR per feature: [#18](https://github.com/TicTakKing/ECS179_Group_Project/pull/18), [#30](https://github.com/TicTakKing/ECS179_Group_Project/pull/30),
  [#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33), [#210](https://github.com/TicTakKing/ECS179_Group_Project/pull/210), [#211](https://github.com/TicTakKing/ECS179_Group_Project/pull/211).

##### Reasoning
Two people built two models of the same rules in parallel. Merging by taking one side's lines
would have left two `AbilityData` shapes in the game. Choosing one model, then porting the
other branch onto it, kept a single source of truth, and the test suites told me when the port
was done. Godot rewrites `project.godot` and `.import` files on save, so I restore those
instead of committing editor noise that would conflict with everyone else.

##### Demonstration
Open [`1bb7973`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1bb7973): its message lists what came from each side. Then compare
`group-project/common/scripts/ability_data.gd` before and after the merge.

##### Results
After the merge, presets, dice and armor ([#20](https://github.com/TicTakKing/ECS179_Group_Project/pull/20)) and initiative, action economy
and menus ([#30](https://github.com/TicTakKing/ECS179_Group_Project/pull/30)) work together, with the tests ported and passing. Later work
built on the merged model without reworking it: Dominic's AI in [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48) and the
HUD and grid on top of `CombatManager`.

##### Assistance
I decided how to resolve the #30 merge and which model to keep, and how each PR should land.
Claude Code ran most of the git commands (the worktree for #32, the squash and force push for
#33) and did much of the porting at my direction. The suites were run before every merge.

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
     a personal address locally), vijitdua, Dominic (authoring as "Dominic A";
     DommyMM is the account the Kanban board uses),
     alxmiller0145 and mogarducdavis. The last two were the ones in doubt and are no
     longer: Alex has 14 commits on origin/Alex going back to 2026-10-26, Macie 10 on
     origin/Macie.
     `Coco` is not a seventh person. origin/Coco points at 0a3b5b3, a merge commit of
     Coen's that dev already contains, and carries nothing of its own --
     `git log origin/dev..origin/Coco` is empty. The GridRenderer that the team's notes
     attribute to "Coco" was committed by Coen King in 9d81099.
     The raw claim template is saved in `readme.md.template`. -->
