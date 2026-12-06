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

`InputController` is the only node that reads `Input`. It publishes intents, `CellCursor`
resolves them against whichever `GridModel` is current, and from there a click or hover is
a cell that something in the active state decides what to do with. Nothing queries the grid
twice, and the HUD holds no copy of the rules.

```mermaid
flowchart TB
  MOUSE["mouse / keyboard / gamepad"] -->|"cell_selected / cell_hovered"| CUR
  CUR["CellCursor<br/>drops off-map cells, attaches cell info"]
  CUR -->|"EventBus.cell_clicked(cell, info)"| UM["UnitMover<br/>in EXPLORATION"]
  CUR -->|"EventBus.cell_clicked(cell, info)"| HUD["CombatHud<br/>in COMBAT (+ hover readout)"]
  CUR -->|"EventBus.cell_hovered(cell, info)"| CV["CombatView"]
  HUD -->|"move_current(cell)<br/>use_ability(ability, target)"| CM["CombatManager"]
  CM --> CQ["CommandQueue<br/>MoveCommand / AbilityCommand"]
  CQ -->|"find_path, other fighters blocked"| PF["Pathfinder"]
  CQ -->|"sets cell"| CH["Character<br/>places via IsoMetrics (combat grid is terrain-only)"]
  CH -->|"hp_changed"| HF["HitFeedback<br/>flash, hitstop, numbers"]
  CM -->|"turn_started<br/>combat_state_changed"| EB["EventBus"]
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
  combat/                     CombatManager, CombatView, HitFeedback, Battlefield, TurnQueue, CommandQueue, commands/, ai/
  combat/abilities/*.tres     one resource per ability: cost, dice, stat, range
  entities/                   Character, Billboard, CharacterDefinition
  entities/characters/*.tres  hero, rook, mira, slime, boss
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
> commit/date below in the same commit. Last checked against `291cf2e` on 2026-12-06.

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

<!-- TODO: competency claims. Use the syllabus competency names and levels, not the area
     names above. Candidate evidence, to be sorted into claims rather than listed:
     the theme contract auditing every texture and failing on a stray theme_override_*;
     the HUD keeping no copy of the rules, with its contract fighting the real encounter
     through main.tscn rather than a mock; the tooltip refresh-over-close decision;
     unit_mover_contract and the three bugs each re-broken to watch the test fail;
     the load_steps and detect_3d/compress_to problems in the #33 merge, neither of which
     git reported as a conflict. -->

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
     attribute to "Coco" was committed by Coen King in 9d81099. -->

# Template for Claims

The purpose of a competency claim is to demonstrate what you
know and what you are able to do as a gameplay programmer. 
The work you did, your reasoning about that work, and the
process by which you arrived at your implementation are all
of interest to the instruction team.

A good claim is grounded in the work you did over the course
of the project. Make liberal use of the history of your
repository. Links to earlier versions of your code, changes
between versions, discussions with your teammates, and the
resolution of issues are particularly useful. Don't make us
hunt through your repository to find evidence of your work.

You may use the same game system as the basis for multiple
competency claims as long as each claim demonstrates a
distinct competency.

The questions are meant to guide your writing; you do not need
to answer each one individually. Not all questions will be
relevant to all claims.

Be concise sand provide few well-explained technical decisions with
good supporting evidence.

```
### Competency Claim: [Name of Competency] [Level]

**Name:**  
**GitHub Username:**  
**Competency:**  
**Relevant Game System(s):**  

#### Claim

What competency are you claiming? Briefly describe the work you
did on the game that demonstrates this competency. Be specific
about what you are claiming to know and be able to do.

#### Technical Approach

Describe the problem you were trying to solve and how you went
about solving it.

- What were the gameplay and technical considerations?
- What techniques, algorithms, data structures, or software
  design patterns did you make use of?
- Why did you choose this approach? What other approaches did
  you consider?
- How does your work fit into the other systems of the game?

Include links to the relevant portions of the codebase as part
of your explanation. Use links to specific lines of code,
functions, scenes, and resources where appropriate.

#### Development and Iteration

Describe the evolution of your work over the course of the
project. The final implementation is only part of what we are
interested in here. How did you arrive at it?

Some things worth discussing:

- Your initial approach to the problem.
- Problems you encountered and how you went about solving them.
- Changes to your implementation and the reasoning behind them.
- Approaches that did not work out.
- Changes made as a result of playtesting or feedback from
  your teammates.
- Refactoring and integration with other game systems.

Make liberal use of links to commits, comparisons between
commits, pull requests, issues, prototypes, and other artifacts
of your development process. Explain what is of interest in
each of the things you link to.

#### Testing and Evaluation

How do you know your implementation works? Does it accomplish
what you wanted it to from both a technical and a game design
perspective?

Include evidence of testing, debugging, and/or playtesting.
Discuss any interesting edge cases, shortcomings of your
implementation, or problems that remain unsolved.

### Your Contribution

Be clear about what work was yours, particularly when working
on a system with other members of your team.

Identify any significant use of existing code, engine
functionality, third-party libraries, tutorials, or generative
AI. What did you make use of and what did you have to figure
out or implement yourself?

#### Supporting Evidence

Include any additional evidence that would be useful in
assessing your claim that has not already been linked above.

- [Link] - Description of what this demonstrates.
- [Link] - Description of what this demonstrates.
- [Link] - Description of what this demonstrates.
```
