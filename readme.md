# The title of your game #

<!-- SCAFFOLD. Adopted from the course template:
     https://github.com/dr-jam/GameplayProgramming/blob/master/ProjectTemplate-README.md
     The two worked example claims are not copied here; read them at that link.
     Everything in bold or in a comment is a prompt to be replaced, not content.
     `project.godot` still has config/name="Group Project" -- the game needs a real title,
     here and there. -->

## Summary ##

**A paragraph-length pitch for your game.**

## Project Resources

- Web-playable version: **not built yet** -- needs a Godot HTML5 export published to itch.io
- Trailer: **not made yet** -- the source video file also has to be submitted to Trailers
- Press Kit: **not made yet** -- host on GitHub or CS web space
- Proposal / initial plan: **link the team's copy here**

Also to be posted in Gameplay Programming Project Groups: this repository, the initial plan,
and the progress reports.

## Gameplay Explanation ##

**In this section, explain how the game should be played. Treat this as a manual within a game. Explaining the button mappings and the most optimal gameplay strategy is encouraged.**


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
  common/scripts/             InputController, DialogueRunner, TransitionController, IsoMetrics, PathGrid, Roll
  common/scripts/SHARED_INTERFACES.md   the contract between tracks (read before adding a signal)
  common/scenes/main.tscn     the scene that runs
  common/shaders/             tile, billboard (hit flash), selection marker, grid overlay,
                              transition (fade/wipe), iso_mesh.tres (drop-on material for any new mesh)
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
> commit/date below in the same commit. Last checked against `6a7200f` on 2026-12-04.

# External Code, Ideas, and Structure #

If your project contains code that: 1) your team did not write, and 2) does not fit cleanly into a role, please document it in this section. Please include the author of the code, where to find the code, and note which scripts, folders, or other files that comprise the external contribution. Additionally, include the license for the external code that permits you to use it. You do not need to include the license for code provided by the instruction team.

If you used tutorials or other intellectual guidance to create aspects of your project, include reference to that information as well.

Known so far, to be completed and licensed properly:

- CraftPix 32x32 four-direction character packs (purchased): the character art
- Epic RPG World Old Prison tileset (purchased): environment art
- Macie's UI sheets and the Simplified Gothic font, under
  [`group-project/ui/assets/`](group-project/ui/assets/); the font's licence is at
  [`group-project/ui/assets/fonts/LICENSE.txt`](group-project/ui/assets/fonts/LICENSE.txt)
- Generative AI: parts of this project were written with an AI coding assistant. The
  submission guide asks that this be distinguished from work written by hand, so each claim
  should say what was figured out and what was generated and then reviewed.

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

<!-- TODO: the dev merge with vijit's #33 -- see PR #34 -- and the shared interfaces
     agreed in common/scripts/SHARED_INTERFACES.md. Write up which parts were whose. -->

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

<!-- ROSTER TO CONFIRM: the four above are the GitHub accounts that have pushed commits
     or opened pull requests. The branches `Macie`, `Alex` and `Coco` exist with no distinct
     commit author of their own, so whoever those belong to needs a section here too.
     Macie is credited for the UI art and the character packs throughout SPEC and the
     commit history. Add or remove sections so this matches the actual team. -->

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
