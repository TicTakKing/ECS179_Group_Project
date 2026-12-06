# Shared interfaces (Vijit / issue #16)

Contracts other tracks should plug into. Prefer `EventBus` signals over hard node paths.

| Producer | Consumer | Contract |
|----------|----------|----------|
| Exploration / Logan | Game logic | `EventBus.encounter_started(dict)` |
| DialogueRunner | Combat | fight outcome → `encounter_started` |
| CombatManager | UI / Audio | `combat_ended(won)` |
| Combat commands | UI / VFX / Audio | `EventBus.fighter_moved(actor, path)` after each move, `ability_used(actor, target, ability, amount)` after each ability, for walks, hits and damage numbers |
| AbilityCommand | CombatAnimator | `ability_resolving(actor, target)` opens a presentation HP snapshot before the command applies its effects. `ability_resolved(actor, target)` closes it after `ability_used` or `ability_area_used` listeners finish. |
| AbilityCommand | Combat presentation | `ability_rolled(actor, ability, roll)` emits once per cast. `ability_area_used(actor, cell, ability, impacts)` gives the animator one cast with all of its impacts. |
| GameManager | Everyone | `state_changed`, `TRANSITIONS` |
| PartyManager | Combat / UI | `party_changed`, snapshot APIs |
| Pathfinder | MoveCommand / AI | `find_path`, `is_walkable`, `distance` — wraps `PathGrid` over the world `GridModel` |
| AIPort | CombatManager | `build_turn(actor, foes, allies)` returns the turn's commands, planned by `AIController` (#13), with other fighters' cells blocked |
| Alex procgen | GameManager | `DungeonData` → `load_dungeon` → `TileController` rebuilds the grid |
| GameManager | PartyManager | `dungeon_loaded` refills every member's per-dungeon ability uses |
| TileController | Everyone | `EventBus.grid_ready(GridModel)` whenever the world grid is created or swapped |
| CellCursor | Combat / exploration | `EventBus.cell_clicked(cell, info)`, `cell_hovered(cell, info)`, `cell_hover_cleared` |
| Boss cell | GameManager | `start_boss_encounter()` |
| Recruiting an NPC in the world (#50) | PartyFollow | `add_follower(unit)` puts the NPC's world body at the back of the line, `remove_follower(unit)` takes it out |
| Macie UI | Main / DialogueRunner | `request_retry`, `choose_recruit` / `choose_fight`, pause |
| Macie UI | `ui/menus.tscn` | pause / game over / victory menus already wired; restyle nodes, keep names |
| Logan combat UI | CombatManager | `EventBus.turn_started(actor)`, `current_actor`, `move_current(cell)`, `use_ability(ability, target)`, `use_ability_at(ability, cell)`, `end_turn()`; set `auto_play_party = false` |
| CombatManager | UI / combat view | `EventBus.fighters_joined(fighters)` when fighters enter a fight under way, such as a boss's adds, already in `turn_order()` |
| CombatManager | UI / combat view / visuals | `EventBus.form_changed(actor, form)` when a fighter takes another class sheet mid-fight, such as the boss's next form, for its change animation |
| Audio #15 | AudioManager | drop files at `res://audio/music/<key>.ogg` / `res://audio/sfx/<key>.ogg` |
| Anyone adding abilities | AbilityData / CharacterStats | new `.tres` in `combat/abilities/` (cost, dice, stat, range); add it to a preset in `entities/stats/` and set per-dungeon `uses` there |
| InputController | Everyone | single owner of raw input — subscribe, never read `Input` or add `_input` |
| InputController | Camera rig | `camera_rotate_requested(steps)`, `camera_zoom_requested(steps)` |
| InputController | Movement | `move_axis_changed(Vector2)`, screen-space, deadzoned |
| InputController | Combat / exploration | `cell_hovered(cell)`, `cell_selected(cell)`, `confirm_pressed`, `cancel_pressed`, `pause_pressed` |
| Anything that tweens | InputController | `lock(reason)` / `release(reason)` while a tween or transition owns the screen |

Encounter dict keys: `id`, `enemies` (`id`, `name`, `stats` as a `CharacterStats` preset from `entities/stats/`), `is_boss`.
An enemy entry can also carry `adds`, more enemy entries it calls once, at the end of the turn that drops it to `adds_at`
(a fraction of its max HP, 0.5 when left out). An add with `unless_recruited` stays away if the party has that character.
An enemy entry's `phases` are forms it takes as its HP falls, each `{"below": fraction, "stats": CharacterStats}`, keeping
its share of HP, rounded up. A blow past several goes straight to the deepest. The boss's are in `EncounterData.boss_stub()`.

Input actions are named in project settings — `move_*`, `confirm`, `cancel`, `pause`,
`select`, `camera_rotate_*`, `camera_zoom_*`. Bind to the action, never to a keycode, and
add new actions there rather than reading keys directly. `InputController.context` follows
`GameManager`, so an intent only fires in the state it belongs to.

Sprite sheets: a `Billboard` has two sizes, and they are not the same number. `size_px` is
the frame region, padding and all, which is 64x64 for the archer. `body_px` is the
character inside it, which is `Rect2i(16, 15, 32, 32)` -- a 32x32 character, one cell.
Characters are one cell unless someone says otherwise; a 64px frame is room for the attack
poses to reach into, not a two-cell sprite. Set both, and read `footprint_px()` rather than
`size_px` for anything that cares how much grid a sprite covers. Leave `body_px` empty for
art drawn tight to the cell.

Animating a billboard: set `frames` to a `SpriteFrames` and `animation` to the name to
play, as `world.tscn` does with `archer_frames.tres`. The billboard steps the animation
itself at the speed the resource declares, so there is no `AnimationPlayer` and nothing to
call per frame. Do not expect an `AtlasTexture` to work anywhere else in 3D: binding one to
a shader's `sampler2D` binds its whole sheet and silently drops the region, which is why
`billboard_sprite.gdshader` takes the frame's window as a separate `region` uniform. Any
other 3D shader that wants to draw one frame off a sheet needs the same treatment.

Renderer: the project is `gl_compatibility`, on desktop and mobile both, and that is
deliberate rather than left over — the submission needs a Web build on itch.io (#47), and
WebGL2 is what that means. Anything a shader or an effect wants has to exist there. Available:
glow, omni and spot shadows, depth and height fog, two reflection probes per mesh, and a
simplified SSAO since 4.6. Not available on any renderer in WebGL2: volumetric fog,
screen-space reflections, decals, SDFGI, VoxelGI, SSIL, PCSS soft shadows, compute shaders
and ray tracing. So the lighting model shapes `N.L` in the shaders by hand rather than
reaching for a global-illumination feature, and derives sprite normals from the UV and the
billboard basis instead of sampling normal maps, of which the project has none. Check this
list before planning an effect; switching to Forward+ would cost the Web build.

Grid (`levels/grid/`): `GridModel` is the single source of truth for each cell's terrain
(`TileType`: void / floor / wall) and who stands on it. Read it, never keep a copy.
- **Generation** only fills `DungeonData` and calls `GameManager.load_dungeon(data)`.
  `GridModel.from_dungeon_data` turns `walkable_cells` into floor and walls them in. Spawns
  and encounters stay on `DungeonData`.
- **Characters**: a `Billboard` or `Character` whose `grid` is set keeps the occupant registry
  current through its `cell` setter. `TileController` sets it for everything under the
  world's `Characters` node. A node leaving the tree drops off the grid by itself.
- **Splash / ranges**: `grid.occupants_in(grid.cells_in_area(center, radius, shape))`.
  The grid does the geometry, and combat applies the effect.
- **Clicks** arrive on `EventBus.cell_clicked` already filtered to the map, with `info` from
  `GridModel.describe(cell)`: `cell`, `in_bounds`, `terrain`, `walkable`, `occupants`.
- **Pathfinding** treats walls and other occupants as blocked, but never the two ends.
  `Pathfinder` routes with Dominic's `PathGrid`, built from the model's walkable cells, so
  there is one algorithm for combat, the AI and exploration. When the combat UI needs a
  move-range query, expose `PathGrid.reachable` through `Pathfinder` rather than writing
  another BFS. With no grid loaded it falls back to a straight step-by-step route over open
  floor, one cell per step, so `MoveCommand`'s per-step move budget still holds. `blocked`
  is a `Dictionary[Vector2i, bool]`, the same type `PathGrid` takes.
- **Combat** has no battle grid yet: fighters path over the world grid, aren't on its
  occupant registry, and block each other only through the `blocked` cells `AIPort` passes.
  Loading a dungeon doesn't move anyone either; placing characters is spawn logic's job.
- **Looks**: `TileAtlas` maps terrain to atlas rows (`TOP_ROW`) and picks the variant per
  cell (`variant`). New art or autotiling goes there, not into `TileType`.

Floor tiles: `TileAtlas` cuts the six tiles `GridRenderer` samples out of the old-prison pack
by 32px cell coordinate -- the pack's sheets are scattered autotile blocks with transparent
gutters, so nothing indexes into them directly. Cobble floor and cut-stone block tops come
off `tileset_terrain.png`, riser faces off `wall_2_3_tiles_tall.png`.

Pixel art: set `detect_3d/compress_to=0` on any texture that will appear in the 3D world.
Left at its default, Godot reimports it VRAM-compressed on first 3D use and the art comes
out smeared.

Text scenes (`.tscn` / `.tres`): never put a `#` comment in one. Godot's text parser does
not treat `#` as a comment. A `#` line silently swallows whatever is on the line after it
— a property, or a `[node]` header and everything under it — and nothing is printed: no
error, no warning, and the scene still loads. Above a section header it fails louder, and
differently: the parser reads the `#` as the start of a hex colour, so the load dies with
`Invalid color code: #`.

The quiet case is the one that cost us. `world.tscn`'s `SunLight` carried a comment
explaining why its shadows use a single split, and the comment ate the
`directional_shadow_mode = 0` under it, so the light loaded at the engine default of 2 and
every shadow in the game rendered in the four-split PSSM mode the comment said had been
rejected. A scene that loads clean and behaves wrong is the worst failure shape this
project has hit, because nothing surfaces it. Moving the comment below the property it
explains is not a fix: it then eats the next line, which is somebody else's property. So
the rule is no `#` at all. Explain a scene in the `.gd` that owns it, which the editor
forces anyway by stripping comments on save. `common/tests/scene_contract.tscn` scans
every `.tscn` and `.tres` in the project for an unquoted `#`, standalone or trailing, and
exits non-zero on one.
