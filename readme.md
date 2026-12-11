# Dungeon à Gogo #

<!-- SCAFFOLD. Adopted from the course template:
     https://github.com/dr-jam/GameplayProgramming/blob/master/ProjectTemplate-README.md
     The two worked example claims are not copied here; read them at that link.
     Everything in bold or in a comment is a prompt to be replaced, not content. -->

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
      WGO["GridOverlay<br/>F9 debug aggro and join range overlay"]
      DOORS["Doorways<br/>extruded pixel-art leaves beside walkable openings"]
      CR1["CameraRig<br/>45° ortho + zoom + yaw + bounds"]
      CU1["CellCursor<br/>gated on EXPLORATION"]
      UM["UnitMover<br/>bounded exploration walks after hero selection"]
      PFW["PartyFollow<br/>followers trail Hero, close up via close_up_cells() for in-place fights, and reset after combat"]
      WE["WorldEntities<br/>spawn placement, dialogue, line-of-sight encounters, alert marks and round joiners"]
      GUIDE["EncounterGuidance<br/>tutorial checklist, first-fight arrows and floor-exit marker"]
      DL["DungeonLoader / WFCProcessor<br/>generates floors and spaces optional recruits by walking distance"]
      CHS["Characters<br/>wall-clipped projected art with directional cast shadows"]
      WL["WorldLighting/SunLight<br/>single-split shadows"]
    end

    subgraph fight["Combat: combat/combat.tscn"]
      CM["CombatManager<br/>turns, budgets, round_started / join(), animation pacing, win/lose"]
      TQ["TurnQueue"]
      CQ["CommandQueue<br/>Move / Ability / Wait"]
      AIP["AIPort → ai_controller"]
      BF["Battlefield<br/>builds the arena grid and its wall cover"]
      CR2["CameraRig<br/>zoom + yaw + follow + bounds"]
      CV["CombatView<br/>frames fights and attaches highlights to the active grid"]
      CGR["GridRenderer<br/>battlefield tiles, torches, and a DungeonBackdrop child for sky past the board edge"]
      GO["GridOverlay"]
      CU2["CellCursor<br/>gated on COMBAT"]
      HF["HitFeedback<br/>flash, hitstop, strike shake, stronger defeat feedback, floating numbers"]
      CA["CombatAnimator<br/>queues fighter movement and attacks"]
      CVS["CharacterVisuals<br/>projected artwork lit by the same sun and torches as exploration, directional cast shadows, replaced at boss phases"]
      DICE["DiceLayer / DiceOverlay<br/>shows the player roll and explains its total before impact"]
      CL["CombatLighting/SunLight<br/>single-split shadows"]
    end

    subgraph hudlayer["UI: CanvasLayer"]
      HUD["CombatHud<br/>turn order, abilities, targeting and turn-end notices, dev-key autoplay"]
      PH["PartyHud<br/>out-of-combat party list"]
      MEN["Menus<br/>main menu (with animated sky) / pause / game over / victory"]
      STATS["PauseMenu / PartyPanel<br/>live stats and selectable roster"]
      DB["DialogueBox"]
    end

    TR["Transition<br/>fade + dungeon wipe (layer 100)"]
  end

  GM -->|"state_changed"| MAIN
  MAIN -->|"shown in exploration and in-dungeon combat"| world
  MAIN -->|"shown in COMBAT"| fight
  MAIN -->|"binds cursor, mover, follow, rig, and menus"| IN
  MAIN -->|"follows Hero and refreshes bounds on world grid_ready"| CR1
  MAIN -->|"prepare_world_camera() before an in-dungeon fight"| CV
  UM -->|"move_started / step_taken / move_finished / ally_yielded"| PFW
  CV -->|"binds combat cursor and rig"| IN
  EB -.->|"every system subscribes; nobody reaches across the tree"| scene
  EB -->|"transition_requested"| TR
  EB -->|"grid_ready / dialogue_finished / combat_ended"| WE
  TC -->|"installs fixed world door meshes with the grid"| DOORS
  WE -->|"places recruits and markers, swaps bodies during combat"| CHS
  WE -->|"shows aggro_range and join_range in EXPLORATION"| WGO
  MAIN -->|"begin_in_place_combat() and end_in_place_combat()"| WE
  CM -->|"round_started"| MAIN
  MAIN -->|"pull_round_joiners() on round 2+"| WE
  MAIN -->|"join() mid-fight hostiles"| CM
  WE -->|"updates tutorial, first-fight trail and floor-exit guidance"| GUIDE
  WE -->|"Hero steps onto the marked floor exit"| DL
  CM -->|"waits until the animation queue drains"| CA
  CA -->|"plays and faces fighter animations"| CVS
  HF -->|"strike shake during in-place combat"| CR1
  HF -->|"strike shake during arena combat"| CR2
  CA -->|"presents ability_rolled before attack impact"| DICE
  CM -->|"manual_turn_exhausted after command animation"| HUD
  DL -->|"load_dungeon(data) after validation"| GM
  DL -->|"generation_finished after the floor is installed"| MEN
  IN -->|"confirm_pressed on the title screen"| MEN
  IN -->|"aggro_overlay_toggle_requested"| WE
  IN -->|"day_night_preview_requested"| DNC
  DNC -->|"updates sun angle and ambient light"| WL
  DNC -->|"updates arena light, disabled for in-dungeon combat"| CL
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
  IN -->|"aggro_overlay_toggle_requested"| WE
  WE -->|"shows aggro_range and join_range in EXPLORATION"| WGO["World GridOverlay"]
  WE -->|"find_group() / find_joiners() for aggro and round joiners"| AGGRO["AggroQuery"]
  WE -->|"close_up_cells() before in-place combat"| PFW2["PartyFollow"]
  WE -->|"start_boss_encounter(payload)"| GM["GameManager"]
  WE -->|"encounter_started with party, enemy and blocker cells"| EB["EventBus"]
  CUR -->|"EventBus.cell_hovered(cell, info)"| HUD
  CUR -->|"EventBus.cell_hovered(cell, info)"| CV["CombatView"]
  HUD -->|"move_current(cell)<br/>use_ability(ability, target) / use_ability_at(ability, cell)"| CM["CombatManager"]
  IN -->|"party_autoplay_toggle_requested"| HUD
  HUD -->|"request_party_autoplay()"| CM
  CM --> CQ["CommandQueue<br/>MoveCommand / AbilityCommand"]
  CQ -->|"find_path over the active grid, with fighter and blocker cells"| PF["Pathfinder"]
  CQ -->|"sets cell"| CH["Character<br/>places via IsoMetrics"]
  CH -->|"hp_changed (direct changes)"| HF["HitFeedback<br/>flash, hitstop, strike shake, numbers"]
  CQ -->|"fighter_moved(path)<br/>ability_rolled / ability_resolving<br/>ability_used / ability_area_used / ability_resolved"| EB
  CA -->|"emits on target at impact"| HIT["Character.ability_impact_presented"]
  HIT --> HF
  HIT --> CVS
  EB --> CA["CombatAnimator<br/>step tweens, attack anims"]
  CA -->|"play(walk / attack / idle), face()"| CVS["CharacterVisuals"]
  CM -->|"turn_started<br/>combat_state_changed<br/>fighters_joined"| EB
  CM -->|"manual_turn_exhausted"| HUD
  CM -->|"round_started"| MAIN["Main"]
  MAIN -->|"pull_round_joiners()"| WE
  MAIN -->|"join()"| CM
  EB --> HUD
  EB --> CV
  HUD -->|"ability_armed_changed"| CV
  CV -->|"movement reach, legal attack targets, hover, turn mark"| GO["GridOverlay"]
  CV -->|"follow, teleport snap, zoom-to-fit"| CR2["World or arena CameraRig"]
  HF -->|"brief camera offset at a damaging ability impact, stronger on defeat"| CR2
  AIP["AIPort<br/>enemy turns"] --> CQ
```

## Where things live

```
group-project/
  common/scripts/autoloads/   the five globals above
  common/scripts/             InputController, DialogueRunner, TransitionController, IsoMetrics, PathGrid, AggroQuery, EncounterData, Roll, ShaderLighting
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
> commit/date below in the same commit. Last checked against `b9eb89b` and the changes in this commit on 2026-12-07.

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

## External sound effects

One short WAV per sound in [`group-project/audio/sfx/`](group-project/audio/sfx/). Which
event plays each one, and which file in which pack it came from, is in
[`audio/sfx/CREDITS.md`](group-project/audio/sfx/CREDITS.md). Every pack is CC0:

- "RPG Sound Pack" by artisticdude (<https://opengameart.org/content/rpg-sound-pack>)
- "80 CC0 RPG SFX" by rubberduck (<https://opengameart.org/content/80-cc0-rpg-sfx>)
- "50 RPG sound effects" by Kenney (<https://opengameart.org/content/50-rpg-sound-effects>)
- "Casino Audio" by Kenney (<https://kenney.nl/assets/casino-audio>)
- "Battle Sound Effects" by ogrebane, used under its CC0 option
  (<https://opengameart.org/content/battle-sound-effects>)
- "Fantasy Sound Effects (Tinysized SFX)" by Vehicle
  (<https://opengameart.org/content/fantasy-sound-effects-tinysized-sfx>)
- "Magic Spell SFX" by JaggedStone (<https://opengameart.org/content/magic-spell-sfx>)
- "Ice spells" by bart (<https://opengameart.org/content/ice-spells>)
- The level-up fanfare, from "The Essential Retro Video Game Sound Effects Collection [512
  sounds]" by Juhani Junkala (<https://opengameart.org/content/512-sound-effects-8-bit-style>)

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
- The combat HUD explains unavailable actions, hides the unit and turn-order panels while
  aiming, and confirms when the player spends the last of their movement and actions. The
  first dice roll explains the total. [Playtest follow-up](https://github.com/TicTakKing/ECS179_Group_Project/issues/213)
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
  mouse, keyboard, and gamepad intents, named locks, dev-key signals (`F6`-`F9`), and d-pad
  cell cursor stepping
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
  hit flash, unscaled hitstop and strike shake, and `IsoMetrics`-projected floating damage/heal numbers.
  A defeat adds a longer red flash on the defeated fighter and a stronger shake.
  The shake restores the active camera's starting offset after the strike and when combat pauses or ends.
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
  Line-of-sight encounters close trailing allies up via `PartyFollow.close_up_cells()`, run
  on the dungeon grid with its camera and lights, flash `"!"` alert marks over pulled or
  round-2+ joining enemies (`CombatManager.round_started` / `join()`), and expose an `F9`
  aggro/join range overlay on `World/GridOverlay`. On victory the party regroups at the
  hero’s last combat cell.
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

#### Competency claim 1: Interaction Design (Mastery)

I built the Combat HUD from Macie's blueprint and artwork. Blue cells show where the active fighter can move. Orange marks legal targets for the armed ability. Vijit's combat rules supply the information the HUD displays.

The ability buttons show a name and use pips. Costs, range, and refusal text live in
tooltips composed from the current actor and ability. That keeps long text out of the
640x480 bar. Coen later extended the pip calculation for learned abilities.
[Ability button](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/ui/hud/ability_button.gd#L50-L78).

I also added an in-engine checklist and sized it to its wrapped text after a launch showed the panel stretching off screen.

A Web playtest exposed two problems. A player could not tell the sides apart when fighters
shared sprites, and a click on a visible enemy could return "Invalid target." I added
side cues to the board and turn order, changed armed clicks to pick the visible fighter,
and displayed more specific refusals. These are examples of Nielsen's visibility of system
status and error recovery. The issue reports and revision are recorded. A follow-up
observation from someone unfamiliar with the game would show whether the changes worked
without prompting. [Side recognition](https://github.com/TicTakKing/ECS179_Group_Project/issues/130),
[targeting refusal](https://github.com/TicTakKing/ECS179_Group_Project/issues/129).

##### Evidence

Fighter sides

- [`27f4268`](https://github.com/TicTakKing/ECS179_Group_Project/commit/27f4268da3e420adde6979663692490edcac993c) makes combat targets and fighter sides readable
- [`32d1dc0`](https://github.com/TicTakKing/ECS179_Group_Project/commit/32d1dc09e88fd3f65f2b09b1b894acbd5f244bc0) marks Estragon as the player on the battlefield, since every ally read alike

Movement and targeting cues

- [`f8da056`](https://github.com/TicTakKing/ECS179_Group_Project/commit/f8da056afbf04e531a10e8932afea9cff9846c36) tints the cells the active fighter can reach, the path a hover would walk, and the hovered cell itself, as named layers in one mesh
- [`433425c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/433425cca9a1c08c2102bd745d6f79ba54e75093) highlights legal attack targets when an ability is armed, read from the same checks that accept the command

Ability tooltips

- [`550db11`](https://github.com/TicTakKing/ECS179_Group_Project/commit/550db116c0f458b7910d177de13ed5d16ac96298) adds the combat HUD tooltips
- [`4ece7c8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4ece7c8e5ba5e0e500059cc80845d9e8d07e4669) wraps long refusal text and verifies the live ability tooltips
- [`6a7200f`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6a7200f7d14110fb1a2a96179fc7607da8ac0cd2) moves the HUD onto `CombatManager`'s own APIs, so the panel never keeps a second copy of a rule

Opening tutorial revisions

- [`5cbb7fc`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5cbb7fc2bd23debd0016809d14e736e7c04a68b2) checks off each tutorial action with the existing UI icons as the player does it
- [`0bbc0ab`](https://github.com/TicTakKing/ECS179_Group_Project/commit/0bbc0ab97dc49421607fe2dab7cbf7c7734ab03f) sizes the panel to its wrapped text after a launch showed it stretching off screen

#### Competency claim 2: Engine Usage (Mastery)
I put Godot input routing in an autoload. The previous stub exposed checks that
each reader would have to call. With one broker, the state machine changes the context
once and listeners get signals for their own controls. A rotation or step can acquire a
named lock. Counts keep two callers with the same reason from releasing each other's lock.
A key held through a rotation must be pressed again, since its world direction may have
changed under the new yaw. This is the ownership decision behind the course's
[Observer Pattern](https://github.com/dr-jam/GameplayProgramming/blob/master/ObserverPattern.md)
example of sending an event to independent listeners.
[Input locks and context](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/common/scripts/input_controller.gd#L150-L245)

The atlas problem was visible on the first render. Each quad drew the full 48-frame idle
sheet because the 3D sampler received the backing texture. I passed that texture and the
normalized frame rectangle separately. The billboard also distinguishes padded frame
dimensions from the body used for placement. Macie's art and the credited third-party
sprite sheets supply frames. Godot's scene and shader code determine how to draw them.
[Atlas binding](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/entities/billboard.gd#L315-L333)

##### Evidence

Input routing

- [`61c4522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/61c45223970631ac996840f650702f3b7d21cc85) makes `InputController` the only thing that reads `Input`, publishes intent rather than actions, follows `GameManager` for context, and counts lock reasons so two holders of the same name cannot unlock each other
- [`e51c806`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e51c806bec6fca7f4cbce748ba19d49011dca8fa) routes the gamepad cell cursor and menu intent through the same broker

Lighting 2D art in a 3D world

- [`291cf2e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/291cf2ea1cfb7ab01c26cbc5217ad90452b5d3e6) adds shaped lighting, normals derived for the sprites, and raymarched torches
- [`46bb22e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/46bb22e2fb24b7cf0e9cb751fb0ceca220fa0024) fixes the shadow pass, where Godot runs `vertex()` with light matrices instead of camera matrices and detached every sprite's shadow from its feet

Sprite placement and rendering

- [`41c177c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/41c177c663d166eaa9211c4bacb2929f510820a2) carries a frame's sheet region to the shader as a uniform, because binding an `AtlasTexture` to a `sampler2D` silently binds the whole sheet
- [`d7f82a7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/d7f82a7773a58c79bafc5668fcbb4ed56f02687f) treats a padded sheet as the character inside it, so feet land on the cell
- [`5ed7306`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5ed7306233c520ee8ec1c1bb243ee34a11012ae5) draws combat characters as projected 2D sprites instead of camera-facing billboards
- [`7bc0e95`](https://github.com/TicTakKing/ECS179_Group_Project/commit/7bc0e95bdd0d01e45654c45847ab838fb4ab916c) clips those sprites behind foreground walls

Camera targets change with the mode. In exploration the rig follows Estragon, refreshes
its bounds when a dungeon loads, and returns to Estragon after combat. Rotation has a
separate abort path that kills the tween and releases its lock. The architectural claim
rests on input and rendering ownership. The camera code also shows how the rig handles
that one interruption.
[Yaw tween and abort](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/levels/camera_rig.gd#L288-L346), [exploration follow](https://github.com/TicTakKing/ECS179_Group_Project/commit/579a10250779232d3504fbbf9b85b33c07c15230).

#### Competency claim 3: Game Design Reasoning (Mastery)

The game shipped two ways to make wall cover matter. I added a pillar and walkable
routes around it on the separate combat board. I later built in-place encounters that
carry the generated floor's blocked cells into combat. An arena lets us place one
obstruction and control the approaches. In a dungeon fight, the route the player walked
in becomes part of the decision, and a cramped corridor can make it harder to place the
party and enemies. The placement code tries a fallback order before it falls back to the
arena. Alex built the dungeon generator. Dominic wrote the ranged rule in
`AbilityData.reaches()` with geometry supplied by `PathGrid`.
[Prepared arena](https://github.com/TicTakKing/ECS179_Group_Project/commit/3fd0fd8bab3810adb3c4666096938450eafdd80c),
[Encounter placement](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/levels/world_entities.gd#L961-L979), [Ranged rule](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/common/scripts/ability_data.gd#L67-L68).

An archer with an obstructed shot can spend movement for a clear angle or keep that
position and choose another action. With a clear line already in reach, the archer can
shoot and save movement. This is the connection to Salen and Zimmerman's "Meaningful
Play." The result of the tile choice needs to be legible, and it affects what the player
can do with the rest of the turn. The cover issue documents the intended blocked and
clear cases. It does not record how a player weighed that choice in an in-place fight.
That observation is still needed for the line-of-sight Mastery claim.
[Cover scenario](https://github.com/TicTakKing/ECS179_Group_Project/issues/133).

The opening recruitment decision was a separate design problem.

We wanted players to have a reason to explore and recruit before fighting the boss, while keeping a solo route available. In Dominic's early simulations, Estragon lost all 20 solo runs and the full party won all 20. Those were results for that build and test setup. Dominic later changed the boss's reinforcements.

That spectrum only matters if the player ever meets the choice, and for most of the
project they could not. The boss's reinforcement rule existed in the code while a normal
run had no way to start a conversation at all, so nobody could act on it. Putting the NPCs
on the map and starting conversations from exploration clicks (`cb2f03c`) is what made the
decision reachable. My part of this design is how the player meets it: when the fight
option is offered, what the game tells them about the cost, whether declining is
recoverable, and whether they are allowed to walk away at all.

I considered three ways to present it. Leave it unsignalled, which keeps the spectrum
intact but makes the eventual loss unexplainable — a player who walks past all three and
then loses to the boss has no way to connect the two. Signal it in the opening and let
them proceed regardless. Or gate it, holding movement until all three are recruited. I
wrote the principle down first, on [#153](https://github.com/TicTakKing/ECS179_Group_Project/issues/153):
keep the fight route available for players who choose to go alone.

Forty-one minutes later I shipped the opposite. `d8d587c` held movement until every NPC
was recruited and hid their fight option while it held, which collapsed the spectrum this
claim is about down to a single point. The one thing I kept was an escape hatch: a
declined recruit stays on the map to talk to again, so the gate could not be failed
permanently. Dominic found the real problem by playing a full run and wrote it up in
[#179](https://github.com/TicTakKing/ECS179_Group_Project/pull/179) — no normal run could
leave anyone behind, so the boss never called the reinforcements it was designed around. I
had optimised against the unexplainable loss and deleted the choice to get it, which is the
more valuable of the two.

In Salen and Zimmerman's terms I had made the opening discernible and left the consequence
unintegrated: the checklist always told the player what to do next, and nothing told them
what it would cost later. Dominic's revision kept the checklist and made each conversation count whether the player recruited, fought, or walked away. The checklist also tells the player that anyone left behind sides with the boss. His PR records the playthrough and the fix. [Recruitment revision](https://github.com/TicTakKing/ECS179_Group_Project/pull/179).

##### Evidence

Making the choice reachable at all, which it was not before:

- [`cb2f03c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/cb2f03c3028e9eaf4552639dba97ba5d9a37e165) spawns the NPCs on the map and starts conversations from exploration clicks. Until this, a normal run could not begin a conversation, so nobody ever met the decision
- [`a5932ac`](https://github.com/TicTakKing/ECS179_Group_Project/commit/a5932aca6b7378b57aa55f7d1b9d2bf258b46138) has the early adventurers suggest recruiting the others
- [`242a4be`](https://github.com/TicTakKing/ECS179_Group_Project/commit/242a4be573775a0708faf6eedbb19799e438262b) puts the recruitment prompt in the opening objective and fades the guidance arrows by distance

The principle, and the commit that broke it:

- [#153](https://github.com/TicTakKing/ECS179_Group_Project/issues/153), 15:16 on 2026-12-06: keep the fight route available for players who choose to go alone
- [`d8d587c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/d8d587c0ada55d734a98250512279e6f50e719a5), 15:57 the same day, gates walking on the opening recruitment and hides the fight option while it holds. It does keep a declined recruit on the map to talk to again
- [`0686fac`](https://github.com/TicTakKing/ECS179_Group_Project/commit/0686facd34ea6b9c18bb7adcc03c07f95583ebae) withholds the route to the first fight until the party is assembled

Where it was caught:

- [#179](https://github.com/TicTakKing/ECS179_Group_Project/pull/179) is Dominic's full playthrough and his argument: the gate means no run can leave anyone behind, so the boss never meets the NPCs you did not take

What the choice costs, measured by Dominic:

- [#50](https://github.com/TicTakKing/ECS179_Group_Project/issues/50) records 20 simulated boss fights each way: a lone Estragon lost all 20, the full party won all 20
- [#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163) is the boss calling whoever you left behind, or five backups if you recruited everyone

#### Competency claim 4: Interaction Loops (Mastery)
Vijit's `CombatManager` owns initiative, action and movement budgets, and the win and loss conditions. My work covers the feedback between the player's command and the next decision.

I replayed the command's path one cell at a time. The tween changes the node's rendered position
while the combat rules retain the destination cell already committed by the command.
The animation initially had to handle a move and a strike arriving in the same frame.
Sequencing them makes the walk finish before the swing and gives the impact a specific
beat. That is the feedback I use from the course's
[Juice reading](https://github.com/dr-jam/GameplayProgramming/blob/master/Juice.md).
When the next turn starts, the combat view frames and tracks that actor. A player
observation of move, attack, then move again would show whether those cues inform the
next choice. Dominic's recorded playthrough establishes the premature turn-end failure
and credits him with its fix. [Playthrough](https://github.com/TicTakKing/ECS179_Group_Project/pull/179).
[Path playback](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/combat/combat_animator.gd#L405-L447), [Turn handoff](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/combat/combat_view.gd#L441-L448).

Taking an action, and the response:

- [`9ab791b`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9ab791bf36784b23f50287cb0ed0bdfed83c436e) shows the actual roll before the hit lands
- [`2c1c778`](https://github.com/TicTakKing/ECS179_Group_Project/commit/2c1c7782656852afa6340d67a1cae51065892f15) adds the hit flash, hitstop and floating numbers
- [`8868c91`](https://github.com/TicTakKing/ECS179_Group_Project/commit/8868c9163faa18e581d887ec164587802993255f) scales those numbers and their float distance with camera zoom
- [`4036e70`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4036e70b77c67d4009b7c3303c48f329b4f66234) queues the walk and the swing so a move and an attack in one resolution stop drawing on top of each other
- [`4b5b3d6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4b5b3d68cae6ca4e71409235ddb7611019e0ec1a) stops a potion picking an attack animation, which had the hero turn and swing at the ally being healed
- [`71625c1`](https://github.com/TicTakKing/ECS179_Group_Project/commit/71625c110b95da75bdf2fb8525eed1844ccc34c8) recovers from a stalled attack animation so one bad frame cannot block every later turn

#### Competency claim 5: Versioning & Team Dev (Mastery)

I first split the work across PRs #40-#43. I closed that stack in favor of #34
after arranging for Vijit's UI PR to land first. That put the shared-scene conflict in
my branch. I kept both UI additions and put them below the menu in scene order.
Git accepted a resource count of nine even though the merged scene listed ten. I fixed
the count and reconciled old texture import settings that were outside the new importer
defaults. The merge commit records the defects, and the merged PR records the
alternative review structure and the outcome. This is the explicit integration process
described in the course's [Game project guide](https://github.com/dr-jam/GameplayProgramming/blob/master/GameProject.md#development).
[Integration PR](https://github.com/TicTakKing/ECS179_Group_Project/pull/34),
[merge resolution](https://github.com/TicTakKing/ECS179_Group_Project/commit/9fce88a27163c86ed5b3f44ea978821f3d670286).

I documented the input ownership rules in our shared interface file. Vijit started that
document, and Dominic documented the encounter data his systems consume. My local
`SPEC.md` is a work queue. The shared document and PR record are the evidence a
grader can examine.
[Shared interface amendments](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/common/scripts/SHARED_INTERFACES.md#L30-L45)

#### Competency claim 6: Debugging & Testing (Mastery)

I used contract scenes to trace a failure across input, presentation, and rendering.
The input suite exercises context and camera routing and returns a failing exit status
when an expectation misses. The billboard suite checks frame timing and sprite-body
placement. The camera suite checks rig behavior and scan arithmetic headless. With a
window, it also measures the rasterized floor and sprites. Running the checks together
helps locate whether a failure starts in input routing, sprite placement, or the frame
measurement. The course calls this repeatable evidence about behavior.
[Input suite](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/common/tests/input_contract.gd#L61-L86), [Billboard suite](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/common/tests/billboard_contract.gd#L45-L65), [Camera headless branch](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/common/tests/camera_contract.gd#L64-L88).

The camera contract's `_check_tiles()` investigation separated a rendering regression from a fragile measurement. The old check depended on the floor art and counted screen-edge pixels, so the count could shift even when the pitch was right. I replaced that measurement with alternating floor and void cells, sampled the background from a known hole, and measured pitch and alignment from the scanline transitions. A headless check feeds the scan arithmetic synthetic pixel rows and verifies that dropping the edge pixels leaves pitch and cell count intact. The windowed probe checks the rendered frame. [Investigation](https://github.com/TicTakKing/ECS179_Group_Project/issues/67), [measurement fix](https://github.com/TicTakKing/ECS179_Group_Project/commit/44151c5e47c4bd1babfdd6c9910f110957a174b1), [tile scan and edge mutation](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/common/tests/camera_contract.gd#L745-L812). The fix records 24 passing headless suites. Its commit leaves the
windowed probe pending. The issue records the old 19x13 count against 20x15, and the
synthetic test preserves pitch when both edge pixels are removed.

The implementation history credits Claude on the input broker, atlas workaround,
animation queue, scan fix, and integration merge. It credits Gemini on the HUD API
migration, hit feedback, and in-place encounters, and Codex on the targeting and
combat-side revisions and the roll display. Codex also audited the evidence and edited
these drafts. The commit trailers document assistance at commit level.

## Coen King

**GitHub:** `TicTakKing`

### Main Role
### Sub-Role
### Contributions outside of roles.
### Joint contributions.

## Vijit Dua

**GitHub:** `vijitdua`

### Main Role

Game logic: game states, party, the combat turn loop and the combat rules ([#18](https://github.com/TicTakKing/ECS179_Group_Project/pull/18), [#30](https://github.com/TicTakKing/ECS179_Group_Project/pull/30)).

### Sub-Role

Audio: music for every game state, with crossfades ([#210](https://github.com/TicTakKing/ECS179_Group_Project/pull/210), [#211](https://github.com/TicTakKing/ECS179_Group_Project/pull/211)).

### Contributions outside of roles.

Pause menu, dialogue box and dialogue files, and one definition file per character ([#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33)).

### Joint contributions.

Merged Dominic's stats and dice into my combat rules ([`1bb7973`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1bb7973)), and reviewed and merged Coen's grid ([#32](https://github.com/TicTakKing/ECS179_Group_Project/pull/32)).

### Competency Claims

#### Interaction Loops: Developed

I built the loop a player repeats in every fight. On your turn you pick a move or an attack, and the game either carries it out or refuses it. A refused action costs you nothing, so the game has to tell you why it said no, otherwise you would just keep clicking. That reason shows up in the ability's tooltip, for example "No target in range". The board then updates and you choose again until you end your turn. If you lose, Retry puts you back in the same fight with your party as it was when the fight started.

The turn rules and the pause and retry fixes are in [`93ecc51`](https://github.com/TicTakKing/ECS179_Group_Project/commit/93ecc51), the refusal reasons and turn markers are in [`1c18d21`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1c18d21), and the tests are in [`test_flow_runner.gd`](group-project/tests/test_flow_runner.gd). To try it, start a fight and hover over Sword while the enemy is out of range: it is greyed out and the tooltip explains why. Move next to the enemy and attack. Then lose a fight (F8 lets the AI play your turns) and press Retry.

#### Code Standards and Review: Developed

I reviewed Dominic's AI pull request, [#20](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#pullrequestreview-6013400779), ran all of its tests, and found three problems. Fighters with the same initiative could swap turn order between fights ([comment](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#discussion_r4659064699)), potions logged the dice roll instead of the HP actually healed ([comment](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#discussion_r4659064704)), and the AI ignored armor when deciding which attack to use ([comment](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#discussion_r4659064707)). I fixed the first two on his branch in [`e9702db`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e9702db), and Dominic fixed the third in [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48) and credits the review in his section.

I also reviewed Coen's grid, [#32](https://github.com/TicTakKing/ECS179_Group_Project/pull/32). I found that a player could still walk through or stop on an enemy, fixed it with a test in [`130a1e0`](https://github.com/TicTakKing/ECS179_Group_Project/commit/130a1e0), and then merged it.

#### Versioning and Team Development: Developed

My branch and `dev` ended up with two different versions of the same combat data: Dominic's stats and dice on `dev`, and my turn rules on my branch. Instead of keeping both, I merged them into one ([`1bb7973`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1bb7973), 419 files). I kept Dominic's data model, rebuilt my rules on top of it, moved the tests over, and only merged once every test passed.

I reviewed Coen's #32 in a separate git worktree so my own unfinished work stayed untouched. On #33 I squashed my follow-up commits into one and pushed with `--force-with-lease`, so I could not overwrite anyone else's work. Each feature got its own branch and pull request.

### Assistance

I used generative AI to help split the music tracks at the right points, fill in these READMEs, generate and review tests, and review other people's code. The code is about 80% mine and 20% AI. The AI-written code came from detailed prompts in which I gave the function signatures and the logic, so the AI mostly turned my pseudocode into real code. The logic and design decisions were mine.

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

Tuning notes, from boss fights played through the game with the AI on both sides, 24 per row, 48 for the full party with backups. These ran on the class kits before [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225) added level-ups, feats and more abilities:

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
- [#219](https://github.com/TicTakKing/ECS179_Group_Project/issues/219) and [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223): four contract scenes failed on `dev` after teammates changed generation, lighting and the day/night cycle. I traced each to its cause and fixed the code where it was a bug and the test where the change was intended.
- [#222](https://github.com/TicTakKing/ECS179_Group_Project/issues/222) and [#224](https://github.com/TicTakKing/ECS179_Group_Project/pull/224): the title screen's Settings box, with master and music volume on their own bus and fullscreen.

### Joint contributions.

- **Combat, split with Logan** ([#49](https://github.com/TicTakKing/ECS179_Group_Project/issues/49#issuecomment-7398301501)): Logan owns what you see in a fight (camera, board, animations), and I own the rules, turn order and AI. The two sides talk through two events, a fighter moved and an ability was used, so either could change without breaking the other. When his animations and my turn loop disagreed on timing, the fix was [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123).
- **The boss, with Macie** ([#56](https://github.com/TicTakKing/ECS179_Group_Project/issues/56)): when Macie asked on our Discord what the enemies and the boss could do, I proposed that Rook or Mira would join the boss if you didn't recruit them. Macie brought the team's boss story, a changeling that takes the party's forms and uses their skills, and the plan to make every enemy an adventurer from the CraftPix set instead of a slime. I turned the changeling into systems: forms at 75, 50 and 25%, one HP bar across them, and the reinforcements.
- **The festival build, with Logan** ([#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113)): Logan merged everyone's branches and wired the map to start my fights and the boss. I reviewed where it touched my code, and he changed all three points I raised ([`52e8a11`](https://github.com/TicTakKing/ECS179_Group_Project/commit/52e8a11)).

### Competency Claims

#### Competency Claim: System Interrelations (Mastered)

##### Claim

I can design systems that change each other's outcomes on purpose, and check the consequences. In our game, who you recruit changes the boss fight. Every NPC you leave behind fights for the boss, and if you recruit all three it calls generic monsters instead. The enemy AI plans on the same rules and commands as the player, so a rule change reaches both sides at once.

##### Technical Approach

- The boss checks its HP thresholds between turns in `CombatManager` ([`_call_adds` and `_take_forms`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/combat_manager.gd#L314-L362)), never in the middle of a move. When one hit takes it past half HP, it calls its reinforcements before it changes form, because changing form rounds its HP up and could lift it back over the line.
- [`take_form`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/common/scripts/party_member_data.gd#L65-L89) swaps the boss's class sheet and keeps the same percentage of HP, rounding up so a form change never knocks out a boss that was standing.
- Each reinforcement names an NPC who joins only if you didn't recruit them ([`_recruited`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/combat_manager.gd#L363-L372)). When nobody joins because you recruited everyone, the boss calls its backup monsters instead ([#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163)). So your recruit choices decide who you fight. Reinforcements take their place in the turn order by initiative ([`TurnQueue.add`](https://github.com/TicTakKing/ECS179_Group_Project/blob/4c7eadffe6f6f833a81efe7fa70588e00d39c58c/group-project/combat/turn_queue.gd#L26-L39)) and are announced as they join, so the turn bar shows them where they'll actually act.
- One line-of-sight check serves the rules, the AI's scoring and Logan's range overlay, so the AI never plans a shot the rules refuse ([#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122)).
- Fights now run on the dungeon floor, so exploration and combat change each other mid-fight too. After every turn, an idle enemy that any party member can see joins the fight, by the same sight rule that starts one in exploration ([#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221)).
- Alternatives: the first version ([#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69)) had the boss call two slimes at half HP. We had no slime art, Macie's plan made every enemy an adventurer, and generic slimes weren't unique or challenging. Inspired by Undertale's choices with consequences, I wanted recruiting to matter: leave Rook, Mira or Vella behind and they fight for the boss, recruit everyone and the fight is easier, as it should be. I also weighed a fresh HP bar for each form. With the NPCs you left behind already joining, four bars felt like fighting too many people and made the boss too strong, so it keeps one bar across forms.

##### Development and Iteration

The reinforcements started as two slimes. Logan's review found them landing on knocked-out fighters' cells and the turn bar listing two arrivals in the wrong order, which I fixed with tests that fail on the old behavior ([#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99)). Then I tied the reinforcements to recruiting and made the boss a changeling ([#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100), [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121)). Simulated fights then showed the top end was a sure thing: a full party won all 24 fights, in about two rounds. I first tried a stand-in monster for each NPC you recruited, but that took the three-member fight from 12 wins in 24 to 1 and still left the full party at 24 of 24. So the boss calls backup only when you've recruited everyone, and five backup monsters brought the full party to 36 wins in 48 ([#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163)). Recruiting still helps at every step, but a full party no longer walks through the boss.

##### Testing and Evaluation

`test_boss` checks that reinforcements join once, that a boss knocked out from full HP calls none, that forms follow the thresholds, and who joins for each set of recruits. The tuning table under Main Role shows the consequence before and after the backups. Limits: the numbers are AI against AI, not players, and come from before #225 gave the party level-ups, feats and more abilities, so a full party is likely stronger now than the table shows. The festival notes don't mention the boss, so how its forms and reinforcements read to players is untested.

##### Your Contribution

The recruit-or-fight rule was mine, proposed on our Discord before the changeling story was settled, and so was giving a full party backup monsters to fight once the numbers came back. The changeling concept, the adventurer sprites and the form animations were Macie's. Vijit built the character files and the `CombatManager` and commands I extended, and Logan wired the map in [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113). Claude Code wrote most of the code and tests from my direction, ran the batches of simulated fights, and proposed where the line-of-sight check lives. I made the design decisions and reviewed the changes and results.

##### Supporting Evidence

- [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48): the AI plans on the same dice odds and armor as the rules.
- [#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100) and [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121): the changeling forms and the reinforcements tied to who you recruited.
- [#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122): one line-of-sight check for the rules, the AI and the range overlay.
- [#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163): backup monsters for a full party, with the tuning table under Main Role.
- [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113): all of it reachable from the map in normal play.
- [#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221): enemies joining a fight a party member can see.

#### Competency Claim: Versioning and Team Development (Developed)

##### Claim

I can work through a shared repo's branches, pull requests and issues, and keep my work mergeable while five other people change the same files.

##### Technical Approach

Each feature went on its own branch from `dev` and into a pull request that links its issue, from [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48) through [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128). Before opening one, I checked that it merged cleanly with teammates' open branches and said so in the description. [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69), for example, said it could merge in any order with #48, #59 and #63, since none of them touched `CombatManager` or the turn queue. When one pull request needed another first, I stacked them ([#120](https://github.com/TicTakKing/ECS179_Group_Project/pull/120), [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121), [#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122), [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124)) and gave the merge order.

##### Development and Iteration

Logan's combat view ([#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7421749570)) would have broken dev's AI tests on its own, so I ran them with it merged, found 9 failures and why, and posted the order the two needed. I closed issues with what shipped ([#11](https://github.com/TicTakKing/ECS179_Group_Project/issues/11), [#52](https://github.com/TicTakKing/ECS179_Group_Project/issues/52), [#56](https://github.com/TicTakKing/ECS179_Group_Project/issues/56)) and settled [#73](https://github.com/TicTakKing/ECS179_Group_Project/issues/73) with the format already in use. When the festival build had no way into a fight, I offered on [#50](https://github.com/TicTakKing/ECS179_Group_Project/issues/50) to build the triggers. Logan built them in [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113) and carried my commits into his integration unchanged, and TicTak merged it all on Dec 6. Later, before [#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221), [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223) and [#224](https://github.com/TicTakKing/ECS179_Group_Project/pull/224) merged alongside TicTak's [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225), I applied all four together and ran every suite and contract, and I stacked #224 on #223 so both could change the same node budget line without a conflict. When TicTak's branch already covered the test fixes in my [#227](https://github.com/TicTakKing/ECS179_Group_Project/pull/227), I closed it rather than leave a duplicate that would conflict with his.

##### Testing and Evaluation

Every pull request lists the test suites and test scenes I ran on it, and whether it merges cleanly with the other open ones.

##### Your Contribution

Claude Code ran the git and `gh` commands and the combined test runs, drafted the pull request descriptions, and closed #227 once it found TicTak's branch covered it. I chose how to split and stack the work, and when to open each one.

##### Supporting Evidence

- [#63 merge order](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7421749570), [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69) (merges in any order), and the stack [#120](https://github.com/TicTakKing/ECS179_Group_Project/pull/120) to [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124) landing through [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113).
- [The #50 offer](https://github.com/TicTakKing/ECS179_Group_Project/issues/50#issuecomment-7463846371) to build the fight triggers, and [#73](https://github.com/TicTakKing/ECS179_Group_Project/issues/73) settled.
- [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223) and [#224](https://github.com/TicTakKing/ECS179_Group_Project/pull/224), stacked, and [#227](https://github.com/TicTakKing/ECS179_Group_Project/pull/227), closed in favor of TicTak's branch.

#### Competency Claim: Code Standards and Review (Developed)

##### Claim

I can give and use specific review feedback, and write code that the next person can change safely.

##### Technical Approach

Reviews point at a specific line with a concrete change, and code I hand over keeps its settings in one place with a test that fails if it breaks. In [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128) the dialogue box got two spacing constants instead of six hand-placed positions, the text style in a Theme variation instead of set on each label, and a test scene that fails if a long message loses a line again.

##### Development and Iteration

- **Used:** Vijit left three line comments on [#20](https://github.com/TicTakKing/ECS179_Group_Project/pull/20). I fixed tied initiative and the heal log in `e9702db` and replied on both threads, and did his third, scoring the AI through armor, in [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48), going from his suggested average to the exact odds ([reply](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#discussion_r4814118484)). Logan's review of [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69) found reinforcements landing on knocked-out fighters and arriving in the wrong order, fixed in [#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99).
- **Gave:** my [#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33) review flagged the dialogue box's tight padding. I filed [#127](https://github.com/TicTakKing/ECS179_Group_Project/issues/127) with measurements and fixed it in [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128), which TicTak merged without a formal review.
- **Gave:** a [review of [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113)](https://github.com/TicTakKing/ECS179_Group_Project/pull/113#pullrequestreview-6213439090) with three line comments where it meets my code. Logan changed all three the same afternoon ([`52e8a11`](https://github.com/TicTakKing/ECS179_Group_Project/commit/52e8a11)):
  - [picking a fight by its place in a list](https://github.com/TicTakKing/ECS179_Group_Project/pull/113#discussion_r4819048057) became a named `EncounterData.spitter_pack()`, so reordering the list can't change it
  - [the rules saving and restoring a value only the animations read](https://github.com/TicTakKing/ECS179_Group_Project/pull/113#discussion_r4819048062) became an `ability_resolved` signal, so the animation code manages its own state
  - [world labels styled one by one](https://github.com/TicTakKing/ECS179_Group_Project/pull/113#discussion_r4819048064) became a `WorldLabel` Theme variation
- **Reviewed again:** my [second review of #225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225#pullrequestreview-6268270804) traced three contracts that failed on its head to their causes: the new mid-fight join range wasn't pinned in the test rooms, and the new aggro grace moved where a walk stops. TicTak made those fixes on his branch ([`5a1f6b5`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5a1f6b5)).
- **Used, the other way:** TicTak [reported](https://github.com/TicTakKing/ECS179_Group_Project/pull/221#issuecomment-7539252158) an intermittent `world_entities_contract` failure on my #221. I traced it to my per-turn joins pulling the next enemy into a fight the test starts on purpose, and fixed the test ([`1be2da4`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1be2da4)).

##### Testing and Evaluation

[#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128)'s test scene fails if a long message loses a line. Before posting a review I ran the suites on the PR. For [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225) that meant every suite and contract on its head and on plain `dev`, which separated its three new failures from ones already there.

##### Your Contribution

Claude measured the dialogue box, found the hand-placed positions and the dropped third line, and drafted the [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113) comments, which I edited before posting. The padding problem and the call to fix it were mine. For [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225) and [#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221), Claude Code traced the failures, wrote the review and the fix, and posted them under my standing instruction to review pull requests that touch my code.

##### Supporting Evidence

- [#20 replies](https://github.com/TicTakKing/ECS179_Group_Project/pull/20#discussion_r4814118346), [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69) and [#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99), [#127](https://github.com/TicTakKing/ECS179_Group_Project/issues/127) and [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128), the [#113 review](https://github.com/TicTakKing/ECS179_Group_Project/pull/113#pullrequestreview-6213439090) and [`52e8a11`](https://github.com/TicTakKing/ECS179_Group_Project/commit/52e8a11), the [#225 review](https://github.com/TicTakKing/ECS179_Group_Project/pull/225#pullrequestreview-6268270804).

#### Competency Claim: Interaction Loops (Mastered)

##### Claim

The loop is: explore, recruit or fight the NPCs you meet, take on fights sized to your party, then face a boss whose fight depends on who you recruited. Inside a fight you act and the AI answers in ways you can read. The Spitter backs off, the Shaman heals early, the boss changes form, and its reinforcements appear on the turn bar where they'll act. Each turn plays out before the next starts.

##### Technical Approach

What the player needs to read comes through the turn bar and the board. Reinforcements take their place in the turn order by initiative and are announced as they join, so the turn bar shows where they'll act ([#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69), [#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99)). The boss changes form at 75, 50 and 25% HP, and the next turn waits for the change to play ([#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100)). The Spitter keeps its distance and the Shaman heals early, through their AI profiles ([#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124)). Each turn waits for its animations to finish before the next starts ([#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123)), and a turn ends on its own once the fighter has nothing left to do ([#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229)). All of it runs in normal play from the map ([#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113)).

##### Development and Iteration

I missed the Dec 7 festival, so these are the notes Logan and Alex posted on our Discord. Two were about my parts of the loop.

- *"Combat turns should end automatically if you can't do anything."* The festival build already ended a turn once every budget was spent, and kept it open after a full move while you could still act ([`9ce4a28`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9ce4a28)). The note found the gap between those two: a fighter with its action left but nothing to use it on still had to press End Turn. Now a turn ends as soon as there's no cell to step to and nothing usable ([#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229)).
- *"Someone got into the separate battle world."* Choosing to fight an NPC from dialogue still loaded the old arena instead of fighting where you stand, which breaks the fight half of recruit-or-fight. TicTak moved those fights onto the dungeon floor ([`212461c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/212461c)).
- The other notes, about selecting Estragon, tooltips and clicking characters, went to TicTak and Logan ([#218](https://github.com/TicTakKing/ECS179_Group_Project/pull/218), [#213](https://github.com/TicTakKing/ECS179_Group_Project/issues/213), [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225)).

For the turn ending, I chose to end it as soon as there's no cell to step to and nothing usable, rather than keep it open while the last move could still be undone, which would have left the common case, walking every step out of reach, still waiting on End Turn.

##### Testing and Evaluation

A counter in the boss fight found 5 of 6 turns starting while earlier animations still played. [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123) holds each turn until its animations finish, and `test_boss` keeps the count at 0.

The [#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229) flow test walks a fighter out of reach with its action unspent, and fails under the old rule.

Limits: the festival notes don't mention the boss, so whether players notice its forms and reinforcements and connect them to who they recruited is still unobserved.

##### Your Contribution

The loop's consequence, recruit them or face them at the boss, was my design. Claude Code wrote most of the code from my direction, proposed holding each turn until its animations finish ([#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123)), and found the gap behind the turn-ending note and built [#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229) to the rule I picked.

##### Supporting Evidence

[#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69) and [#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99) (reinforcements on the turn bar), [#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100) (the forms), [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123) (pacing), [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124) (the Spitter and the Shaman), [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113) (all of it in normal play), [#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229) (turns end when nothing is left).

#### Evidence overlap

System Interrelations owns how the systems connect: [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48), [#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100), [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121), [#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122), [#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163), [#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221). Interaction Loops owns what the player sees and how the game answers: [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69), [#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99), [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123), [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124), [#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229). Code Standards owns the reviews and [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128), and Versioning owns the process, from [#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7421749570) to [#227](https://github.com/TicTakKing/ECS179_Group_Project/pull/227). The repo has to be public before graders can open these links.
## Alex Miller

**GitHub:** `alxmiller0145`

### Main Role
Level Design/Procedural Generation

I built a system of Nodes and Resources that implements the Wave Function Collapse algorithm first seen in Maxim Gumin's repository here, based on earlier work by Paul Merrell: https://github.com/mxgmn/WaveFunctionCollapse/tree/master  Specifically, I implemented a version that reads overlapping 3x3 panels of a template image and generates a new image with the same overlapping 3x3 panels, such that all overlapping panels have no conflicts and the expected frequency of each 3x3 panel in the output matches the frequency of that panel in the input.
The input is a template image that I designed myself to enable exploration of rooms and tight corridors in the dungeon:
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/generation_template.exr

The lowest-level component is a system of nxn panels taken from an image, which are themselves composed of n x (n-1) and (n-1) x n subpatterns which compatible patterns share on opposite sides (e.g. if Panel A and B are left-right adjacent, then Panel A's right subpattern MUST match Panel B's left subpattern):
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/subpattern.gd
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/superpattern.gd
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/vertical_stripe.gd
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/horizontal_stripe.gd

I then implemented a pattern analyzer which scans over the template image with a given kernel width and height, registers unique patterns and subpatterns, links patterns with their subpatterns and subpatterns with their directional superpatterns, then splits each subpattern such that each pattern owns a unique copy of each of its subpatterns, while the subpatterns maintain references to unique superpatterns (commit bde3617):
https://github.com/TicTakKing/ECS179_Group_Project/commit/bde3617db7e8c238ffc6feb450583299a6e4dc17
This was followed by the actual model, which outputs a image wrapped on a torus (Pacman-style) by first running a constraint solver to generate a grid of nxn patterns and then select the top-left pixel from that pattern to output into an image (commit 39b71c9): https://github.com/TicTakKing/ECS179_Group_Project/commit/39b71c9a5ca6bb79433a2fc94fdabc969bc24458
Then I created a WFCProcessor Node which runs the model on a background thread, then checks on process() for completion to send a signal to its parent node, the DungeonLoader (commit 2ecf9c6):
https://github.com/TicTakKing/ECS179_Group_Project/commit/2ecf9c65361edfa3ce9fdad0a7ebe4c46808707f

And lastly, I created the DungeonLoader Node, which is the parent of the WFCProcessor node, accepts a handoff via signal to initiate postprocessing, and hands off the created dungeon via a global signal.  This also uses a disjoint set forest, a quick and standard implementation I also wrote, to chunk regions within the WFC output and rearrange them to make a playable map:
(commit 1d93164) https://github.com/TicTakKing/ECS179_Group_Project/commit/1d931640ff84d1016c92432a9dddbe8e8ac203eb
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/dungeon_loader.gd
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/disjoint_set.gd


## Sub-Role
Narrative Design

I consulted with Coen and Macie on high-level narrative and gameplay decisions, such as the decision to make the enemies in the dungeon other human/humanoid adventurers, and the decision to make the boss a changeling character which can adopt the forms of the other characters in the game.
In addition, I wrote the dialogue trees for each of the recruitable/fightable NPCs, in which I've implemented a pattern to select shortened dialogue options and preview their full text before selecting or going back; these can all be seen here:

https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/dialogue/mira.json
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/dialogue/rook.json
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/dialogue/vella.json

(Commit 4a3b861) https://github.com/TicTakKing/ECS179_Group_Project/commit/4a3b861f77579abf9dfc00759ef777dce869b812
(Commit 0a4314a) https://github.com/TicTakKing/ECS179_Group_Project/commit/0a4314a59840e8f91950013384daf1b55b480f0c
(Commit 3542c50) https://github.com/TicTakKing/ECS179_Group_Project/commit/3542c503206e687c8fce37cdfa4b658706aeac49

### Joint contributions.
Bugfix for an error where fights started by dialogue would load you into the old debug map: shared with Coen King in a merge of PRs 233 and 236: https://github.com/TicTakKing/ECS179_Group_Project/pull/233 , https://github.com/TicTakKing/ECS179_Group_Project/pull/236



### Competency Claims
#### Evaluation and Iteration: Mastered

During the festival, as well as in our own testing after the festival, we noticed that some fights would occasionally start in a separate battleground that we previously used to get fights working, before implementing fights in the same place as the dungeon exploration.  I determined the problem to be with fights triggered by dialogue, as the updated fight triggers for regular enemies were tied into the line-of-sight checks in WorldEntities, and the existing load in the fight() section of DialogueRunner remained separate and untouched.

After considering multiple options, including overhauling DialogueRunner to grab more data that it can use to load a fight into the real dungeon, I decided that, since WorldEntities is triggering the line-of-sight fights, it should also be triggering the NPC fights upon exiting the dialogue.  Additionally, EncounterData already had a static func to create a stub for a boss encounter, so I determined that it would be appropriate if it also owned the static func to create stubs for character encounters. As noted above, Coen created a solution that directly overhauls DialogueRunner, but we settled on merging the WorldEntities solution when merging our respective PRs.

##### Evidence
Commit 7671513: https://github.com/TicTakKing/ECS179_Group_Project/commit/76715134a236b1def11c038b800feffeac6f1938
As seen applied to the files:
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/common/scripts/encounter_data.gd
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/common/scripts/dialogue_runner.gd
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/world_entities.gd

As well as pull requests 233 and 236, for the scope of each solution:
https://github.com/TicTakKing/ECS179_Group_Project/pull/233
https://github.com/TicTakKing/ECS179_Group_Project/pull/236

No AI was used in any of my commits.

#### Interaction Loops: Mastered

While the dialogue system theoretically supported looping structures within each conversation, every NPC conversation was initially written with a simple A->B->C linear flow, which the player can quickly click through.  Through my work on loading responses which were much longer than the reply box could support, I introduced multiple loops into each of the NPC's conversations to make traversal of the dialogue structure more engaging for the player and more sensible when dealing with longer responses from Estragon.

Whenever an NPC says or asks something which prompts a response from Estragon, the dialogue options don't directly link the player to the NPC's response after selecting the option.  Instead, each option gets linked to its own separate section, where the player can see the full dialogue option and choose "Select Response" or "Back".  "Select Response" advances the conversation to the next step, like the NPC's reply, while "Back" loops the player back to the section of the NPC's dialogue that prompted them for the responses in the first place.

Now, each and every time the player is prompted to choose a response, they are entered into a doubly-looped structure, where they can click on Option 1, be routed to a section dedicated to Option 1, click to advance or go back to the list of options, then click on Option 2, choose to advance or go back again, etc.  This makes each conversation more engaging to traverse, and prompts the player to think more carefully about each response before locking it in, as many responses will lead to fights instead of recruitments.

##### Evidence
NB: Shared with the Interaction Design claim below.
See the flow of each dialogue option here:
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/dialogue/mira.json
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/dialogue/rook.json
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/dialogue/vella.json
As seen in:
(Commit 4a3b861) https://github.com/TicTakKing/ECS179_Group_Project/commit/4a3b861f77579abf9dfc00759ef777dce869b812
(Commit 0a4314a) https://github.com/TicTakKing/ECS179_Group_Project/commit/0a4314a59840e8f91950013384daf1b55b480f0c
(Commit 3542c50) https://github.com/TicTakKing/ECS179_Group_Project/commit/3542c503206e687c8fce37cdfa4b658706aeac49
Or, to see it in action, boot up the game and try to navigate the conversations to get a feel for the narrative/gameplay synthesis.

No AI was used in any of my commits.

#### Interaction Design: Mastered
The dialogue system is rigged to give as much space as possible to the current speaker and has room for two short dialogue options for Estragon to reply with.  This means that, if one were to enter a reply longer than a few words into the dialogue system, the rest of the text would get unceremoniously cut off.  Clearly, we want to be able to support dialogue options that are at least a few sentences in length, and dynamically resizing the dialogue boxes or the text comes with a litany of problems.

My solution: create new intermediate pages for each dialogue option which "ask" the dialogue on Estragon's behalf and give hte player the dialogue options "Select Response" and "Back", which, conveniently, do fit within the current size of the reply boxes.  For example, a prompt from an NPC might look like:

Ask: Do you want to join forces:
Choice 1: Yes...
Choice 2: No...

Where in Choice 1 would link to a separate "yes" section:
Ask(Estragon): Yes, I'd like that very much.
Choice 1: Select Response
Choice 2: Back

And within this section, Choice 1 actually advances based on the currently loaded response, while Choice 2 loops the player back around to the first section to see the question and list of responses.

The result is that we can make dialogue options for Estragon as large as the main dialogue window can support, instead of being limited to ~3 words, in a manner which is aesthetically and functionally consistent across every conversation, and it requires that the player deliberate over each longer response instead of impulse-clicking on options that can be read and processed incredibly quickly.

##### Evidence
NB: Shared with the Interaction Loops claim above.
See the flow of each dialogue option here:
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/dialogue/mira.json
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/dialogue/rook.json
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/dialogue/vella.json
As seen in:
(Commit 4a3b861) https://github.com/TicTakKing/ECS179_Group_Project/commit/4a3b861f77579abf9dfc00759ef777dce869b812
(Commit 0a4314a) https://github.com/TicTakKing/ECS179_Group_Project/commit/0a4314a59840e8f91950013384daf1b55b480f0c
(Commit 3542c50) https://github.com/TicTakKing/ECS179_Group_Project/commit/3542c503206e687c8fce37cdfa4b658706aeac49
Or, again, to see it in action, boot up the game and get into conversations to get a hands-on demo of the extended reply-loading system.

No AI was used in any of my commits.

#### System Interrelations: Mastered
In the leadup to the festival, we noticed that enemies were almost always spawned in corridors, while rooms almost always remained empty, despite there being no code which explicitly chose to isolate corridor cells and place encounters there.
I determined this to be a product of multiple related design decisions involving the interactions between DungeonLoader and pathfinding via PathGrid:


First, DungeonLoader generates a rectangular map via the nxn wrapped Wave Function Collapse algorithm, which itself takes the template image I created (along with a color palette) as input.  This input has interior(room), exterior(corridor), and non-corner wall cells (for door placement) all uniquely colored, but door placements are not determined at this step; only the possible cells for door placement are.

Afterwards, DungeonLoader (thanks to code added by Logan in the leadup to the festival) uses my DisjointSet implementation to open doors until all walkable regions are unified.

Then, the player and boss are placed within the map (so that the boss is as far away from the player as possible), and PathGrid is used to find the shortest route from the player to the boss, along which the encounters are placed.

The problem comes from the interaction between the door placement and the pathfinding: since doors are only placed with the goal of making the terrain connected, and the output from the generation always includes a single connected corridor area to begin with, each room will only ever get one door.
And because each room has only one door, which serves as both the entry and exit, pathfinding between the player and the boss will never include any rooms other than the rooms in which they respectively spawn, since for every room that you both enter and exit, there is guaranteed to always be a shorter path created by simply never entering the room.
And lastly, because the pathfinding will never include rooms that don't have the player and boss in them, and because encounter placement ran along this path, almost all encounters were placed in corridors, while rooms (aside from the player's and boss's) were left empty.

After diagnosing the issue, which took into account a host of related decisions and systems, the fix was quite simple: I reworked encounter placement to run off a list of *all* walkable cells, and greatly increased the number of encounters to maintain a healthy encounter density per map.
Notably, the player doesn't have to fight every encounter here, so there is sufficient motivation to explore alternate routes within the map at the player's convenience.


##### Evidence
This one's quite a simple change:
(Commit eefcc06): https://github.com/TicTakKing/ECS179_Group_Project/commit/eefcc06e853041fa546bed75c6ed3b84717d3f9d
As applied to DungeonLoader:
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/dungeon_loader.gd

No AI was used in any of my commits.

#### Game Systems: Mastery
The procedural generation is a very hefty game system which is necessary to creating the navigational and combat constraints that we see in the final product.  Far from being a separate library that happens to be integrated into this project, its design is very deeply tied into the game's other systems as well as Godot's own node and resource processing loops, and here I want to focus on the relevant design decisions over the WFC algorithm itself.

These design decisions implement important gameplay features in the following ways:

Dynamic Loading/Reloading of Levels upon Restart or Level Change:
The persistence of the DungeonLoader and WFCProcessor nodes in the World scene tree enables other systems to observe changes in the game's state and tell the DungeonLoader to generate and load a new level when necessary.  And, due to the multithreading implementation in WFCProcessor, this can be done without halting the main thread of the game, allowing the player to experience a relatively quick and seamless transition from a notably processor-heavy procgen algorithm.

Navigational Constraints:
Additionally, much of the map design comes not from the WFC algorithm but from the original template image and postprocessing steps in DungeonLoader.  The end result I wanted to achieve in gameplay is that, for most rooms in the map, I wanted there to be a corridor surrounding the room allowing the player to take an alternate route.

Since I knew I was working with a 3x3 kernel for the WFC algorithm, I was able to place rooms in the template such that each room was padded out by its own 1-cell-wide corridor, and I ensured that no 3x3 panel in the template was entirely composed of corridor cells.  So, the output of the WFC algorithm then shares those constraints, along with the statistics for how often each 3x3 panel is expected to appear.  In particular, the output rooms are also padded by corridor cells, and no section of the output is empty space composed entirely of corridor cells.

From there, the postprocessing in DungeonLoader uses my DisjointSet implementation, along with a few helpful merging rules I'll detail below, to partition the map into regions of rooms + their corridor cell padding and properly rearrange the rooms split across the edges (again, due to WFC's toric wrapping).  The result is a dungeon with very particular consistent rules which guarantee players' ability to navigate around the outside of rooms and circumvent encounters if they choose to, and this dungeon can be regenerated on-the-fly according to the player's progression in the game.

##### Evidence

The template image:
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/generation_template.exr
Commit e8a6f9b: https://github.com/TicTakKing/ECS179_Group_Project/commit/e8a6f9bf6db84b1bcd112615023ddb90d482098d

The merge strategies I developed for the postprocess partitioning:
https://github.com/TicTakKing/ECS179_Group_Project/blob/7de906ed7fc09ca6d02f4a28aef0f3377c4f17f7/group-project/levels/dungeon/dungeon_loader.gd#L199-L247

And the multithreading commits:
https://github.com/TicTakKing/ECS179_Group_Project/commit/be0e5ae8f3ea732831cef71e17a2391118283e1a
https://github.com/TicTakKing/ECS179_Group_Project/commit/8dcbef93afff1bd04c422caf9b0aca47630cd676
https://github.com/TicTakKing/ECS179_Group_Project/commit/2ecf9c65361edfa3ce9fdad0a7ebe4c46808707f
https://github.com/TicTakKing/ECS179_Group_Project/commit/92fdcc4909b46701cfaa888ebb9cfed73e92ffa3

No AI was used in any of my commits.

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
