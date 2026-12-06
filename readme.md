# The title of your game #

<!-- SCAFFOLD. Adopted from the course template:
     https://github.com/dr-jam/GameplayProgramming/blob/master/ProjectTemplate-README.md
     The two worked example claims are not copied here; read them at that link.
     Everything in bold or in a comment is a prompt to be replaced, not content.
     `project.godot` still has config/name="Group Project" -- the game needs a real title,
     here and there. -->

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
- Web-playable version: outstanding, Coen King's (issue #47). Two things block a working
  threaded export, both on his side: `export_presets.cfg` is gitignored, so the Web preset
  exists only in one person's working copy, and itch.io's SharedArrayBuffer checkbox has to
  be ticked by hand on the project's edit page before a threaded build will boot at all.
- Trailer: outstanding. Trailer and press kit are Coen King's sub-role. The source video
  file is what gets submitted to Trailers, with a streaming link alongside it if we have one.
- Press Kit: outstanding, Coen King's, to be hosted on GitHub or CS web space.

Still to confirm as posted in Gameplay Programming Project Groups: this repository, the
initial plan, and the progress reports.

## Gameplay Explanation ##

### What a run reaches today

[`group-project/common/scenes/main.tscn`](group-project/common/scenes/main.tscn) boots
straight into exploration: one room, 20x15 cells of old-prison floor with three blocks of
wall in it, three archers standing on their cells playing their idle cycles, and the party
list showing the one member you start with. Click a unit, then click a floor cell, and it
walks the `Pathfinder` route a cell at a time while the follower behind it steps into the
cells it leaves.

That is all the game starts by itself. Nothing in the room begins a fight or a
conversation: `levels/world.tscn` has no encounter triggers,
[`group-project/levels/dungeon/Dungeon.tscn`](group-project/levels/dungeon/Dungeon.tscn)
is a five-node stub waiting on the wavefunction-collapse generator, and the main menu never
appears because `GameManager._ready()` moves to exploration before anything can show it.
Combat, dialogue, recruiting, the boss, victory, game over and retry are all built and all
covered by the test suite, and four debug keys are the only way into them.

| Key | What it does |
|---|---|
| F1 | The default encounter: your Hero against one slime |
| F2 | The boss fight |
| F3 | Rook's conversation, whose choices either recruit him or turn him hostile |
| F4 | Hands the party's turns to the AI, or takes them back |

The party's turns start with the HUD, so F1 on its own holds the fight on a player turn
with the combat UI up. F4 gives both sides to the AI, which is how to watch a fight play
itself; a one-on-one then resolves inside a single frame. Mira, the third party character,
has a conversation written for her in `dialogue/mira.json` but no key bound to it, so only
Rook can be recruited by hand.

Two things to know before pressing F1. The fighters draw nothing:
`entities/Character.tscn`'s `AnimatedSprite3D` has no `SpriteFrames` assigned and no
character definition carries a combat visual yet, so a fight is the floor, the move and
target highlights, the damage numbers and the HUD, with invisible combatants standing on
the cells. And ranged attacks ignore walls: `AbilityData.needs_clear_line` is set on the
bow, zap and fireball and is shown in their tooltips, but no rule reads it, so line of
sight turns up in the tooltip without existing in the rules.

### Controls

Every binding is an input action in `project.godot`, so all of it rebinds in one place.

| | Mouse and keyboard | Gamepad |
|---|---|---|
| Pick a cell or a unit | left click | step the cursor onto it, then A |
| Step the cell cursor, in a fight | WASD or the arrow keys | left stick or d-pad |
| Confirm | Space or Enter | A |
| Cancel, or disarm an armed ability | Backspace or right click | B |
| Pause | Escape | Start |
| Rotate the camera 90 degrees | Q and E | the shoulder buttons |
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

The three party characters, from
[`group-project/entities/stats/`](group-project/entities/stats/) and
[`group-project/combat/abilities/`](group-project/combat/abilities/):

| | HP | Armor | Move | Action | Bonus action |
|---|---|---|---|---|---|
| Hero (Fighter) | 24 | 4 | 5 | Sword, 2d6+STR, adjacent only | Health Potion, 2d6 on himself, twice per dungeon |
| Rook (Archer) | 16 | 2 | 6 | Bow, 2d4+DEX, out to 10 cells | Health Potion, once per dungeon |
| Mira (Mage) | 12 | 0 | 4 | Zap, 1d10+INT, out to 8 cells | Fireball, 8d6+INT over a 3x3, once per dungeon |

The strategy those numbers imply: the Hero is the only one who can absorb anything, with 24
HP behind armor 4, so he is the one who closes the distance. Rook and Mira have no armor
worth the name and should spend their movement holding the far end of their range, which on
a 20x15 board is most of it. Fireball is the one swing that ends a fight — 8d6+INT averages
31 before armor, against a slime's 10 HP — and there is exactly one of it per dungeon, so
it is worth holding until two or three enemies are standing close enough for the 3x3 to
catch them all. Both potions are bonus actions, which means healing never costs you the
attack you were going to make. Limited abilities have a number of uses per dungeon and
`PartyManager` refills them when a dungeon loads, which in the current build never
happens, so what you start a session with is all you get.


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
    GM["GameManager<br/>states + TRANSITIONS"]
    EB["EventBus<br/>signals only, no logic"]
    PM["PartyManager<br/>roster, snapshot, retry"]
    PF["Pathfinder<br/>paths over the live GridModel"]
    AU["AudioManager"]
  end

  subgraph scene["main.tscn: the only scene that runs"]
    MAIN["Main"]
    IN["InputController<br/>sole owner of raw input"]
    DR["DialogueRunner<br/>recruit / fight"]

    subgraph world["World: levels/world.tscn"]
      TC["TileController<br/>owns the world GridModel"]
      GR["GridRenderer"]
      CR1["CameraRig<br/>45° ortho + zoom + yaw + bounds"]
      CU1["CellCursor<br/>gated on EXPLORATION"]
      UM["UnitMover<br/>click a unit, click a cell"]
      PFW["PartyFollow<br/>followers trail Hero"]
      CHS["Characters"]
      WL["WorldLighting/SunLight<br/>single-split shadows"]
    end

    subgraph fight["Combat: combat/combat.tscn"]
      CM["CombatManager<br/>turns, budgets, win/lose"]
      TQ["TurnQueue"]
      CQ["CommandQueue<br/>Move / Ability / Wait"]
      AIP["AIPort → ai_controller"]
      BF["Battlefield<br/>owns terrain-only GridModel"]
      CR2["CameraRig<br/>zoom + yaw + follow + bounds"]
      CV["CombatView<br/>camera + highlights"]
      GO["GridOverlay"]
      CU2["CellCursor<br/>gated on COMBAT"]
      HF["HitFeedback<br/>flash, hitstop, floating numbers"]
      CA["CombatAnimator<br/>queues fighter movement and attacks"]
      CL["CombatLighting/SunLight<br/>single-split shadows"]
    end

    subgraph hudlayer["UI: CanvasLayer"]
      HUD["CombatHud<br/>turn order, unit, abilities, hover"]
      PH["PartyHud<br/>out-of-combat party list"]
      MEN["Menus<br/>main menu / pause / game over / victory"]
      DB["DialogueBox"]
    end

    TR["Transition<br/>fade + dungeon wipe (layer 100)"]
  end

  GM -->|"state_changed"| MAIN
  MAIN -->|"shown in EXPLORATION"| world
  MAIN -->|"shown in COMBAT"| fight
  MAIN -->|"binds cursor, mover, follow, rig, and menus"| IN
  CV -->|"binds combat cursor and rig"| IN
  EB -.->|"every system subscribes; nobody reaches across the tree"| scene
  EB -->|"transition_requested"| TR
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
  CUR["CellCursor<br/>drops off-map cells, attaches cell info"]
  CUR -->|"EventBus.cell_clicked(cell, info)"| UM["UnitMover<br/>in EXPLORATION"]
  CUR -->|"EventBus.cell_hovered(cell, info)"| HUD
  CUR -->|"EventBus.cell_hovered(cell, info)"| CV["CombatView"]
  HUD -->|"move_current(cell)<br/>use_ability(ability, target)"| CM["CombatManager"]
  CM --> CQ["CommandQueue<br/>MoveCommand / AbilityCommand"]
  CQ -->|"find_path, other fighters blocked"| PF["Pathfinder"]
  CQ -->|"sets cell"| CH["Character<br/>places via IsoMetrics (combat grid is terrain-only)"]
  CH -->|"hp_changed"| HF["HitFeedback<br/>flash, hitstop, numbers"]
  CQ -->|"fighter_moved(path)<br/>ability_used"| EB["EventBus"]
  EB --> CA["CombatAnimator<br/>step tweens, attack anims"]
  CA -->|"play(walk / attack / idle), face()"| CVS["CharacterVisuals"]
  CM -->|"turn_started<br/>combat_state_changed"| EB
  EB --> HUD
  EB --> CV
  CV -->|"reachable_cells() + path + hover + turn mark"| GO["GridOverlay"]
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
  levels/                     camera_rig.gd, unit_mover.gd, party_follow.gd, world.tscn
  levels/grid/                GridModel, TileType, renderer, overlay, cursor, TileController
  common/scripts/cell_step.gd the one per-cell step: UnitMover and Character share it
  levels/dungeon/             stub for Alex's generator; fills DungeonData
  combat/                     CombatManager, CombatView, CombatAnimator, HitFeedback, Battlefield, TurnQueue, CommandQueue, commands/, ai/
  combat/abilities/*.tres     one resource per ability: cost, dice, stat, range
  entities/                   Character, Billboard, CharacterDefinition, visuals/ (CharacterVisuals, IsoSprite3D)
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
> commit/date below in the same commit. Last checked against `7c3bb7f` on 2026-12-06.

# External Code, Ideas, and Structure #

If your project contains code that: 1) your team did not write, and 2) does not fit cleanly into a role, please document it in this section. Please include the author of the code, where to find the code, and note which scripts, folders, or other files that comprise the external contribution. Additionally, include the license for the external code that permits you to use it. You do not need to include the license for code provided by the instruction team.

If you used tutorials or other intellectual guidance to create aspects of your project, include reference to that information as well.

## External art

Every art file in the tree came from CraftPix and was paid for. The initial plan budgeted
for CC0 assets; the project went the other way. Coen King paid for both packs, and Macie
Gard picked the character art.

Each pack ships a `LICENSE.txt`, and every one of them contains a single line: the URL
<https://craftpix.net/file-licenses/>. The terms are on that page and are **not** in this
repository, so what the licence permits still has to be read off it and confirmed with
Coen, who holds the purchases. Nothing here restates them.

- Character art: the CraftPix 32x32 four-direction character pack, under
  [`group-project/common/assets/characters/`](group-project/common/assets/characters/).
  Only the level 7 archer is in the tree — six animation sheets, an arrow, and the
  `archer_frames.tres` built from them; the level 8 and 9 upgrade tiers are still in the
  team Drive. Licence:
  [`characters/archer/LICENSE.txt`](group-project/common/assets/characters/archer/LICENSE.txt)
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
- F1-F4 debug hooks, the only way into combat in a normal run; scaffolding, marked for
  deletion in four places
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

#### Competency Claim: Engine Usage (Mastered)

**Name:** Logan Hillyer  
**GitHub Username:** `12to-the12`  
**Competency:** Engine Usage (Software Engineering) — Mastered  
**Relevant Game System(s):** `InputController`, `IsoMetrics` / `iso_stretch.gdshaderinc`, project `Theme` and `importer_defaults`

##### Claim

I structured input routing, orthographic 3D projection math, UI theming, and pixel-art import defaults around single-owner engine contracts, each paired with an automated contract scene that fails if the invariant drifts.

##### Technical Approach

In Godot, three engine defaults break quietly across a multi-person project: multiple nodes reading `Input` or `_unhandled_input` ignore input locks and fight over focus; 45-degree orthographic cameras squash ground depth and vertical sprites by `cos(45)` while leaving 2D controls unstretched; and per-control `theme_override_*` properties plus Godot's default texture import settings (`detect_3d/compress_to=1`) drift as teammates add scenes and assets.

Rather than relying on prose conventions alone, I encoded each rule in a single owner:

- [`InputController`](group-project/common/scripts/input_controller.gd#L16-L83) is the only node that reads `Input` or implements `_unhandled_input()`. It turns raw events into context-gated intent signals (`Context.NONE`, `EXPLORATION`, `COMBAT`, `MENU`) and exposes named locks (`lock(reason)` / `release(reason)`) so tweens, camera turns, and dialogue block gameplay input without each consumer re-checking game state.
- [`IsoMetrics`](group-project/common/scripts/iso_metrics.gd#L10-L72) and [`iso_clip()`](group-project/common/shaders/iso_stretch.gdshaderinc#L25-L31) own the 45-degree camera math (`TILE_PX = 32`, `STRETCH = sqrt(2)`). Every 3D world shader stretches clip-space Y outside the shadow pass (`IN_SHADOW_PASS`), and `screen_to_camera()` / `camera_to_screen()` invert that stretch for raycasts and projected damage numbers so camera projection values are never baked by hand into `world.tscn` or `combat.tscn`.
- [`project.godot`](group-project/project.godot#L35-L61) registers `gui/theme/custom="res://ui/theme/game_theme.tres"` and defines `[importer_defaults]` (`detect_3d/compress_to=0`, `mipmaps/generate=false` on textures; antialiasing, hinting, and MSDF disabled on dynamic fonts). No scene outside `OVERRIDE_EXEMPT` (`ui/menus.tscn`) sets per-control `theme_override_*` properties.

##### Development and Iteration

Two integration failures proved that prose conventions were not enough. During the [PR #34](https://github.com/TicTakKing/ECS179_Group_Project/pull/34) merge ([`9fce88a`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9fce88a)), three newly merged UI sheets arrived with `detect_3d/compress_to=1` because they predated `[importer_defaults]`, and Godot only applies `[importer_defaults]` when writing new `.import` files. Later, in [`46bb22e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/46bb22e) (`#101`), `iso_clip()` was found stretching shadow casters during the sun's shadow pass because `VIEW_MATRIX` belongs to the light there, shifting billboard shadows beside their sprites. Requiring `bool shadow_pass` on `iso_clip()` and scanning every shader statically in [`iso_mesh_contract.gd`](group-project/common/tests/iso_mesh_contract.gd) keeps the fix from silently regressing.

When adding gamepad navigation ([`e51c806`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e51c806)), a focus trap surfaced: Godot skips `_unhandled_input()` whenever any Control holds focus, so leaving focus on an ability button after a turn ended prevented cursor movement. Routing `CombatHud` and `Menus` through `InputController.is_pad_driving()` and releasing focus on turn end and mouse/keyboard input resolved it without adding duplicate `_input` handlers.

##### Testing and Evaluation

- [`group-project/ui/tests/theme_contract.gd`](group-project/ui/tests/theme_contract.gd#L27-L76) scans every scene for stray `theme_override_*` properties, verifies all six `Button` styles (`BUTTON_STYLES`), checks margins against [`UiDesign`](group-project/ui/theme/ui_design.gd), and audits all 160 project textures for `detect_3d/compress_to=0`.
- [`group-project/common/tests/input_contract.gd`](group-project/common/tests/input_contract.gd) verifies context gating, `CameraRig.LOCK_ROTATE` lock retention, and d-pad/stick cursor stepping.
- [`group-project/common/tests/iso_mesh_contract.gd`](group-project/common/tests/iso_mesh_contract.gd) and [`camera_contract.gd`](group-project/common/tests/camera_contract.gd) verify 32x32 pixel alignment and scan `common/shaders/` for `iso_clip(..., IN_SHADOW_PASS)`.
- [`group-project/common/tests/scene_contract.gd`](group-project/common/tests/scene_contract.gd) rejects `StandardMaterial3D` / `Label3D` in 3D world scenes and unquoted `#` comments in `.tscn`/`.tres` files (which Godot's parser treats by swallowing the next line, caught in `#66`).

##### Your Contribution

I wrote `InputController`, `IsoMetrics`, `iso_stretch.gdshaderinc`, `game_theme.tres`, `UiDesign`, the `[importer_defaults]` configuration in `project.godot`, and the four contract suites above. Teammates' systems (`ui/menus.tscn`, `ui/dialogue/dialogue_box.gd`, `CombatManager`) integrate through [`SHARED_INTERFACES.md`](group-project/common/scripts/SHARED_INTERFACES.md). Generative AI assisted with drafting contract tests and refactors; I reviewed and verified every change in headless and windowed Godot runs.

##### Supporting Evidence

- [`group-project/common/scripts/input_controller.gd`](group-project/common/scripts/input_controller.gd) — single input owner, contexts, and named locks
- [`group-project/common/scripts/iso_metrics.gd`](group-project/common/scripts/iso_metrics.gd) and [`group-project/common/shaders/iso_stretch.gdshaderinc`](group-project/common/shaders/iso_stretch.gdshaderinc) — 45-degree stretch contract and shadow-pass guard
- [`group-project/project.godot`](group-project/project.godot#L35-L61) — global theme registration and `[importer_defaults]`
- [`9fce88a`](https://github.com/TicTakKing/ECS179_Group_Project/commit/9fce88a) and [`e51c806`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e51c806) — merge-gap catch and gamepad focus routing

#### Competency Claim: Interaction Loops (Developed)

**Name:** Logan Hillyer  
**GitHub Username:** `12to-the12`  
**Competency:** Interaction Loops (User Experience) — Developed  
**Relevant Game System(s):** `CombatView`, `GridOverlay`, `CellStep`, `HitFeedback`

##### Claim

I implemented the visual and spatial combat turn loop that turns `CombatManager`'s single-frame rule resolution into a readable player cycle: range and path previews before committing, stepped cell-by-cell movement, live re-querying after split moves, and hit feedback (shader flash, hitstop, and projected floating numbers).

##### Technical Approach

`CombatManager` resolves moves and abilities immediately inside one frame, so without a presentation loop fighters would teleport and hits would show only in console output. I built the presentation loop separately from the combat rules:

- **Preview before commit:** On `EventBus.turn_started` and `combat_state_changed`, [`CombatView.refresh_highlights()`](group-project/combat/combat_view.gd#L161-L176) reads `CombatManager.reachable_cells()` and renders the move-range layer on [`GridOverlay`](group-project/levels/grid/grid_overlay.gd) in a single `ArrayMesh` draw call. Hovering a reachable cell draws `LAYER_PATH` from `Pathfinder.find_path()` and `LAYER_HOVER` before the player clicks.
- **Stepped movement:** Exploration (`UnitMover`) and combat (`Character.step_to`) share [`CellStep.start()`](group-project/common/scripts/cell_step.gd#L30-L43). It updates `unit.cell` first so `GridModel` occupancy stays exact at every step, then rewinds `position` and tweens across over `SECONDS_PER_STEP = 0.25`.
- **Re-query after split moves:** Because `MoveCommand` supports move-attack-move turns, `CombatView._on_combat_state_changed()` ([`combat_view.gd`](group-project/combat/combat_view.gd#L332-L336)) re-queries `reachable_cells()` after each move so the floor highlight shrinks live, and clears player decision layers on AI turns while leaving the acting fighter's turn mark (`LAYER_ACTOR`) visible.
- **Hit feedback:** [`HitFeedback`](group-project/combat/hit_feedback.gd#L66-L140) listens to fighter `hp_changed` signals, drives a shader `hit_flash` (green on heals, white on damage), triggers unscaled hitstop (`0.06s` at `0.05` time scale) on damage, and floats numbers projected through `IsoMetrics.camera_to_screen()` and scaled with `CameraRig.zoom`.

##### Development and Iteration

Three loop defects surfaced and were fixed across [`5d58a9e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5d58a9e), [`dd92f7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/dd92f7c), and [`8868c91`](https://github.com/TicTakKing/ECS179_Group_Project/commit/8868c91):

1. The active-turn marker originally lived on `UnitMover` under `World`, which `Main` hides during combat. Moving `LAYER_ACTOR` onto `CombatView`'s `GridOverlay` (`5d58a9e`) kept it visible on every turn.
2. `CombatView` previously treated any large single-frame step as an external teleport, snapping the camera mid-move if a slow frame crossed `teleport_distance`. Latching `_state_driven_move` across zero-jump frames (`dd92f7c`) kept camera damping smooth, while ignoring `PAUSE` transitions preserved custom framing across pauses.
3. Floating numbers in `HitFeedback` stayed fixed at 1x scale when the camera zoomed out on wide encounters. Scaling labels and float distance with `CameraRig.zoom` clamped at `0.5x` (`8868c91`) kept numbers legible across zoom levels.

##### Testing and Evaluation

- [`group-project/common/tests/combat_view_contract.gd`](group-project/common/tests/combat_view_contract.gd) verifies reach highlighting, path preview on hover, path suppression when an ability is armed, shrinking reach after `move_current()` and expansion after `undo_move()`, AI-turn clearing, damped follow vs. teleport snap, and rendered pixel contrast for the reach tint (`combat_view_contract.tscn`).
- [`group-project/common/tests/hit_feedback_contract.gd`](group-project/common/tests/hit_feedback_contract.gd) verifies `hit_flash` rise/restore, `IsoMetrics.camera_to_screen()` label placement, overlapping hitstop generation counting, and zoom scaling.
- [`group-project/common/tests/unit_mover_contract.gd`](group-project/common/tests/unit_mover_contract.gd) verifies `CellStep` ordering and lock release on interrupted walks.

##### Your Contribution

`CombatManager`, `TurnQueue`, `CommandQueue`, `MoveCommand`, and `AIPort` were built by Vijit (`#16`) and Dominic (`#13`). I built `CombatView`, `GridOverlay`, `CellStep`, `HitFeedback`, `CameraRig`, and their contract suites.

##### Supporting Evidence

- [`group-project/combat/combat_view.gd`](group-project/combat/combat_view.gd#L161-L258) and [`group-project/levels/grid/grid_overlay.gd`](group-project/levels/grid/grid_overlay.gd)
- [`group-project/common/scripts/cell_step.gd`](group-project/common/scripts/cell_step.gd) and [`group-project/combat/hit_feedback.gd`](group-project/combat/hit_feedback.gd#L66-L140)
- [`0d05d82`](https://github.com/TicTakKing/ECS179_Group_Project/commit/0d05d82), [`f8da056`](https://github.com/TicTakKing/ECS179_Group_Project/commit/f8da056), [`5d58a9e`](https://github.com/TicTakKing/ECS179_Group_Project/commit/5d58a9e), [`dd92f7c`](https://github.com/TicTakKing/ECS179_Group_Project/commit/dd92f7c), [`2c1c778`](https://github.com/TicTakKing/ECS179_Group_Project/commit/2c1c778), [`8868c91`](https://github.com/TicTakKing/ECS179_Group_Project/commit/8868c91)

#### Competency Claim: Interaction Design (Mastered — draft pending `#80` playtests)

**Name:** Logan Hillyer  
**GitHub Username:** `12to-the12`  
**Competency:** Interaction Design (User Experience) — Mastered  
**Relevant Game System(s):** `AbilityBar`, `AbilityButton`, `CombatHud`, `GameTooltip` / `TooltipText`, `GridOverlay`

##### Claim

I designed the combat HUD, self-refreshing tooltips, and floor highlights so the UI holds no duplicate copy of combat rules (buttons grey out and report refusals directly from `CombatManager` and `TooltipText`) and keeps numeric figures off button faces so the 640x480 layout adapts cleanly to mouse, keyboard, and gamepad.

> **Pending (`#80`):** Two live external playtest sessions and a revision between them are required before finalizing this Mastered claim.

##### Technical Approach

- **No duplicate rule copy:** [`AbilityButton.refresh()`](group-project/ui/hud/ability_button.gd#L51-L66) disables a button solely from `TooltipText.is_payable(ability, actor)`, matching the checks inside `AbilityCommand`. During an active turn, `TooltipText.refusal()` reads `CombatManager.why_not()` directly, and `CombatView` reads `CombatManager.reachable_cells()`.
- **Split targeting and device-aware focus:** [`CombatHud`](group-project/ui/hud/combat_hud.gd#L12-L27) splits arming an ability on `AbilityBar` from picking a cell on the grid. On gamepad (`InputController.is_pad_driving()`), arming an ability releases focus to `CellCursor` and `cancel` returns focus to the bar; on mouse/keyboard, focus stays off the bar so `confirm` (Space/Enter) and arrow keys do not fire abilities accidentally.
- **Static faces and self-refreshing tooltips:** Button faces show only name and `UsesPips`; dice spans, range, cost, and refusal reasons live in [`GameTooltip`](group-project/ui/tooltip/game_tooltip.gd#L26-L80) (`MAX_WIDTH = 180`, `autowrap_mode = 3`). Because Godot provides no API to dismiss an open tooltip without disturbing hover/focus, `AbilityButton._make_custom_tooltip()` attaches a `refresh` callable re-evaluated every `0.1s` (`REFRESH_SEC`).

##### Development and Iteration

- **Ability bar wrapping (`6d0ce57`):** Switching [`AbilityBar`](group-project/ui/hud/ability_bar.gd#L1-L13) from `HBoxContainer` to `HFlowContainer` with `grow_vertical = 0` and up/down focus neighbors kept the `Actions` panel fixed at x=320 when expanding past two abilities instead of pushing leftward into `UnitInfo`.
- **Tooltip wrapping (`4ece7c8`):** Enabling `autowrap_mode = 3` on `Unavailable` in `game_tooltip.tscn` fixed 1066px popup stretching on long refusal text.
- **Playtest 1 -> Revision -> Playtest 2 (`#80`):** TODO — record Playtest 1 observations (including invalid-action clicks on disabled buttons and tooltip clarity), the UI/highlight revision applied, and Playtest 2 results.

##### Testing and Evaluation

- [`group-project/ui/tests/combat_hud_contract.gd`](group-project/ui/tests/combat_hud_contract.gd) fights the real encounter through `main.tscn`, verifying button disablement parity with `use_ability()`, zero cost spent on invalid targets, and gamepad focus handoff.
- [`group-project/ui/tests/tooltip_contract.gd`](group-project/ui/tests/tooltip_contract.gd) verifies live figure composition, `why_not()` refusals, `MAX_WIDTH` wrapping, and `0.1s` refresh across spent costs, spent uses, and freed references.
- [`group-project/ui/tests/layout_contract.gd`](group-project/ui/tests/layout_contract.gd) tests 3-, 4-, and 5-ability loadouts inside `Actions` at 640x480 without overlapping `UnitInfo`.

##### Your Contribution

I designed and implemented `CombatHud`, `AbilityBar`, `AbilityButton`, `UsesPips`, `GameTooltip` / `TooltipText`, `CombatView` / `GridOverlay`, `game_theme.tres`, and the UI contract tests. Vijit built `CombatManager` and `DialogueBox`/`Menus`; Macie created `combat_sheet.png` and supplied the font.

##### Supporting Evidence

- [`group-project/ui/hud/ability_bar.gd`](group-project/ui/hud/ability_bar.gd), [`ability_button.gd`](group-project/ui/hud/ability_button.gd), and [`combat_hud.gd`](group-project/ui/hud/combat_hud.gd)
- [`group-project/ui/tooltip/game_tooltip.gd`](group-project/ui/tooltip/game_tooltip.gd) and [`tooltip_text.gd`](group-project/ui/tooltip/tooltip_text.gd)
- [`group-project/ui/tests/combat_hud_contract.gd`](group-project/ui/tests/combat_hud_contract.gd), [`tooltip_contract.gd`](group-project/ui/tests/tooltip_contract.gd), [`layout_contract.gd`](group-project/ui/tests/layout_contract.gd)
- [`6d0ce57`](https://github.com/TicTakKing/ECS179_Group_Project/commit/6d0ce57), [`4ece7c8`](https://github.com/TicTakKing/ECS179_Group_Project/commit/4ece7c8), [`e51c806`](https://github.com/TicTakKing/ECS179_Group_Project/commit/e51c806)

#### Competency Claim: Game Design Reasoning (Developed — draft pending `#74` LoS agreement and implementation)

**Name:** Logan Hillyer  
**GitHub Username:** `12to-the12`  
**Competency:** Game Design Reasoning (Game Design) — Developed  
**Relevant Game System(s):** `AbilityData.needs_clear_line`, `PathGrid` / `GridModel`, `CombatManager`, `CombatView` / `GridOverlay`, `TooltipText`

##### Claim

> **Pending (`#74`):** Enforcing `AbilityData.needs_clear_line` requires team agreement (`DommyMM` / `vijitdua`) and implementation across `PathGrid` / `CombatManager` and `CombatView`'s attack-range overlay (`PRIORITY_ATTACK`) before this claim is finalized.

Today, [`AbilityData.needs_clear_line`](group-project/common/scripts/ability_data.gd#L20) is enabled on `bow.tres`, `zap.tres`, and `fireball.tres` and displayed in [`TooltipText._figures()`](group-project/ui/tooltip/tooltip_text.gd#L83-L84) as `"Needs a clear line"`, but combat targeting checks only Manhattan distance ([`AbilityData.in_range()`](group-project/common/scripts/ability_data.gd#L44-L46)). Because walls do not block shots, ranged characters (`Rook`: range 10, `Mira`: range 8) never face a tradeoff between spending `moves_left` to step into a firing lane and attacking from behind cover.

##### Technical Approach

Enforcing `needs_clear_line` connects three systems without duplicating wall checks:

1. **Grid LoS query (`GridModel` / `PathGrid`):** TODO — once `#74` settles the line-stepping rule, link the shared check against wall cells (units do not block sight per `AbilityData.gd:19`).
2. **Rules and AI (`CombatManager` / `AbilityCommand` / `AIController`):** TODO — link LoS enforcement in `AbilityCommand`, `CombatManager.why_not()`, and AI action scoring.
3. **Attack-range highlight (`CombatView` + `GridOverlay`):** [`CombatView.PRIORITY_ATTACK`](group-project/combat/combat_view.gd#L22) is reserved between `PRIORITY_REACH` and `PRIORITY_PATH` so the board highlight can render valid target cells directly from the agreed rule once `#74` lands.

##### Development and Iteration

- Prior state: `TooltipText` displayed `"Needs a clear line"` while `CombatView` deliberately omitted an attack-range overlay (`#64`) because drawing an unoccluded Manhattan diamond would disagree with the tooltip's LoS claim.
- Tradeoff once enforced: Combined with split movement (`MoveCommand` spending `moves_left` before and after acting), wall-blocked LoS forces low-armor ranged characters (`Rook`, `Mira`) to spend movement stepping around pillars to open a shot and retreating afterward instead of firing safely through walls.
- TODO — record the `#74` team agreement (corner rule, splash behavior) and any resulting code or balance changes.

##### Testing and Evaluation

- TODO — link tests in `test_rules.gd`, `test_ai.gd`, `tooltip_contract.gd`, and `combat_view_contract.gd` verifying wall-blocked vs. clear-line shots and attack-range highlight parity.

##### Your Contribution

- Documented the mismatch between `AbilityData.needs_clear_line` / `TooltipText` and combat rules (`#64`, `#74`) and reserved `CombatView.PRIORITY_ATTACK` (`combat_view.gd:22`).
- TODO — record the final split between Logan (`CombatView` highlight / `TooltipText`) and Vijit / Dominic (`CombatManager` / `PathGrid` / `AIController`) once `#74` lands.

##### Supporting Evidence

- [`group-project/common/scripts/ability_data.gd`](group-project/common/scripts/ability_data.gd#L17-L46) (`needs_clear_line`, `in_range`)
- [`group-project/ui/tooltip/tooltip_text.gd`](group-project/ui/tooltip/tooltip_text.gd#L83-L84) (`"Needs a clear line"`)
- [`group-project/combat/combat_view.gd`](group-project/combat/combat_view.gd#L22) (`PRIORITY_ATTACK`)
- TODO — add links to `#74` resolution commits and tests once implemented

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

## Dominic A

**GitHub:** `DommyMM`

### Main Role
### Sub-Role
### Contributions outside of roles.
### Joint contributions.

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
