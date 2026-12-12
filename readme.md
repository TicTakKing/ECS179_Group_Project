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
- Trailer: [Gameplay Trailer](https://youtu.be/uy1sLGnFh8A)
- Press Kit: [Press Kit for Dungeon a Gogo](https://tictakking.github.io/ECS179_PressKit/)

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
  [archer](group-project/common/assets/characters/archer/sprite_sheets/LICENSE.txt) (colorswapped from original),
  [hero](group-project/common/assets/characters/hero/sprite_sheets/License.txt),
  [healer](group-project/common/assets/characters/healer/sprite_sheets/License.txt) (colorswapped from original),
  [mage](group-project/common/assets/characters/mage/sprite_sheets/License.txt)(colorswapped from original),
  [melee_enemy](group-project/common/assets/characters/melee_enemy/sprite_sheets/License.txt),
  [ranged_enemy](group-project/common/assets/characters/ranged_enemy/sprite_sheets/License.txt), and
  [spells_enemy](group-project/common/assets/characters/spells_enemy/sprite_sheets/License.txt).
  Boss animations were animated by hand by Macie, though the boss animations has some
  frames taken from the Craftpix sprite characters or the colorswapped versions (as it
  is a mimic/changeling character).
  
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

Work on this project was done with AI coding assistants. Every commit that had one carries
a `Co-Authored-By` trailer naming it (`Claude Opus 5`, `Gemini CLI`, or `Codex`), so

```
git log --format='%h %s%n  %(trailers:key=Co-Authored-By,valueonly)'
```

is the per-commit record, and the trailer is absent on commits written without one.

The course asks for disclosure inside the claim itself, so each claim below ends with a
**My contribution and assistance** block: what was used, what the author had to work out,
and what the author verified. Members who used an assistant outside their claims disclose
it in their own section.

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
  hero's last combat cell.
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
status and error recovery. Both problems came from watching someone play the Web build
rather than from reading the code, and both issues record what the player did against what
the screen told them. What the evidence shows is that those two failures are gone: it does
not show that nothing replaced them, because I have not put a second unfamiliar player in
front of the fixed build. [Side recognition](https://github.com/TicTakKing/ECS179_Group_Project/issues/130),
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

##### My contribution and assistance

Macie's blueprint and artwork set the HUD's layout and look. Vijit's `CombatManager`
supplies every number and refusal the panel displays, and Coen later extended the pip
calculation. Godot's `Theme` and `Control` anchoring do the styling and the fitting. The
commits above were written with an assistant: Codex on the side cues, the armed-target
highlight, the tooltips and the tutorial checklist; Gemini on the refusal-text wrapping and
the move onto `CombatManager`'s APIs; Claude on the movement overlay.

What I had to work out was where information goes. Costs, range and refusal text do not fit
on a 640x480 bar, so they live in a tooltip composed from the current actor and ability and
recomposed while it is open. An armed click on a visible enemy resolves to that fighter
instead of refusing, which is the change that closed #129. The HUD reads every rule from
`CombatManager` rather than keeping a copy, which is why `6a7200f` exists.

I verified it by running the Web build that produced #129 and #130, reproducing both from
the reports, and stepping each change through `ui/tests/state_rig.tscn`, which hosts the
real `main.tscn`. `theme_contract.tscn` is mine and fails if a Control needs a
`theme_override_*` to look right.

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

##### My contribution and assistance

Godot supplies the autoload, signal and shader machinery, the sprite sheets are Macie's and
the credited CraftPix set, and the `Billboard`/camera contracts were agreed with Vijit.
Claude wrote the `InputController` rewrite, the shadow-pass fix and both atlas commits;
Gemini wrote the gamepad routing and the lighting pass; Codex wrote the projected combat
sprites and the wall clipping.

Two diagnoses were mine and are the substance of this claim. Every quad drew all 48 idle
frames because a `sampler2D` handed an `AtlasTexture` binds the backing sheet and discards
the region, so the frame rectangle has to travel separately as a uniform. And the shadow
pass ran `vertex()` with light matrices rather than camera matrices, which is why the iso
stretch detached each sprite's shadow from its feet. I also chose the ownership model the
broker implements: one reader of `Input`, intent published instead of actions, context
taken from `GameManager`, and reference-counted lock reasons so two holders of the same
name cannot release each other.

I wrote `input_contract.gd` and `billboard_contract.gd` to hold those behaviors, and both
fail against the pre-fix code. The lock counting is the case I checked by hand as well,
since a rotation and a step can hold the same reason at once.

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
can do with the rest of the turn. #133 records the blocked and clear cases I built
against and checked. No playtest has recorded a player weighing that choice inside a
generated corridor, so the cover half of this claim rests on constructed cases rather than
on observed play. [Cover scenario](https://github.com/TicTakKing/ECS179_Group_Project/issues/133).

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
intact but makes the eventual loss unexplainable: a player who walks past all three and
then loses to the boss has no way to connect the two. Signal it in the opening and let
them proceed regardless. Or gate it, holding movement until all three are recruited. I
wrote the principle down first, on [#153](https://github.com/TicTakKing/ECS179_Group_Project/issues/153):
keep the fight route available for players who choose to go alone.

Forty-one minutes later I shipped the opposite. `d8d587c` held movement until every NPC
was recruited and hid their fight option while it held, which collapsed the spectrum this
claim is about down to a single point. The one thing I kept was an escape hatch: a
declined recruit stays on the map to talk to again, so the gate could not be failed
permanently. Dominic found the real problem by playing a full run and wrote it up in
[#179](https://github.com/TicTakKing/ECS179_Group_Project/pull/179): no normal run could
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

##### My contribution and assistance

Alex built the dungeon generator this reads, Dominic wrote the ranged rule in
`AbilityData.reaches()` and ran the simulated boss fights behind #50, and `PathGrid` is
his. Codex wrote all six commits above, including `d8d587c`.

The design calls were mine: one pillar with walkable routes around it on the prepared
board, carrying the generated floor's blocked cells into an in-place fight so the route the
player walked in becomes part of the decision, and the order the placement code tries
before it falls back to the arena. So was the gate, and it was wrong. I wrote the principle
on #153 and shipped its opposite 41 minutes later; the assistant implemented what I asked
and the contradiction was mine to catch. Dominic caught it by playing a full run.

I checked the blocked and clear cases recorded in #133 against the built encounters, and
the `F9` aggro-range overlay exists so I could see what the placement code had actually
done on a generated floor rather than infer it.

#### Competency claim 4: Interaction Loops (Mastery)
Vijit's `CombatManager` owns initiative, action and movement budgets, and the win and loss conditions. My work covers the feedback between the player's command and the next decision.

I replayed the command's path one cell at a time. The tween changes the node's rendered position
while the combat rules retain the destination cell already committed by the command.
The animation initially had to handle a move and a strike arriving in the same frame.
Sequencing them makes the walk finish before the swing and gives the impact a specific
beat. That is the feedback I use from the course's
[Juice reading](https://github.com/dr-jam/GameplayProgramming/blob/master/Juice.md).
When the next turn starts, the combat view frames and tracks that actor. The loop was
measured rather than assumed: Dominic's counter found 5 of 6 boss-fight turns beginning
while earlier animations were still playing, which is the failure case for this claim,
since feedback that arrives after the next decision is not feedback. His
[#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123) holds each turn until
its animation queue drains and `test_boss` keeps that count at zero. Dominic's playthrough
also establishes the premature turn-end failure and credits him with its fix. I have no
recorded observation of a player deliberately splitting movement around an attack, so that
case rests on my own play. [Playthrough](https://github.com/TicTakKing/ECS179_Group_Project/pull/179).
[Path playback](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/combat/combat_animator.gd#L405-L447), [Turn handoff](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/combat/combat_view.gd#L441-L448).

Taking an action, and the response:

- [`9ab791b`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9ab791bf36784b23f50287cb0ed0bdfed83c436e) shows the actual roll before the hit lands
- [`2c1c778`](https://github.com/TicTakKing/ECS179_Group_Project/commit/2c1c7782656852afa6340d67a1cae51065892f15) adds the hit flash, hitstop and floating numbers
- [`8868c91`](https://github.com/TicTakKing/ECS179_Group_Project/commit/8868c9163faa18e581d887ec164587802993255f) scales those numbers and their float distance with camera zoom
- [`4036e70`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4036e70b77c67d4009b7c3303c48f329b4f66234) queues the walk and the swing so a move and an attack in one resolution stop drawing on top of each other
- [`4b5b3d6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4b5b3d68cae6ca4e71409235ddb7611019e0ec1a) stops a potion picking an attack animation, which had the hero turn and swing at the ally being healed
- [`71625c1`](https://github.com/TicTakKing/ECS179_Group_Project/commit/71625c110b95da75bdf2fb8525eed1844ccc34c8) recovers from a stalled attack animation so one bad frame cannot block every later turn

##### My contribution and assistance

Vijit's `CombatManager` owns the rules and emits the events all of this reacts to, and
Dominic's #123 is the fix for turns starting under live animation. Claude wrote the
animation queue and the potion-animation fix, Gemini wrote the hit feedback and its zoom
scaling, and Codex wrote the roll display and the stall recovery.

The sequencing decisions were mine: a move and a strike arriving in one resolution play in
order rather than together, the hitstop is unscaled so it reads the same at any zoom, the
roll is shown before the damage lands instead of after, and the queue carries a timeout
because one stalled animation would otherwise block every later turn. That last one is the
decision I would defend: it is a guard against my own system, and `71625c1` exists because
a stalled frame did it.

I checked the ordering by driving fights through `state_rig.tscn` and watching a
move-and-attack resolution frame by frame, which is how `4b5b3d6` was found: a potion was
picking an attack animation, so the hero turned and swung at the ally being healed.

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

Neither defect was a conflict. Git merged both sides cleanly and produced a scene that
loads wrong: `load_steps` stayed at 9 while the merged scene listed ten resources, which
drops one silently at load, and three of Vijit's new sheets carried
`detect_3d/compress_to=1` because they predated the `importer_defaults` block. I found the
first by reading the merged scene against both parents, and `theme_contract.tscn` caught
the second. The lesson I took from the merge is the one I act on now: on a `.tscn` the
absence of a conflict is not evidence of a correct merge, because the format carries counts
that both sides can raise to the same number independently.

Before the merge I also gave up files rather than resolve them. Vijit's `#33` versions of
`ui/menus.gd`, `ui/menus.tscn` and `ui/dialogue/` stayed authoritative and mine were
deleted at `1ba0a97`, which is why PR #34 had four conflicts instead of a dozen.

I documented the input ownership rules in our shared interface file. Vijit started that
document, and Dominic documented the encounter data his systems consume. My local
`SPEC.md` is a work queue.
[Shared interface amendments](https://github.com/TicTakKing/ECS179_Group_Project/blob/63fdd5fbcb09853be519f0757c55bea6c4db4cd0/group-project/common/scripts/SHARED_INTERFACES.md#L30-L45)

##### Evidence

- [PR #34](https://github.com/TicTakKing/ECS179_Group_Project/pull/34) is the integration itself: the review structure, the four resolved conflicts, and the outcome
- [`1ba0a97`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1ba0a97) stands my UI files down so Vijit's `#33` versions stay authoritative
- [`9fce88a`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9fce88a27163c86ed5b3f44ea978821f3d670286) is the merge resolution and the two defects git did not flag
- [`6a7200f`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6a7200f7d14110fb1a2a96179fc7607da8ac0cd2) finishes the job in `#78`, moving the HUD onto Vijit's APIs and deduplicating the UI sheets and font
- [PR #113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113) is the festival integration, where Dominic raised three line comments and all three were changed the same afternoon in [`52e8a11`](https://github.com/TicTakKing/ECS179_Group_Project/commit/52e8a11)

##### My contribution and assistance

Claude produced the merge-resolution commit `9fce88a`, and Codex produced `52e8a11`, the
three changes from Dominic's review of #113. Vijit started `SHARED_INTERFACES.md` and
Dominic documented the encounter data his systems consume.

The choices were mine, and they are what this claim is about. I closed the #40-#43 stack in
favor of one integration PR, asked that Vijit's `#33` land first so the shared-scene
conflict landed in my branch rather than his, resolved all four conflicts additively with
nothing of Vijit's changed, and stood my own `ui/menus.gd`, `ui/menus.tscn` and
`ui/dialogue/` down at `1ba0a97`. An assistant can resolve a conflict; it cannot decide
whose version is authoritative.

What I verified is the part git did not report. I read the merged `main.tscn` against both
parents and found `load_steps` still at 9 for ten resources, and `theme_contract.tscn`
caught three sheets carrying `detect_3d/compress_to=1`. Neither was a conflict, which is
the lesson I now work from on scene files.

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

##### My contribution and assistance

Claude wrote the measurement rewrite in `44151c5`. Codex audited the evidence links in this
section and edited these drafts. Godot's `get_viewport().get_texture().get_image()` is what
the windowed probe reads.

The diagnosis was mine and is the whole of the claim. The old `_check_tiles()` counted
screen-edge pixels against the floor art, so it could fail on a correct pitch and pass on a
wrong one, which is why a measurement fault looked like a rendering regression. Replacing
the art-dependent count with alternating floor and void cells, sampling the background from
a known hole, and deriving pitch from scanline transitions is what separated the two, and
#67 records the old 19x13 against the true 20x15.

I wrote the synthetic-row check because I wanted the scan arithmetic testable without a
window: feed it rows, drop both edge pixels, and the pitch and cell count survive. The
suites are mine and they run from the command line; 24 pass headless. The windowed probe is
the part `44151c5` left pending.

## Coen King

**GitHub:** `TicTakKing`

### Main Role

Technical Producer

### Sub-Role

Press Kit and Trailer

### Competency Claims

#### Competency Claim: Versioning and Team Development (Mastery)

##### Claim

As the team's Producer I kept `main` and `dev` mergeable for six people working in the same files. I set up the branch structure at the start, merged each week's work into `dev`, and promoted `dev` to `main` only when it was playable.

##### Technical Approach

- **Branches from day one.** The first commit on the project is the folder structure ([`9c89054`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9c89054), PR [#1](https://github.com/TicTakKing/ECS179_Group_Project/pull/1)). Each person then worked on their own branch and opened pull requests into `dev`.
- **Two-step promotion.** Work reached `main` only through `dev`: [#19](https://github.com/TicTakKing/ECS179_Group_Project/pull/19), [#31](https://github.com/TicTakKing/ECS179_Group_Project/pull/31), [#44](https://github.com/TicTakKing/ECS179_Group_Project/pull/44) and [#205](https://github.com/TicTakKing/ECS179_Group_Project/pull/205), "Updating main with playable build".
- **Merge conflicts resolved with the reason written down.** When the grid system met the combat rules, the merge commit lists each conflicted file and what was kept and why ([`1218afc`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1218afc)). The same goes for [`7225006`](https://github.com/TicTakKing/ECS179_Group_Project/commit/7225006), which kept `dev`'s `world.tscn` because Macie's copy was an editor re-save.
- **Stacked and combined branches.** Before #221, #223 and #224 landed alongside #225, I merged them into `Coco` together ([`ffc6035`](https://github.com/TicTakKing/ECS179_Group_Project/commit/ffc6035), [`45369f7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/45369f7), [`e032841`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e032841), [`7374f5d`](https://github.com/TicTakKing/ECS179_Group_Project/commit/7374f5d)) and ran every suite on the result before merging. The [#221 comment](https://github.com/TicTakKing/ECS179_Group_Project/pull/221#issuecomment-7539252158) reports that run.

##### Development and Iteration

I merged 67 pull requests and branch merges (`git log --merges --author="Coen King"`), from the first scene-tree merge on Oct 28 to the Dec 11 stalemate fix ([#240](https://github.com/TicTakKing/ECS179_Group_Project/pull/240)). When a branch predated work that was already in `dev`, I asked its author to bring it up to date before I merged, as with Logan's combat view ([#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7434264266)). Throughout the project, we never had a stability issue with `main`.

##### Testing and Evaluation

I ran the suites and contracts before merging, and the review comments say so ([#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7434264266): "All 26 tests pass after resolving the conflicts"; [#95](https://github.com/TicTakKing/ECS179_Group_Project/pull/95#issuecomment-7450606927): "All 34 headless runs pass"). Because of our testing, a failing build was never pushed to `main`.

##### Your Contribution

From the start of the project, I determined the structure of our team's GitHub repository. I maintained team meetings and kept notes of them in the [meetings folder](https://drive.google.com/drive/folders/1R-49tIK7xJ-RCD4fi87c4qfV0qyr7C7t?usp=drive_link), and I maintained stable `dev` and `main` branches. For each PR that came in, I merged it into my own test branches and ran the test suite. If it worked I signed off, and if not, I sent a comment with the changes necessary. I maintained design documents, namely the [combat description](https://docs.google.com/document/d/1OQqv1fAhPPZ0U1JSsOZHyGeon7BMGX1PKFctezd-6aw/edit?usp=sharing). I attended office hours at the start of the quarter to ensure that my team maintained encapsulation in both our file structure and scene tree.

##### Supporting Evidence

- Repository structure and promotion to `main`: [`9c89054`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9c89054), PRs [#19](https://github.com/TicTakKing/ECS179_Group_Project/pull/19), [#31](https://github.com/TicTakKing/ECS179_Group_Project/pull/31), [#44](https://github.com/TicTakKing/ECS179_Group_Project/pull/44) and [#205](https://github.com/TicTakKing/ECS179_Group_Project/pull/205).
- Conflict resolutions written into merge messages: [`1218afc`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1218afc), [`7225006`](https://github.com/TicTakKing/ECS179_Group_Project/commit/7225006), [`7374f5d`](https://github.com/TicTakKing/ECS179_Group_Project/commit/7374f5d).
- Test merges before signing off: [`ffc6035`](https://github.com/TicTakKing/ECS179_Group_Project/commit/ffc6035), [`45369f7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/45369f7), [`e032841`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e032841), [`7374f5d`](https://github.com/TicTakKing/ECS179_Group_Project/commit/7374f5d), and the [#221 test report](https://github.com/TicTakKing/ECS179_Group_Project/pull/221#issuecomment-7539252158).
- Sign-offs: [#207](https://github.com/TicTakKing/ECS179_Group_Project/pull/207) (approved) and [#95](https://github.com/TicTakKing/ECS179_Group_Project/pull/95#issuecomment-7453963330) ("Looks good!").
- Changes requested: [#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33) (a review and an inline comment on the pause menu, with a screenshot), [#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7434264266) (which also gave the merge order and the conflicting files against #48 and #59), [#95](https://github.com/TicTakKing/ECS179_Group_Project/pull/95#issuecomment-7450606927) (lighting too bright) and [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223).
- Team notes and design documents: the [meetings folder](https://drive.google.com/drive/folders/1R-49tIK7xJ-RCD4fi87c4qfV0qyr7C7t?usp=drive_link) and the [combat description](https://docs.google.com/document/d/1OQqv1fAhPPZ0U1JSsOZHyGeon7BMGX1PKFctezd-6aw/edit?usp=sharing).

---

#### Competency Claim: Code Standards and Review (Mastery)

##### Claim

As technical producer I reviewed every kind of change that came to me (art, lighting, UI, AI and camera) by running it, and I reported what I found as specific, reproducible problems. I also held my own code to the standard I asked of others: one shared interface document, and a contract test for each rule.

##### Technical Approach

- **Review by running the branch.** On [#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7434264266) I tested the merged result and listed seven numbered bugs with steps (for example, "Press F1 while the Hero is walking: cursor, confirm and zoom stay dead for the whole fight"), the docs that were out of date, and the exact files that would conflict.
- **Separating "block" from "note".** On [#95](https://github.com/TicTakKing/ECS179_Group_Project/pull/95#issuecomment-7450606927) I flagged that the lighting change was bigger than its description (ambient 0.18 to 0.4, filmic tonemap, fog) and asked for a team look first. That review also turned up the billboard shadow bug ([#101](https://github.com/TicTakKing/ECS179_Group_Project/issues/101)). A [second comment](https://github.com/TicTakKing/ECS179_Group_Project/pull/95#issuecomment-7453963330) approved the PR and filed the sprite-flash bug it exposed as its own issue ([#112](https://github.com/TicTakKing/ECS179_Group_Project/issues/112)) so it wouldn't block the merge.
- **Design review, not only bug review.** On [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48) I answered the author's open design questions, and on [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223) I explained that a changed day/night start was intentional, so the test should follow the design rather than the other way round.
- **Shared standards.** [`SHARED_INTERFACES.md`](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/common/scripts/SHARED_INTERFACES.md) was the single place each person's public API was written down. My grid commit updated it in the same change as the code ([`9d81099`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9d81099)).

##### Development and Iteration

Reviews went both ways. Dominic reviewed my large camera PR [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225) three times and found three contracts that passed on `dev` but failed on my branch, and I updated the code and tests on the same branch before it merged. He reviewed Endless mode ([#234](https://github.com/TicTakKing/ECS179_Group_Project/pull/234)) twice, finding a code bug, a stale test and a merge conflict with the settings menu. Ultimately our changes reached parity and some failing tests were updated to match the changes.

##### Testing and Evaluation

My own PRs ship with tests: tests for new features ([`f8fa4ff`](https://github.com/TicTakKing/ECS179_Group_Project/commit/f8fa4ff)), the XP and feat flows ([`3915522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3915522)), and a 764-line expansion of `test_flow_runner.gd` ([`86c72f8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/86c72f8)). The feat and ability READMEs and the [EDITOR_GUIDE](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/combat/EDITOR_GUIDE.md) ([`3e450b7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3e450b7)) exist so a teammate can add a feat without asking me.

##### Your Contribution

For each PR, I created a test branch, ran the full test suite, read through the commits, and made comparisons across PRs to ensure there were as few merge conflicts as possible. Since we were using AI for many of the feature implementations, I made sure that each change matched the design of our game, determining what changes actually had to happen. Additionally, I pair programmed and reviewed with Macie to ensure that CharacterVisuals functioned exactly as intended.

The review reports on #63, #95 and #221 were drafted with Claude, which ran the test suites and analyzed the results. I chose what to post and what blocked a merge.

##### Supporting Evidence

- Reviews I gave: [#33](https://github.com/TicTakKing/ECS179_Group_Project/pull/33), [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48), [#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7434264266), [#95 (change request)](https://github.com/TicTakKing/ECS179_Group_Project/pull/95#issuecomment-7450606927), [#95 (approval)](https://github.com/TicTakKing/ECS179_Group_Project/pull/95#issuecomment-7453963330), [#207 (approval)](https://github.com/TicTakKing/ECS179_Group_Project/pull/207), [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223).
- Reviews I received: [#218](https://github.com/TicTakKing/ECS179_Group_Project/pull/218), [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225), [#234](https://github.com/TicTakKing/ECS179_Group_Project/pull/234).
- Test branch, full suite and comparison across PRs: the test merges and [#221 test report](https://github.com/TicTakKing/ECS179_Group_Project/pull/221#issuecomment-7539252158) listed under Versioning, and [#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7434264266)'s conflict list.
- Changes checked against the design: [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223) (the test follows the intended night start, not the reverse), [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48) (answering the author's design questions) and [#95](https://github.com/TicTakKing/ECS179_Group_Project/pull/95) (asking for a team look at the lighting before merging).
- Work with Macie on CharacterVisuals: [`7225006`](https://github.com/TicTakKing/ECS179_Group_Project/commit/7225006) (her visuals from #102 merged into `Coco`), [#109](https://github.com/TicTakKing/ECS179_Group_Project/pull/109) ("Character Visuals from #102 merged onto dev with fixes"), [`4c747b2`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4c747b2) (import fixes for hero spritesheets), [`8afa07c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/8afa07c) ("Merge origin/Macie into Coco, PR215, for slight edits"), [`42d3729`](https://github.com/TicTakKing/ECS179_Group_Project/commit/42d3729) (boss animations integrated), [`feb38f9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/feb38f9) (a change to `character_visuals.gd`), and my merges of [#204](https://github.com/TicTakKing/ECS179_Group_Project/pull/204) and [#215](https://github.com/TicTakKing/ECS179_Group_Project/pull/215).

---

#### Competency Claim: System Interrelations (Mastery)

##### Claim

I designed the grid that three other systems stand on, and later built a chain of systems where each one changes the others' results on purpose: XP leads to level-ups, level-ups offer abilities and feats, feats react to status effects, and statuses depend on an ability's element.

##### Technical Approach

- **One source of truth for the map.** `GridModel` holds each cell's terrain and who occupies it, so rendering, pathfinding, input and combat stop keeping their own copies ([`9d81099`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9d81099), [`grid_model.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/levels/grid/grid_model.gd)). Dungeon generation reaches it through one hand-off, `GridModel.from_dungeon_data()`, called from `TileController` when `EventBus.dungeon_loaded` fires. Combat's area-of-effect checks and the lighting and wall-occlusion code read the same model.
- **One pathfinder, not two.** Pathfinder once kept its own A* beside Dominic's `PathGrid`. I routed it through `PathGrid`, so combat, AI and exploration share one algorithm and the interface stayed the same ([`e07e5d8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e07e5d8), [`a101380`](https://github.com/TicTakKing/ECS179_Group_Project/commit/a101380)).
- **Node tree and encapsulation up front.** The scene tree was in place before anyone's feature work: [`9c89054`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9c89054), [`5473283`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5473283), [`eb26e23`](https://github.com/TicTakKing/ECS179_Group_Project/commit/eb26e23), [`bc82ac9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/bc82ac9) (PRs [#1](https://github.com/TicTakKing/ECS179_Group_Project/pull/1), [#5](https://github.com/TicTakKing/ECS179_Group_Project/pull/5), [#6](https://github.com/TicTakKing/ECS179_Group_Project/pull/6)). Each part talks to the others through `EventBus` signals and the documented interfaces.
- **XP, abilities, feats, statuses.**
  - Winning a fight shares XP between the party; levels 2, 3 and 4 need 25, 65 and 130 XP ([`3915522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3915522), [abilities README](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/combat/abilities/README.md)).
  - Each level-up offers three cards from the class's pool. Levels 2 and 4 offer abilities, and level 3 offers feats ([feats README](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/combat/feats/README.md)).
  - Abilities carry statuses, and a status only applies if its element matches the ability's ([`6e2be7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6e2be7c), [`17de8bc`](https://github.com/TicTakKing/ECS179_Group_Project/commit/17de8bc)).
  - Feats hook into that pipeline in a fixed order: roll, damage, status, `after_hit`, `on_hit_taken`, `on_knockout`. So Shatter fires on a Freezing enemy, Contagion spreads Poison on a knockout, Stunner raises the Stun chance through `modify_status_chance`, and Opportunist punishes any status. Taking Ray of Frost makes Shatter likelier to be offered ([`6f104b6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6f104b6)).
  - Damage that bypasses an ability (poison ticks, a feat's own splash) runs no hooks, so feats can't trigger each other in a loop.

##### Development and Iteration

The grid changed twice after the first version: the stand-alone sandbox and overlay were removed until the combat UI needed them ([`88663b0`](https://github.com/TicTakKing/ECS179_Group_Project/commit/88663b0)), and the duplicate A* was folded away ([`e07e5d8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e07e5d8)). The abilities were extended in a second batch ([`ecbdd2e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/ecbdd2e): Ace, Scavenger, Stunner, Bleed, Saving Grace), then tuned ([`26a45d9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/26a45d9), [`5a1f6b5`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5a1f6b5)). Endless mode reused the whole chain: enemies take the same level-up pools, limited to the three +1 stat feats so the AI never has to value a hidden bonus ([`f46601b`](https://github.com/TicTakKing/ECS179_Group_Project/commit/f46601b), [`dbeb349`](https://github.com/TicTakKing/ECS179_Group_Project/commit/dbeb349)).

##### Testing and Evaluation

[`grid_contract`](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/common/tests/grid_contract.gd) (46 headless checks when it landed) covers terrain, occupants, area queries and the dungeon hand-off. The XP, level-up, feat and status behavior is covered in `test_flow_runner.gd` ([`3915522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3915522) +87 lines, [`ecbdd2e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/ecbdd2e) +218, [`86c72f8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/86c72f8) +764).

##### Your Contribution

Out of all the competencies, this was the one I'm most proud of. Our team created a top-down 2D dungeon crawler, but did so using 3D rendering. For this to work, we needed a shared model of where everything is on the map. Logan's `IsoMetrics` turns a cell into a position in 3D space, and the grid is the cell-space model built on top of it. The grid system connects across the InputController, dungeon generation, combat, rendering, and underpins enemy AI. Creating this allowed our game to start intertwining all of these systems. Additionally, after playtesting, I noticed that our game was lacking in incentive for combat, so I created the interrelating systems of Abilities, Feats, and Status effects. I designed a [number of abilities](https://docs.google.com/document/d/18B8FTPFc1VSnlcMmOnr2n7aFIkyN9VBWUjEbj7xpFwU/edit?usp=drive_link), and balanced even more.

AI Disclosure for GridModel: When creating the GridModel, it was my first time ever using Claude Code, and I found that it could do almost all the work. This somewhat terrified me and I developed a strategy of creating design documents and having it develop guides instead of writing directly into the project. Most of the grid system was conceptualized by me, but the code structure was mostly Claude.

##### Supporting Evidence

- The grid connects across the systems named above:
  - Input: `CellCursor.bind_input()` turns `InputController`'s raw cell intents into `EventBus.cell_clicked` ([`cell_cursor.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/levels/grid/cell_cursor.gd)).
  - Dungeon generation: `TileController` builds the grid with `GridModel.from_dungeon_data()` when `EventBus.dungeon_loaded` fires, and `SHARED_INTERFACES.md` lists it as "Alex procgen: `DungeonData` → `load_dungeon` → `TileController` rebuilds the grid".
  - Combat: `Pathfinder` (over the grid) serves `MoveCommand`, and `cells_in_area()` and `occupants_in()` ([`grid_model.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/levels/grid/grid_model.gd)) resolve area abilities.
  - Rendering: `GridRenderer` draws the model, and `build_occluder_image()` feeds wall occlusion.
  - Enemy AI: [`a101380`](https://github.com/TicTakKing/ECS179_Group_Project/commit/a101380) makes the enemy walk real `Pathfinder` routes.
- Grid: [`9d81099`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9d81099), [`e07e5d8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e07e5d8), [`a101380`](https://github.com/TicTakKing/ECS179_Group_Project/commit/a101380), [`1218afc`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1218afc). Node tree: [`9c89054`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9c89054), [`bc82ac9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/bc82ac9).
- Abilities, feats and statuses: 27 of the 37 ability files were first added in my commits; the rest are Dominic's and Vijit's. The ability and status effect data classes began as Dominic's (`08aaa7b`) and Vijit's (`2fc5e34`) stubs. I added the status resources, the feats, the XP flow and elements: [`6e2be7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6e2be7c), [`6f104b6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6f104b6), [`3915522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3915522), [`ecbdd2e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/ecbdd2e), [`17de8bc`](https://github.com/TicTakKing/ECS179_Group_Project/commit/17de8bc).
- Balancing: [`3e450b7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3e450b7) (Hold Person, Shield Bash), [`26a45d9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/26a45d9) (Scavenger), [`5a1f6b5`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5a1f6b5) (Saving Grace), and the READMEs that record the numbers.
- [Abilities design document](https://docs.google.com/document/d/18B8FTPFc1VSnlcMmOnr2n7aFIkyN9VBWUjEbj7xpFwU/edit?usp=drive_link).

---

#### Competency Claim: Debugging and Testing (Mastery)

##### Claim

I found bugs by playing and by running the whole suite on every merge, and I reported them with enough detail for someone else to reproduce and fix them. I also fixed the ones in my own systems and wrote tests that fail on the old behavior.

##### Technical Approach

- **Bugs found by testing the merged result, filed with steps.** [#101](https://github.com/TicTakKing/ECS179_Group_Project/issues/101) (billboard shadows offset from the sprites), [#112](https://github.com/TicTakKing/ECS179_Group_Project/issues/112) (a one-frame sprite flash when a fighter stops), [#180](https://github.com/TicTakKing/ECS179_Group_Project/issues/180) (spending all movement ends the turn with an action left), [#203](https://github.com/TicTakKing/ECS179_Group_Project/issues/203) (sprites face the wrong way after camera rotation) and [#181](https://github.com/TicTakKing/ECS179_Group_Project/issues/181) (up-facing idle loops three times too fast). #180 was fixed by Dominic in [#179](https://github.com/TicTakKing/ECS179_Group_Project/pull/179) with a contract test, and I fixed #203 myself in [`feb38f9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/feb38f9).
- **Cross-branch failures traced to a cause.** On [#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7434264266) I listed seven bugs with steps, including one that came from a PR already in `dev`. On [#95](https://github.com/TicTakKing/ECS179_Group_Project/pull/95#issuecomment-7450606927) the review found that a "no re-deal" comment in the code was false, since `UnitMover._face()` restarted the animation on every step, and gave the walk-cycle frames as proof.
- **Flaky tests, not just failing ones.** Running `world_entities_contract` nine times on `dev`, and on `dev` merged with #221, #223 and #224, showed it failing 1 run in 9 only with the PRs applied. The cause was that per-turn joins pulled the idle hostile into a fight before the test's assertion. I fixed the fixture ([`05f82eb`](https://github.com/TicTakKing/ECS179_Group_Project/commit/05f82eb); [#221 comment](https://github.com/TicTakKing/ECS179_Group_Project/pull/221#issuecomment-7539252158)).
- **My own fixes.** Combat opening in the debug world ([`22aa360`](https://github.com/TicTakKing/ECS179_Group_Project/commit/22aa360)), NPCs stuck in hallways ([`b3c0f94`](https://github.com/TicTakKing/ECS179_Group_Project/commit/b3c0f94)), a wall-occlusion bug ([`747a429`](https://github.com/TicTakKing/ECS179_Group_Project/commit/747a429)), death animations that didn't follow the camera ([`1ca7a0d`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1ca7a0d)), and a startup error ([`ee9e91d`](https://github.com/TicTakKing/ECS179_Group_Project/commit/ee9e91d)).

##### Development and Iteration

As an example ([`747a429`](https://github.com/TicTakKing/ECS179_Group_Project/commit/747a429)), I fixed a bug that caused character sprites to render partly invisible when standing next to walls with torches. Additionally, there was a bug causing sprites to exist on top of walls in combat mode, and as a fix, I developed a shader which occluded the sprites, but highlighted them behind the wall as well ([`5121c07`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5121c07)).

##### Testing and Evaluation

New features ship with tests ([`f8fa4ff`](https://github.com/TicTakKing/ECS179_Group_Project/commit/f8fa4ff), [`86c72f8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/86c72f8), and [`3097185`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3097185) for the dialogue editor), and [`group-project/tests/TESTING.md`](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/tests/TESTING.md) says how to run them. The reports on #63, #95 and #221 were drafted with Claude running the suites; the runs are real, and I decided what to post.

##### Your Contribution

I developed a process for reviewing PRs. I began by creating temporary branches for each PR, testing them together, and regression testing for anything that broke intermittently. I used Claude to run test suites and analyze the results that came back, then delved into the code to locate any issues. Additionally, I spent hours rigorously playtesting to find issues. There was one problem that came up during the playtest. A player somehow managed to find their way into our debug test arena. I spent a long time searching for how it happened, eventually discovering that our combat start had a fallback when no space existed in the dungeon, placing the characters in the combat scene instead.

##### Supporting Evidence

- The debug-arena fix: [`22aa360`](https://github.com/TicTakKing/ECS179_Group_Project/commit/22aa360). It tries to place a fight on the dungeon floor in two orders, falls back to the arena only if both fail (`_place_fight` in [`world_entities.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/levels/world_entities.gd)), and adds 85 lines to `world_entities_contract` so the case stays tested. [`212461c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/212461c) ("dialog combat now starts in dungeon") closes the same hole for conversations that turn into fights.
- The occlusion fixes: [`747a429`](https://github.com/TicTakKing/ECS179_Group_Project/commit/747a429) corrects the occlusion anchor's pixel-to-world conversion in `exploration_character.gd`, and [`5121c07`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5121c07) adds the silhouette shader (`wall_occlusion.gd`, `wall_occlusion.gdshaderinc`, `combat_sprite.gdshader`) with tests in `combat_hud_contract` and `world_entities_contract`.
- Temporary branches and regression testing: the [#221 test report](https://github.com/TicTakKing/ECS179_Group_Project/pull/221#issuecomment-7539252158) (one failure in nine runs, and a second flaky failure it flagged separately) and [`05f82eb`](https://github.com/TicTakKing/ECS179_Group_Project/commit/05f82eb).
- Merge-time bug reports: [#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7434264266), [#95](https://github.com/TicTakKing/ECS179_Group_Project/pull/95#issuecomment-7450606927), [#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221#issuecomment-7539252158).
- Issues from playtesting: [#101](https://github.com/TicTakKing/ECS179_Group_Project/issues/101), [#112](https://github.com/TicTakKing/ECS179_Group_Project/issues/112), [#180](https://github.com/TicTakKing/ECS179_Group_Project/issues/180), [#181](https://github.com/TicTakKing/ECS179_Group_Project/issues/181), [#203](https://github.com/TicTakKing/ECS179_Group_Project/issues/203).
- Other fixes: [`b3c0f94`](https://github.com/TicTakKing/ECS179_Group_Project/commit/b3c0f94), [`1ca7a0d`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1ca7a0d), [`ee9e91d`](https://github.com/TicTakKing/ECS179_Group_Project/commit/ee9e91d).

---

#### Competency Claim: Evaluation and Iteration (Mastery)

##### Claim

During the playtest session, I spoke with some players about their experience: what they enjoyed and what they would change. Some told me that the technical aspects were interesting, but the gameplay wasn't there. I realized this was a serious design problem. I began brainstorming ways to incentivize combat. I fixed issues that detracted from gameplay. I created an intertwined system of leveling and gaining abilities, and developed an entirely new game mode. Afterwards, I had my family playtest the game. They loved the gameplay, but noticed that the tutorial and descriptions were difficult to read. So I went back and changed the font to something more legible. For this reason, I believe I deserve Mastery in Evaluation and Iteration.

##### Technical Approach

- **Playtest, then change.** Playtesters were annoyed that the hero was deselected after every combat and dialogue. I made the hero selected by default, removed the tutorial's "select the hero" step, let the player select and move a follower, and fixed followers sticking in 1-wide hallways ([#218](https://github.com/TicTakKing/ECS179_Group_Project/pull/218), [`c5d55f2`](https://github.com/TicTakKing/ECS179_Group_Project/commit/c5d55f2), [`b3c0f94`](https://github.com/TicTakKing/ECS179_Group_Project/commit/b3c0f94)). Camera and click feedback went into [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225): clicking a character's head picks it, and fighters behind walls show as silhouettes.
- **A reason to fight.** XP, level-ups, new abilities and feats gave combat a reward ([`3915522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3915522), [`6e2be7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6e2be7c), [`6f104b6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6f104b6)), and a [popup that explains each status](https://github.com/TicTakKing/ECS179_Group_Project/commit/a01b662) was added later.

##### Development and Iteration

The XP system went through at least three tuning passes after it shipped: Hold Person and Shield Bash made better ([`3e450b7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3e450b7)), Scavenger rebalanced ([`26a45d9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/26a45d9)), and Saving Grace rebalanced with its tests updated ([`5a1f6b5`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5a1f6b5)). Combat's opening spacing was changed twice ([`83d9f0e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/83d9f0e), [`d18cd52`](https://github.com/TicTakKing/ECS179_Group_Project/commit/d18cd52)), and the Endless mode idea ([#226](https://github.com/TicTakKing/ECS179_Group_Project/issues/226)) became a shipped mode with enemy scaling ([#234](https://github.com/TicTakKing/ECS179_Group_Project/pull/234)).

##### Testing and Evaluation

The playtest session introduced two main issues: game feel, and gameplay loop. These are not simply aesthetic changes; each of these required design decisions and re-evaluation. I didn't have access to the same playtesters who had issues, so after designing fixes, altering incentive structures, and designing new gameplay loops, I had my family playtest the game. They came back with more issues, so after fixing, I had them play again. As this was their second time playing, they knew what to do, and found it genuinely enjoyable.

##### Your Contribution

I solved design problems with the game that came up during playtesting, by brainstorming changes that were necessary, drafting a design document, and working with Claude Code to implement the changes.

##### Supporting Evidence

- Leveling and abilities: [`3915522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3915522), [`6e2be7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6e2be7c), [`6f104b6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6f104b6).
- Issues that detracted from gameplay: [#218](https://github.com/TicTakKing/ECS179_Group_Project/pull/218) (hero stays selected), [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225), [`22aa360`](https://github.com/TicTakKing/ECS179_Group_Project/commit/22aa360) (fights no longer fall back to the arena), [`83d9f0e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/83d9f0e) and [`d18cd52`](https://github.com/TicTakKing/ECS179_Group_Project/commit/d18cd52) (combat opening spacing), [`74e1568`](https://github.com/TicTakKing/ECS179_Group_Project/commit/74e1568) (text wrapping on pause panels).
- New game mode: [#226](https://github.com/TicTakKing/ECS179_Group_Project/issues/226) (the idea), [`17de8bc`](https://github.com/TicTakKing/ECS179_Group_Project/commit/17de8bc), [`f46601b`](https://github.com/TicTakKing/ECS179_Group_Project/commit/f46601b), [`dbeb349`](https://github.com/TicTakKing/ECS179_Group_Project/commit/dbeb349), [#234](https://github.com/TicTakKing/ECS179_Group_Project/pull/234).
- Legibility: [`29129e9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/29129e9) ("Updated Game Font", Dec 9) replaces `simplified_gothic.otf` with `glyphstate_micro` across the theme, menus and party panel, with its license, and [`a01b662`](https://github.com/TicTakKing/ECS179_Group_Project/commit/a01b662) adds the status pop-up that explains each effect.
- Tuning: [`3e450b7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3e450b7), [`26a45d9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/26a45d9), [`5a1f6b5`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5a1f6b5).

---

#### Competency Claim: Game Design Reasoning (Mastery)

##### Claim

After the playtest the team needed something to push players into combat. I built a connected set of systems to do it, each one there because the one before it needed it, and I can say why each exists.

##### Technical Approach

- **XP alone is empty.** A level-up with nothing to pick is a number going up, so it needed abilities to unlock. Level-ups offer three cards from the class's pool, so each of four classes has a different sequence of choices ([`3915522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3915522), [`6e2be7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6e2be7c)).
- **Abilities alone are thin.** New abilities mostly changed numbers, so feats were added to change how abilities play. Feats are offered at level 3 and are weighted by tags to match what the player already picked, so builds form on their own ([`6f104b6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6f104b6), [feats README](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/combat/feats/README.md)).
- **Statuses give feats something to react to.** Several feats only work off a status (Shatter on Freezing, Contagion on Poison, Opportunist on any status), and elements keep statuses tied to the abilities that fit them ([`6e2be7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6e2be7c), [`17de8bc`](https://github.com/TicTakKing/ECS179_Group_Project/commit/17de8bc)).
- **XP sources chosen on purpose.** Fighting an NPC is worth 75 XP, which makes "recruit or fight" a real choice. The boss gives no XP, and recruits join with a quarter of the lowest member's XP so they aren't left behind ([abilities README](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/combat/abilities/README.md)).
- **Endless mode as the follow-on.** The title-screen mode was a suggestion in [#226](https://github.com/TicTakKing/ECS179_Group_Project/issues/226), and it gives the build systems somewhere to matter: every number lives in one resource (`endless_config.tres`) so balance is one file ([#234](https://github.com/TicTakKing/ECS179_Group_Project/pull/234)).

##### Development and Iteration

See the tuning passes under Evaluation and Iteration. One of the most iterative processes was finding the correct health increase rate in endless mode. At one point I developed a hit dice system, and scrapped it because heroes were growing in HP faster than enemy numbers grew.

##### Testing and Evaluation

At the start, I created a number of abilities and used the status effect stub to add statuses. I adjusted game feel by adding status proc messages. I spent hours playtesting and checking balances. I found issues with existing abilities, created new abilities, tested them, and tested again.

##### Your Contribution

I came up with the designs for most abilities. I took some straight from D&D, but had to balance the dice numbers since our game has a far different leveling scheme. I drafted design docs, and followed them to implement code. Overall, I decided which structures to use, how scripts should relate, and what abilities should do. Syntax was created by Claude, but the design decisions were mine.

##### Supporting Evidence

- XP, abilities, feats and statuses: [`3915522`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3915522), [`6e2be7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6e2be7c), [`6f104b6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6f104b6), [`ecbdd2e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/ecbdd2e).
- [Abilities README](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/combat/abilities/README.md) and [feats README](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/combat/feats/README.md).
- Abilities and the status effect stub: the stub is Vijit's (`2fc5e34`) and the ability data class is Dominic's (`08aaa7b`). I added 27 ability files and the status effects in [`6e2be7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6e2be7c) and [`ecbdd2e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/ecbdd2e).
- Status proc messages: [`a01b662`](https://github.com/TicTakKing/ECS179_Group_Project/commit/a01b662) ("Added Status pop-up": `hit_feedback.gd` and a line on every status resource).
- Abilities taken from D&D and rebalanced: Hold Person, Hunter's Mark, Misty Step, Shield of Faith, Bless, Hex, Ray of Frost, Poison Spray and Gust of Wind, with balance passes in [`3e450b7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3e450b7), [`26a45d9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/26a45d9) and [`5a1f6b5`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5a1f6b5).
- Design documents: the [abilities design document](https://docs.google.com/document/d/18B8FTPFc1VSnlcMmOnr2n7aFIkyN9VBWUjEbj7xpFwU/edit?usp=drive_link) and the in-repo [EDITOR_GUIDE](https://github.com/TicTakKing/ECS179_Group_Project/blob/main/group-project/combat/EDITOR_GUIDE.md) ([`3e450b7`](https://github.com/TicTakKing/ECS179_Group_Project/commit/3e450b7)).

---

#### AI Disclosure

In the creation of a majority of my scripts, I used Claude Code to generate complete implementation guides based on my work. The reason many of my commits don't have the "Co-authored by Claude Code" signal is because I did not have it write anything into the engine. It created the syntax for code and explained how to fix certain issues in engine, but nearly everything was placed or written in by hand so that I understand where it went and what it was doing.

Seven of my commits do carry the Claude `Co-Authored-By` trailer: the grid and pathfinder work ([`9d81099`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9d81099), [`47ec3d6`](https://github.com/TicTakKing/ECS179_Group_Project/commit/47ec3d6), [`88663b0`](https://github.com/TicTakKing/ECS179_Group_Project/commit/88663b0), [`e07e5d8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e07e5d8), [`a101380`](https://github.com/TicTakKing/ECS179_Group_Project/commit/a101380)), [`feb38f9`](https://github.com/TicTakKing/ECS179_Group_Project/commit/feb38f9) and [`05f82eb`](https://github.com/TicTakKing/ECS179_Group_Project/commit/05f82eb). The grid is described under System Interrelations. The descriptions of most PRs were written by Claude from my changes.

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

Tuning notes, from the real boss encounter played through the game with the AI on both sides, 24 fights per row. The party is at level 4 with its level-up picks, about where a run reaches the boss, and the fights play in the arena rather than on the dungeon floor:

| Party | Joins the boss at half HP | Won | Rounds on average |
|---|---|---|---|
| Hero alone | Rook, Mira and Vella | 0/24 | 4.9 |
| Hero and Rook | Mira and Vella | 1/24 | 4.0 |
| Hero, Rook and Mira | Vella | 17/24 | 5.0 |
| All four | nobody, so five backup monsters | 20/24 | 4.8 |

Recruiting helps at every step, the big jump comes with the third member, and a full party wins most fights but not all. At level 1 a full party wins 19 of 24, close to the 36 of 48 it won before [#225](https://github.com/TicTakKing/ECS179_Group_Project/pull/225) added level-ups, feats and more abilities. A lone Hero wins every ordinary enemy group except the one with a Shaman (17 of 20, measured before #225), and `EncounterData.random_regular()` only offers that one once someone has joined ([#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124)).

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
- The turn loop waits for Logan's `CombatAnimator` to finish a turn's animations before the next turn starts, so the rules can't run ahead of the screen. The wait is capped at 6 s, so an animation that never ends can't hold the fight ([#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123)).
- Fights now run on the dungeon floor, so exploration and combat change each other mid-fight too. After every turn, an idle enemy that any party member can see joins the fight, by the same sight rule that starts one in exploration ([#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221)). The NPCs and idle enemies standing around a fight block the AI's walks and pushes the same way they block the player's ([#228](https://github.com/TicTakKing/ECS179_Group_Project/pull/228)).

##### Development and Iteration

The reinforcements started as two slimes. Logan's review found them landing on knocked-out fighters' cells and the turn bar listing two arrivals in the wrong order, which I fixed with tests that fail on the old behavior ([#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99)). Then I tied the reinforcements to recruiting and made the boss a changeling ([#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100), [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121)). Once fights moved onto the dungeon floor, player moves avoided the NPCs standing around a fight, but the AI only planned around other fighters, so an enemy could walk through an NPC in a corridor. #225's push abilities gave the AI a second way onto those cells. The AI now gets the same blocked cells as the player, for its walks and its pushes ([#228](https://github.com/TicTakKing/ECS179_Group_Project/pull/228)). Why the boss calls backups, and how they were tuned, is under Game Design Reasoning.

##### Testing and Evaluation

`test_boss` checks that reinforcements join once, that [a boss knocked out from full HP calls none](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_boss_runner.gd#L208), that forms follow the thresholds, and [who joins for each set of recruits](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_boss_runner.gd#L349). It also plays a paced boss fight and [fails if a turn starts while earlier animations still play](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_boss_runner.gd#L386). `test_ai` checks that [walls block a shot and units don't](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_ai_runner.gd#L320), and that [an NPC in a corridor stops the AI's walk](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_ai_runner.gd#L249). Limits: these are AI against AI, and the festival notes don't mention the boss, so how players read its forms and reinforcements is untested.

##### Your Contribution

The recruit-or-fight rule was mine, proposed on our Discord before the changeling story was settled. The changeling concept, the adventurer sprites and the form animations were Macie's. Vijit built the character files and the `CombatManager` and commands I extended, and Logan built the animator the turn loop waits on and wired the map in [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113). Claude Code wrote most of the code and tests from my direction, proposed where the line-of-sight check lives and holding each turn for its animations, and found the bystander gap fixed in [#228](https://github.com/TicTakKing/ECS179_Group_Project/pull/228). I made the design decisions and reviewed the changes and results.

##### Supporting Evidence

- [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48): the AI plans on the same dice odds and armor as the rules.
- [#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100) and [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121): the changeling forms and the reinforcements tied to who you recruited.
- [#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122): one line-of-sight check for the rules, the AI and the range overlay.
- [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123): the turn loop waits on the animator.
- [#113](https://github.com/TicTakKing/ECS179_Group_Project/pull/113): all of it reachable from the map in normal play.
- [#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221) and [#228](https://github.com/TicTakKing/ECS179_Group_Project/pull/228): enemies joining a fight a party member can see, and bystanders blocking the AI.

#### Competency Claim: Game Design Reasoning (Mastered)

##### Claim

I make design calls from a goal, weigh the alternatives against it, and change course when the numbers disagree. My goal for the boss was that recruiting matters: leave an NPC behind and they fight you at the end, recruit everyone and the fight gets easier, but not trivial.

##### Technical Approach

The goal came from Undertale's choices with consequences: the people you meet should matter at the end. Each call was weighed against it.

- **Who the boss calls.** The first version ([#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69)) had the boss call two slimes at half HP. We had no slime art, Macie's plan made every enemy an adventurer from the CraftPix set, and generic slimes weren't unique or challenging. Unrecruited NPCs joining the boss keep the mid-fight surprise and tie it to what the player chose ([#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100), [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121)).
- **One HP bar across forms.** I weighed a fresh bar for each of the changeling's forms. With the NPCs you left behind already joining, four bars felt like fighting too many people and made the boss too strong, so it keeps the same share of HP when it changes form.
- **Backups only for a full party.** Covered under Development and Iteration, since the numbers decided it.
- **Which fights a lone Hero meets.** A lone Hero wins every ordinary enemy group except the one with a Shaman (17 of 20, measured before #225), so `EncounterData.random_regular()` only offers that one once someone has joined ([#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124)).

##### Development and Iteration

Simulated boss fights with the AI on both sides showed the top end was a sure thing: a full party won all 24, in about two rounds. That broke the "easier, not trivial" half of the goal. I first tried a stand-in monster for each NPC you recruited, but that took the three-member fight from 12 wins in 24 to 1 and still left the full party at 24 of 24, so it punished recruiting without fixing the top. So the boss calls backup only when you've recruited everyone, and five backup monsters brought the full party to 36 wins in 48 ([#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163)). After #225 added level-ups, feats and more abilities, I ran the table again at level 4. A full party wins 20 of 24 and three members win 17, so the backups still keep the top end a real fight.

##### Testing and Evaluation

The tuning table under Main Role is the evaluation: every recruit raises the win rate, from 0 of 24 alone to 20 of 24 with everyone, at the level a run reaches the boss. `test_boss` checks who joins for each set of recruits, so the consequence can't break quietly. Limits: the numbers are AI against AI, not players, and the fights play in the arena rather than on the dungeon floor where a run meets the boss. The festival notes don't mention the boss, so whether players connect its reinforcements to who they left behind is unobserved.

##### Your Contribution

The recruit-or-fight rule, one HP bar across forms and backups only for a full party were my calls. The changeling and the adventurer enemies were Macie's ([#56](https://github.com/TicTakKing/ECS179_Group_Project/issues/56)). Claude Code ran the batches of simulated fights and built the variants, and I picked which to keep.

##### Supporting Evidence

- [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69): the slimes the reinforcements replaced.
- [#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100) and [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121): unrecruited NPCs join the boss.
- [#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163): backups for a full party, with the tuning table under Main Role.
- [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124): which fights a lone Hero meets.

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

#### Competency Claim: Debugging and Testing (Mastered)

##### Claim

I can find why something fails, prove the cause with a test that fails without the fix, and tell a real regression from a stale or flaky test. Our combat tests play real fights through the game, not stand-ins.

##### Technical Approach

- The AI and boss suites run whole fights through `CombatManager` with the AI on both sides, headless from the command line, and the contract scenes boot the real scenes. They check the cases that break quietly: the AI [ignoring knocked-out units](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_ai_runner.gd#L196), [waiting when boxed in](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_ai_runner.gd#L217) and [stopping at an NPC in a corridor](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_ai_runner.gd#L249), [a boss knocked out from full HP calling nobody](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_boss_runner.gd#L208), and [no turn starting while earlier animations still play](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/test_boss_runner.gd#L386).
- A fix comes with a test that fails without it, checked by putting the bug back. With the AI ignoring bystanders, the [#228](https://github.com/TicTakKing/ECS179_Group_Project/pull/228) walk checks fail. Under the old turn rule, the [#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229) "ends without End Turn" check fails. Without the color wrap, the [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223) day/night check fails. With a syntax error in a runner, the [#120](https://github.com/TicTakKing/ECS179_Group_Project/pull/120) suite exits 1.
- To see a failure instead of guessing at it, [`fight_viewer.tscn`](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/fight_viewer.tscn) steps through a fight and [`watch_fight.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/watch_fight.gd) prints one without a window, both through [`fight_stage.gd`](https://github.com/TicTakKing/ECS179_Group_Project/blob/d6cebfe55662e31b55a22e772b1d134819e61559/group-project/tests/fight_stage.gd) ([#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48)). For [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123) I added a probe that counted turns starting before the earlier animations finished.

##### Development and Iteration

- **A suite that passed when it couldn't run.** Logan's [#116](https://github.com/TicTakKing/ECS179_Group_Project/issues/116) found `test_boss` logging a compile error and still printing "all passed". `--script` compiles the test before the game's global scripts exist, and our fighters pull in camera code that needs one. [#120](https://github.com/TicTakKing/ECS179_Group_Project/pull/120) loads the checks after startup and exits 1 if they don't compile.
- **Measured before fixed.** The [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123) probe found 5 of 6 boss-fight turns starting while earlier animations still played. Holding each turn for its animations took it to 0, and `test_boss` keeps it there.
- **Flaky, not broken.** While testing [#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229), `test_boss` failed 1 run in 6 on plain `dev` and 0 in 6 on my branch, so the change wasn't the cause. [#230](https://github.com/TicTakKing/ECS179_Group_Project/pull/230) traced it: the test set the boss to 30 HP and waited for the half-HP call, and a big first hit could knock it out first. A knocked-out boss correctly calls nobody, so the test was wrong, not the game. After the fix, 10 of 10.
- **Someone else's report.** TicTak [found](https://github.com/TicTakKing/ECS179_Group_Project/pull/221#issuecomment-7539252158) `world_entities_contract` failing 1 run in 9 with my [#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221) merged. My per-turn joins pulled the next enemy into a fight the test starts on purpose. The join was right and the test's assumption wasn't, so [`1be2da4`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1be2da4) turns joins off for that walkthrough only: 10 of 10 on the branch, and 12 of 12 with #225, #221, #223 and #224 applied together.
- **Sorting failures by kind.** Four contracts failed on `dev` after generation and lighting changes ([#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223)). I sorted each into regression, stale test or real growth, and changed the game only where it was wrong: the spawn buffer stacking fights on small floors, which 400 real seeds showed never reached shipped floors, and the sun color snapping every 240 s.
- **Stale tests, one real bug.** After the Dec 11 merges, two suites and four contracts failed on `dev`. I played the dialogue fights headlessly first, and they worked, so most failures were tests written for the old dialogue. They now find their own path through each dialogue file instead of pressing fixed buttons. One failure was real: fighting an NPC turned off the guide toward the floor's first fight. The node budget was real growth, counted node by node ([#237](https://github.com/TicTakKing/ECS179_Group_Project/pull/237)).

##### Testing and Evaluation

Every PR runs all five suites and every contract, and anything that fails is run on plain `dev` too, so a failure already there isn't blamed on the change ([#228](https://github.com/TicTakKing/ECS179_Group_Project/pull/228), [#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229), [#230](https://github.com/TicTakKing/ECS179_Group_Project/pull/230), the [#225 review](https://github.com/TicTakKing/ECS179_Group_Project/pull/225#pullrequestreview-6268270804)). An intermittent failure gets a run count before and after, never a single run. Limits: the suites check outcomes, not looks, and `iso_mesh` skips when headless. Some HUD checks depend on dice rolls, so `combat_hud_contract` failed once during #230 without loading the changed file.

##### Your Contribution

Logan's #116 and TicTak's #221 report found two of these. Claude Code wrote most of the tests and the probe, ran the repeat batches and traced the failures, under my standing instruction to run every suite and contract on each PR and check failures against plain `dev`. I reviewed each fix and where it belonged, in the game or in the test.

##### Supporting Evidence

- [#116](https://github.com/TicTakKing/ECS179_Group_Project/issues/116) and [#120](https://github.com/TicTakKing/ECS179_Group_Project/pull/120): a suite that passed while it couldn't run.
- [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123): the probe, 5 of 6 overlapping turns down to 0.
- [#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229) and [#230](https://github.com/TicTakKing/ECS179_Group_Project/pull/230): a flaky boss test traced and fixed.
- [The #221 report](https://github.com/TicTakKing/ECS179_Group_Project/pull/221#issuecomment-7539252158) and [`1be2da4`](https://github.com/TicTakKing/ECS179_Group_Project/commit/1be2da4).
- [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223): four failing contracts sorted into regressions, stale tests and growth.
- [#228](https://github.com/TicTakKing/ECS179_Group_Project/pull/228): a test that fails with the bug put back.
- [#237](https://github.com/TicTakKing/ECS179_Group_Project/pull/237): dialogue tests rewritten for the new files, one real regression fixed.

#### Evidence overlap

Some PRs serve more than one claim, each for a different reason. System Interrelations covers how the systems connect: [#48](https://github.com/TicTakKing/ECS179_Group_Project/pull/48), [#100](https://github.com/TicTakKing/ECS179_Group_Project/pull/100), [#121](https://github.com/TicTakKing/ECS179_Group_Project/pull/121), [#122](https://github.com/TicTakKing/ECS179_Group_Project/pull/122), [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123), [#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221), [#228](https://github.com/TicTakKing/ECS179_Group_Project/pull/228). Game Design Reasoning covers why the boss works the way it does: [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69), [#163](https://github.com/TicTakKing/ECS179_Group_Project/pull/163), [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124). Interaction Loops covers what the player sees and how the game answers: [#69](https://github.com/TicTakKing/ECS179_Group_Project/pull/69), [#99](https://github.com/TicTakKing/ECS179_Group_Project/pull/99), [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123), [#124](https://github.com/TicTakKing/ECS179_Group_Project/pull/124), [#229](https://github.com/TicTakKing/ECS179_Group_Project/pull/229). Debugging and Testing covers how failures were found and pinned down: [#120](https://github.com/TicTakKing/ECS179_Group_Project/pull/120), [#123](https://github.com/TicTakKing/ECS179_Group_Project/pull/123), [#221](https://github.com/TicTakKing/ECS179_Group_Project/pull/221), [#223](https://github.com/TicTakKing/ECS179_Group_Project/pull/223), [#228](https://github.com/TicTakKing/ECS179_Group_Project/pull/228), [#230](https://github.com/TicTakKing/ECS179_Group_Project/pull/230). Code Standards owns the reviews and [#128](https://github.com/TicTakKing/ECS179_Group_Project/pull/128), and Versioning owns the process, from [#63](https://github.com/TicTakKing/ECS179_Group_Project/pull/63#issuecomment-7421749570) to [#227](https://github.com/TicTakKing/ECS179_Group_Project/pull/227). The repo has to be public before graders can open these links.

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
Animation and Visuals

**Scenes and resources:**
No AI was used in the following:
- [`group-project/entities/visuals/character_visuals.tscn`](group-project/entities/visuals/character_visuals.tscn): the base scene for all animations. All character visual scenes inherit from this scene.
- [`group-project/entities/visuals/archer_visuals.tscn`](group-project/entities/visuals/archer_visuals.tscn): the scene for all archer/Rook animations. Includes 20 keyframed and timed animations saved in this library: [`group-project/entities/visuals/animation_libraries/archer_visuals.tres`](group-project/entities/visuals/animation_libraries/archer_visuals.tres).
- [`group-project/entities/visuals/healer_visuals.tscn`](group-project/entities/visuals/healer_visuals.tscn): the scene for all healer/Mira animations. Includes 20 keyframed and timed animations saved in this library: [`group-project/entities/visuals/animation_libraries/healer_visuals.tres`](group-project/entities/visuals/animation_libraries/healer_visuals.tres).
- [`group-project/entities/visuals/hero_visuals.tscn`](group-project/entities/visuals/hero_visuals.tscn): the scene for all hero/Estragon animations. Includes 24 keyframed and timed animations saved in this library: [`group-project/entities/visuals/animation_libraries/hero_visuals.tres`](group-project/entities/visuals/animation_libraries/hero_visuals.tres).
- [`group-project/entities/visuals/mage_visuals.tscn`](group-project/entities/visuals/mage_visuals.tscn): the scene for all mage/Vella animations. Includes 20 keyframed and timed animations saved in this library: [`group-project/entities/visuals/animation_libraries/mage_visuals.tres`](group-project/entities/visuals/animation_libraries/mage_visuals.tres).
- [`group-project/entities/visuals/m_enemy_visuals.tscn`](group-project/entities/visuals/m_enemy_visuals.tscn): the scene for all melee enemy/"slime" (actually a person, but that's how it is referred to in the files) animations. Includes 24 keyframed and timed animations saved in this library: [`group-project/entities/visuals/animation_libraries/m_enemy_visuals.tres`](group-project/entities/visuals/animation_libraries/m_enemy_visuals.tres).
- [`group-project/entities/visuals/r_enemy_visuals.tscn`](group-project/entities/visuals/r_enemy_visuals.tscn): the scene for all ranged enemy/spitter animations. Includes 20 keyframed and timed animations saved in this library: [`group-project/entities/visuals/animation_libraries/r_enemy_visuals.tres`](group-project/entities/visuals/animation_libraries/r_enemy_visuals.tres).
- [`group-project/entities/visuals/s_enemy_visuals.tscn`](group-project/entities/visuals/s_enemy_visuals.tscn): the scene for all spells enemy/shaman animations. Includes 20 keyframed and timed animations saved in this library: [`group-project/entities/visuals/animation_libraries/s_enemy_visuals.tres`](group-project/entities/visuals/animation_libraries/s_enemy_visuals.tres).
- [`group-project/entities/visuals/boss_visuals.tscn`](group-project/entities/visuals/boss_visuals.tscn): the scene for all boss animations. Includes 68 reused animations from other libraries (as the boss is a mimic) and 25 new keyframed and timed animations specific to the boss saved in this library: [`group-project/entities/visuals/animation_libraries/boss_visuals.tres`](group-project/entities/visuals/animation_libraries/boss_visuals.tres).

**Code**:
- IsoSprite3D: [`group-project/entities/visuals/isosprite3d.gd`](group-project/entities/visuals/isosprite3d.gd). With the assistance of Claude Code, I coded this script to stretch the characters art to fit the grid system, given that they exist in 3D space and wouldn't fit the grid otherwise given the camera angle. Here's some of the functions included in the script: _make_editor_preview() and _update_editor_preview() allows me to actually see the sprites in editor mode to edit animations, because otherwise they will not show up given the 2D/3D discrepancy.
- CharacterVisuals: [`group-project/entities/visuals/character_visuals.gd`](group-project/entities/visuals/character_visuals.gd). With the assistance of Claude Code, I coded this script to manage playing all character animations in all of the character_visuals scenes. Here's some of the functions included in this script: play() plays the animations based off the direction and state they should be in. face() changes the direction they're facing and calls play(). In _process(), the script pays attention to when the camera turns so it can rotate the characters accordingly. emit_hit() is a signal called by a method track in the animations which determines the impact frame of an attack, which initiates hurt animations in the character who is being hurt and screen shake. find() finds the animation based on what direction to make the characters face and what state they should be in, categorizing them based off the naming scheme of the animations: eg. "idle_down".

**Hand drawn assets:**
I used the programs Procreate and Aseprite to hand draw several different assets. No AI was used in the following: 
Boss animations, found in [`group-project/entities/visuals/animation_libraries/boss_visuals.tres`](group-project/entities/visuals/animation_libraries/boss_visuals.tres):
- Boss laughing animation
- 4 animations of the boss turning into the party members (as a mimic)
- 4 animations of the boss turning back into its default form
- 16 new idle animations of the boss disguised as the party members
Additionally, I drew all character portraits, implemented in:
- The hero/Estragon: [`group-project/entities/characters/hero.tres`](group-project/entities/characters/hero.tres)
- The archer/Rook: [`group-project/entities/characters/rook.tres`](group-project/entities/characters/rook.tres)
- The healer/Mira: [`group-project/entities/characters/mira.tres`](group-project/entities/characters/mira.tres)
- The mage/Vella: [`group-project/entities/characters/vella.tres`](group-project/entities/characters/vella.tres)

### Sub-Role
Game Feel

**Added a selector for the exploration game state:**
- Made ExplorationHover: [`group-project/levels/grid/exploration_hover.gd`](group-project/levels/grid/exploration_hover.gd), which is a script which lights up a cell on the grid based on what cell you're hovering over. This makes it easier to see where you can walk in the game, which is something play testers were struggling to understand. I coded this myself, but came across some issues, so I used Google AI to help me debug it. Originally, I was trying to make a system which used the selector texture in the files, but settled on one which just highlighted cells. I also made a new node in the node tree which has the script of [`group-project/levels/grid/grid_overlay.gd`](group-project/levels/grid/grid_overlay.gd) to handle exploration specifically called HoverOverlay.

**Fixed UI alignment**:
- Fixed alignment in menus and dialogue so the character portrait and frame properly aligned with each other

**Fixed minor issues with the dialogue box:**
- Updated DialogueBox [`group-project/ui/dialogue/dialogue_box.gd`](group-project/ui/dialogue/dialogue_box.gd) to made the selector appear and the text to turn white only when people hover over the options. I noticed it wasn't immediately clear for players that they were supposed to click on the options with the mouse, so this made it more clear.

**Added some satisfying SFX:**
- Updated AudioManager [`group-project/common/scripts/autoloads/audio_manager.gd`](group-project/common/scripts/autoloads/audio_manager.gd) to add two functions that added SFX to all buttons when you hover over any button in the game, and also a different SFX for when you click them. Edited the audio to make sure it wasn't delayed and sounded better.
- Updated DialogueBox [`group-project/ui/dialogue/dialogue_box.gd`](group-project/ui/dialogue/dialogue_box.gd) to add similar SFX to choosing options in dialogue.

**Added a compass:**
- Added the Compass scene and script [`group-project/ui/compass.gd`](group-project/ui/compass.gd) to give people a better understanding of where they were in the dungeon. 

### Contributions outside of roles.

No AI was used in any of the following categories, all decisions, designs, and art were made by me.
**Made lots of design decisions:**
- Game aspect ratio
- What assets we were to use: what animations did we need? What would be a good tilemap for the dungeon?
- Font
- Story (in collaboration with Alex)- eg. the boss being a mimic

**Delegated a lot of work:**
- Delegated UI work amongst the members of the group, given that we didn't have a role focused on UI
- Assisted Coco in designing and critiquing a lot of the game's systems, as listed below

**Designed a lot of the game's systems:**
- Drew diagrams for point and click pathfinding
- General look of the game: top-down where you can see the walls and ceilings.
- Diagrams for ranged attacks and movement
- Designed the game loop and game state path
- Designed pause UI (how to see party members, where portraits, name and stats are, how the boxes move, etc)
- Designed dialogue UI (how to select options, where the character art and name is)
- Designed a version of combat UI that didn't end up being used, given that that system was implemented by Claude instead

**Drew a lot of the game's assets outside of my role:**
- All pause screen UI (boxes which move up and down, icons for different stats, etc)
- All combat/tutorial UI (boxes, animated buttons, progress indicators, tooltips, back buttons, etc)
- All dialogue UI (box, frame, divider, selector)
- (And more for my role). 

### Joint contributions.
- **Menu, pause, and dialogue UI, split with Vijit**: I designed all menu, pause, and dialogue systems and drew all assets for them, then Vijit implemented them in code.
- **Tutorial and combat UI, split with Logan**: I designed and drew all combat UI (boxes, animated buttons, progress indicators, tooltips, back buttons, etc) as well as a version of how they would be implemented in game. Logan made a different system designed by Claude, and also used these assets for the game's tutorial.
- **Boss and Narrative, split with Dominic**: Dominic coded the AI for the boss in the code, but I came up with the mimic idea while talking with Alex about Narrative design.
- **SFX, split with Vijit**: Vijit added most of the SFX in the game, but I added click sounds for hovering over and clicking buttons and dialogue selections
- **CharacterVisuals, split with Coco**: has_form(), change_form(), _play_next_transform_clip(), and reveal() were written by Coco to manage boss animations.

### Competency Claims:

**System Interrelations: Developing**
"Reason about dependencies and consequences when gameplay systems interact."

**Isosprite3D:**
- In commit [aff475ddc44abc63a29b2161dc03a40b5ea7614c], in order to make the visuals appealing in the game, I made Isosprite3D to stretch all character assets. This shows an understanding of the system interrelations with the grid systems and camera systems. 
**Selector:**
- In commit [b3f3e5f2b0c42dbcdf79feb87cd5d8d25814897a], in order to make the selector, I had to understand how the GridOverlay system worked, as well as several EventBus systems. I coded my own system called GridSelectorUI, which was supposed to be an exploration state version of CombatView, but with the selector texture. In debugging this code, I eventually switched to making ExplorationHover in [66499668c36377791feefd62fb126c8661c6e2ba], which interacts with the already existing GridOverlay code instead, acting much more like CombatView and making the solution much more neat.


**Game Design Reasoning: Developing**
"Use design theory to explain or revise an implementation."

**All UI**:
- Spent several days designing the UI used all throughout the game. Decided to make buttons animated in order to give visual feedback that you were hovering over a button. Gave more feedback by adding SFX.
- Used the reasoning that I didn't want the UI to be too distracting, so kept designs simple.
- Redesigned the dialogue box in order to be more appealing and also have a designated place for the name of the character. The original sprites can be seen in [`group-project/ui/assets/combat_sheet`](group-project/ui/assets/combat_sheet). Additionally, redesigned it in [9b6d5f131ebc3864f66ef601f0debbedd3c384e0] so it was clear that you were supposed to pick one of the choices by creating a divider between the NPC's dialogue and your choices. 

**Interaction Design: Developing**
"Create legible and responsive interactions through controls, timing, visual information, and feedback."

**All animation timings**:
- In commits [358482473619281b8d817bb9d3c0206ceeeb8b27] [464dad2a7724aaf7a11d0a5a3042fb4b71541ea5] [18f3e0b4f5606177e1a3fbb2605d20bb7263710a] [b2c1bd95a93899fe14a77a7a6e211f82319bfd21], etc, I timed animations. I replaced the default animation resources implemented by others by timing all animations in the AnimationPlayer. Used animation principals like anticipation (eg. in attack animations), fast-slow-fast movement, and bounce (eg. in compass animations). Because of this, it is much more obvious what the animations are doing
**Emit_hit()**:
- In commit [464dad2a7724aaf7a11d0a5a3042fb4b71541ea5] I added emit_hit(). With a method track, I accurately timed attack animations with hurt animations, making it so the player gets visible feedback that they hit an enemy.

**Evaluation + Iteration: Developing**
"Observe play, identify an interaction problem, and revise the game in response."

**Selector:**
- In commit [66499668c36377791feefd62fb126c8661c6e2ba] I realized that players were struggling to realize what tiles they could press when walking around in the exploration state. To fix this, I implemented the selector, which highlights the ground when you hover over a tile. Additionally, it highlights a different color when hovering over a wall tile, something that the players cannot walk to.
**Compass:**
- In commit [959afff3df0074fa64e9a5489db95aaf163c7954] I edited the compass. I realized when play testing that it was quite easy to get lost in the dungeons, especially when you use the rotate controls. To fix this, I implemented a compass that indicates what direction is north when you turn directions. This means the player can navigate the dungeon much easier.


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
     attribute to "Coco" was committed by Coen King in 9d81099. -->
