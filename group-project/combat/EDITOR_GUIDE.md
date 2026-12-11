# Making abilities, statuses and feats in the Godot editor

How to add a new ability, status effect or feat, and get it into the game, without touching game code. Only feats need a short script. Everything else is Inspector work.

- **Reference:** [abilities/README.md](abilities/README.md) lists what exists and what every field means. [feats/README.md](feats/README.md) lists the feats and how the hooks run.
- **Paths** are inside `Project/group-project`. In the editor they appear as `res://...`.

## The pieces

| Piece | Type | Lives in | One file is |
|---|---|---|---|
| Status effect | `StatusEffectData` | `combat/status_effects/` | A timed effect: Slow, Poison, Shield |
| Ability | `AbilityData` | `combat/abilities/` | One thing a unit can do on its turn |
| Feat | a script extending `Feat`, plus a `Feat` resource | `combat/feats/` | A passive pick that bends the rules |
| Class sheet | `CharacterStats` | `entities/stats/` | A class's stats, starting abilities and level-up pool |
| Unlockable | `Unlockable`, stored inside a class sheet | `entities/stats/*.tres` | One card a class can be offered on level-up |

The flow is: **make the thing**, then **put it on a class**, then **try it**.

---

## 1. Make a status effect

Skip this if an existing status already does what you want. Reuse beats copies. Two abilities that apply `slow.tres` share one Slow.

1. In the **FileSystem** dock, right-click `combat/status_effects/` > **Create New** > **Resource**.
2. Search for `StatusEffectData`, pick it, and name the file after the effect, like `weakened.tres`.
3. Double-click it to open it in the Inspector, and fill in the fields:

| Field | What it does |
|---|---|
| `id` | Same as the file name. Feats and the AI find a status by this id, so two files with the same id count as the *same* status (Slow and Slow-long share `slow`) |
| `display_name` | What the player reads, in the unit panel and tooltips |
| `duration_turns` | How many of the carrier's own turns it lasts. It counts down at the **end** of each |
| `hp_per_turn` | HP lost (negative) or gained (positive) at the end of each of the carrier's turns |
| `armor_delta` | Added to the carrier's armor: +2 for a shield, −2 for a mark |
| `damage_delta` | Added to every hit the carrier deals: +1 for a blessing, −1 for a curse |
| `move_delta` | Added to the carrier's moves each turn. −99 pins them in place |
| `skip_turn` | On means the carrier loses its turn. This is Stun |
| `stacks` | Off (usual): reapplying only refreshes the duration. On: each application is its own copy |
| `color` | The colour its name pops up in over the fighter when it lands. Leave it unset for the element's colour, or red (harmful) or green (helpful) |
| `element` | What it is made of: Fire, Ice, Lightning, Poison, Bleed, Radiant or Nature. None for utility statuses |

Leave unused fields at 0 or off. A status with negative HP, armor, damage or moves, or `skip_turn` on, counts as **harmful**, which is what Cleanse removes.

**Durations.** A status you put on an *enemy* lasts through that many of the enemy's turns. A status you put on *yourself* counts the turn you cast it. For a buff to last until the end of your next turn, set `duration_turns` to 2.

---

## 2. Make an ability

1. Right-click `combat/abilities/` > **Create New** > **Resource** > `AbilityData`.
2. Name the file in snake_case, like `thunderclap.tres`.
3. Fill in the Inspector from the table below, working top to bottom.

| Field | What it does |
|---|---|
| `id` | Same as the file name. The code checks ability ids (for example, Splinter looks for `bow`) |
| `display_name` | The button and tooltip name |
| `cost` | Which part of the turn it uses: **Action**, **Bonus Action**, or **Action And Bonus** (the whole turn) |
| `target` | **Enemy** or **Ally** picks a unit. **Self** is the user. **Cell** picks a floor cell, for areas |
| `effect` | **Damage**, **Heal**, or **None** (no dice, only a status) |
| `min_range`, `max_range` | Grid steps from the user. Both 0 for Self. Both 1 is melee |
| `needs_clear_line` | On means a wall between user and target blocks it. Units never block |
| `dice_count`, `dice_sides` | `2` and `6` is 2d6. Use `dice_count` 0 for a status-only ability |
| `stat` | Whose modifier adds to the roll: Strength, Dexterity, Intelligence, or None |
| `area_radius` | 0 for a single target. Any bigger makes it an area |
| `affects` | Who an area catches: **Enemies**, **Allies** (the user included) or **All** |
| `area_shape` | **Square** (a 3×3 block at radius 1), **Diamond**, or **Cross** (four arms) |
| `status_chance` | Percent chance each target gets the status. 100 is always |
| `element` | What it is made of, for synergies. Its status must have the same element, or none. Weapon hits and utility stay None |
| `cleanses` | Removes every harmful status from each target |
| `status` | Drag a status `.tres` from the FileSystem dock onto this slot |

**Nothing else is needed for the player to read it.** The tooltip, the hover footprint and the level-up card are all built from these fields.

### Recipes

| You want | Set |
|---|---|
| A plain attack | `target` Enemy, `effect` Damage, a range, dice, a `stat` |
| A melee attack that walks in | `max_range` 1 on an Enemy ability. The walk-in is automatic |
| A heal on one ally | `target` Ally, `effect` Heal, `min_range` 0 (so it can be used on yourself) |
| A self buff | `target` Self, `effect` None, `dice_count` 0, `min_range` and `max_range` 0, a `status` |
| An ally buff | The same with `target` Ally and a range, like 0 to 4 |
| A debuff with no damage | `target` Enemy, `effect` None, `dice_count` 0, a `status`, maybe a `status_chance` under 100 |
| An attack that also applies a status | A normal attack, plus `status` and `status_chance` |
| A blast around a cell | `target` Cell, `area_radius` 1 or more, an `area_shape`, `affects` Enemies |
| A blast around yourself | The same with `min_range` and `max_range` 0. A click on your own cell aims it |
| An area heal or buff | `target` Cell, `affects` Allies, `effect` Heal or None |
| An area that ignores cover | `needs_clear_line` off. The blast itself still stops at walls |

### Things that bite

- **An area is stopped by walls.** A fighter is only caught if the line from the aimed cell to them is clear. Don't count on a cross reaching around a corner.
- **Damage goes through armor.** The damage span in the tooltip is *before* the target's armor. A hit does at least 1.
- **Limited uses don't go on the ability.** An ability file can't say "once per dungeon". The number goes on the class sheet (step 3) or on its `Unlockable` (step 4).
- **No dice means no roll.** An ability with `dice_count` 0 shows no dice on screen. Set `effect` to None for a status-only ability: a Damage ability with no dice would still deal its stat modifier.
- **Animations.** Heals and status-only abilities that don't target an enemy land with no attack swing. Everything else plays the class's `attack` clip, or its `bigattack` clip for area and non-Action abilities. A new animation isn't needed.

---

## 3. Give an ability to a class

There are two ways. Use the first to try something out, and the second for the real thing.

### a. Straight onto the class sheet (known from level 1)

1. Open the class sheet, like `entities/stats/mage.tres`.
2. In `abilities`, click **Add Element** and drag the ability onto the new slot. The first entry is the basic attack, so add yours after it.
3. If it has limited uses, add them to `uses`: click **Add Key/Value Pair**, drag the ability into the key and type the number.

The class's buttons show it at once, with no level-up. **Remember:** the NPCs you didn't recruit fight beside the boss using the class sheets, so they get it too. Check that 5 or 6 buttons still fit around a unit at the default zoom.

An **enemy** gets abilities the same way: add it to the enemy sheet's `abilities` (Slime, Spitter, Shaman, or a boss form). The AI scores it from its fields and uses it on its own. See "Enemy abilities" below.

### b. As a level-up choice (learned during a run)

Do this in step 4. Learned abilities belong to that party member, so recruited NPCs and the boss's backups don't get them.

---

## 4. Offer it on level-up

A class sheet's `pool` holds one **Unlockable** per card it can offer.

1. Open the class sheet and find `pool`.
2. Click **Add Element** and choose **New Unlockable**. Click it open.
3. Set `ability` to your ability, or `feat` to a feat (see step 5). Set exactly one.
4. Fill in the rest:

| Field | What it does |
|---|---|
| `min_level` | The earliest pick level it can appear at. Abilities use 2 and feats use 3 |
| `weight` | Relative chance to be drawn. 1 is normal |
| `max_takes` | How many times one member can take it. 1 is normal. 0 is no limit, for the +1 stat feats |
| `tags` | Words like `frost` or `melee`. Each earlier pick that shares a tag raises the chance: x2 for one, x3 for two |
| `requires` | Abilities that must **all** be taken first |
| `requires_any` | **At least one** of these must be taken first, like Shatter needing a way to Freeze |
| `uses` | Uses per dungeon for a limited ability. 0 is unlimited |

**How offers are drawn.** The pick at level 2 and 4 offers abilities, and level 3 offers feats. If the pool has none of the wanted kind left, it offers the other kind instead. A pick is three cards, drawn from what the class hasn't taken, and the same run always draws the same cards.

**Tags for builds.** Reuse the existing tags so your pick joins an existing build: `frost`, `poison`, `mark`, `melee`, `guard`, `range`. A new tag only helps if at least two cards share it.

Do this in every class sheet that should offer it. A feat for any class goes in all four.

---

## 5. Make a feat

A feat needs a short script, because its effect is a condition ("damage on a Slowed target...") that fields can't express.

### The script

1. Right-click `combat/feats/` > **Create New** > **Script**.
2. Set **Inherits** to `Feat`, give it the path `combat/feats/<id>.gd`, and click **Create**.
3. Replace the contents. The first line gives it a class name, which is how it shows up as a resource type later:

```gdscript
class_name ExecutionerFeat
extends Feat
## +3 damage against a target already under half HP


func modify_roll(ctx: AbilityContext) -> void:
	if ctx.ability.effect == AbilityData.Effect.DAMAGE and ctx.hp_before * 2 < ctx.target.data.max_hp:
		ctx.bonus += 3
```

**Indent with tabs**, and keep each `func` at the far left. Godot reports "Unexpected indent" otherwise.

### The hooks

Override only the hooks you need. For each target of an ability, they run in this order:

| Hook | When | Typical use |
|---|---|---|
| `modify_roll(ctx)` | Before the hit lands | Add damage or healing with `ctx.bonus` |
| `on_status_applied(ctx, effect)` | The ability put a status on the target | React to a status landing |
| `after_hit(ctx)` | The hit or heal landed. `ctx.amount` is what got through | Apply a status, splash, heal someone |
| `on_hit_taken(ctx)` | **The feat's owner** was hit. Here `ctx.target` is the owner | Counterattacks, last stands |
| `on_knockout(ctx)` | The ability knocked `ctx.target` out | Refund an action, spread a status |
| `on_turn_start(owner, fighters)` | The owner's turn begins | Buff neighbours, grant moves |

### What a feat can read, in `ctx`

| Field | Meaning |
|---|---|
| `ctx.actor` | Who used the ability |
| `ctx.target` | Who it landed on |
| `ctx.ability` | The `AbilityData` used. Compare `ctx.ability.id` to single one out |
| `ctx.roll` | The dice: `roll.total`, and `roll.faces[0]` for the first die |
| `ctx.rng` | The command's random numbers, for extra dice: `ctx.rng.randi_range(1, 6)` |
| `ctx.fighters` | Everyone in the fight |
| `ctx.statuses_before` | The ids of the target's statuses *before* the ability touched it |
| `ctx.hp_before` | The target's HP before the hit |
| `ctx.bonus` | What feats have added to this target so far. Add to it in `modify_roll` |
| `ctx.amount` | What got through, in `after_hit` and later |

And on a `Character`: `status_total(&"field")`, `has_status(&"id")`, `steps_walked()`, `moves_left`, `has_action`, `has_bonus_action`, and `data.stats` for its class sheet.

### Rules that keep feats safe

- **Hurt or heal someone other than the target with `ctx.hit(fighter, raw)` or `ctx.heal(fighter, amount)`.** Never `take_hit` or `heal` directly. That way the number shows when the ability lands, and not a moment early.
- **Remember things on the owner, not the feat.** One feat resource is shared by everyone who takes it. Use `owner.feat_memory[id] = true` for "already used", and erase it in `on_turn_start` to make it once per turn. A new fight clears it.
- **Feats don't chain.** Damage from a feat (a splash, a counterattack) and poison ticks run no hooks, so a feat can never set itself or another off.
- **Only party members have feats.** The AI never has to value a hidden bonus.
- **`Feat.neighbours(ctx.fighters, cell, side, except)`** lists the living fighters on one side one step from a cell.
- **To remove a status** from the target: `ctx.target.status_effects = ctx.target.status_effects.filter(func(e: StatusEffectData) -> bool: return e.id != &"slow")`.

For working examples, open `shatter.gd` (reading a status), `momentum.gd` (a once-per-turn memory), `splinter.gd` (a splash) and `riposte.gd` (reacting to being hit).

### The resource

1. Wait a moment, or click the editor window. Godot scans the new script. If **ExecutionerFeat** isn't offered below, use **Project > Reload Current Project**.
2. Right-click `combat/feats/` > **Create New** > **Resource**, and search for your class name (`ExecutionerFeat`).
3. Save it as `<id>.tres`, like `executioner.tres`. Fill in:
   - `id`: the file name. It's the key for the feat's memory, so **it must be unique**
   - `display_name`: the card title
   - `description`: the card text. Keep it to about one line, since three cards share the screen

Then add an Unlockable for it to the class pools (step 4), with `min_level` 3.

---

## 6. Try it

**Quickest, with no level-ups:** add the ability to a class sheet's `abilities` (step 3a), then run the game and start a fight. For a feat, add it to a fighter's `feats` in a test (below), since feats come only from level-ups.

**Through the real flow:**
1. Add the Unlockable to a class pool (step 4).
2. Run the game, start a fight and win. XP comes from defeated enemies: Slime 10, Spitter 12, Shaman 15, and 75 for a recruitable NPC you fight.
3. A member who reaches 25 XP (level 2), 65 (level 3) or 130 (level 4) gets the picker. Your card may not show up, since a pick draws three from the whole pool. To force it, temporarily set the pool to only the cards you're testing.

**Skipping the grind:** `common/scripts/debug_harness.gd` has a **P** key that grants exactly enough XP for the next level. It's switched off. To use it, set `ENABLED` to `true` and add the script as a child of the Main node, **and revert both before you commit.**

**Checking it works headless.** From `group-project`, use the Godot 4.7.2 `_console` build, and wrap each run in `timeout`:

```
godot --headless --path . --script tests/test_flow.gd
godot --headless --path . --script tests/test_rules.gd
godot --headless --path . --script tests/test_ai.gd
godot --headless --path . --script tests/test_boss.gd
```

Add a check to `tests/test_flow_runner.gd` for anything with rules in it. `_test_shatter` and `_test_feat_hooks` are the models: build two fighters with `_fighter(...)`, give one the feat with `fighter.data.feats.append(load("res://combat/feats/<id>.tres"))`, run `AbilityCommandScript.new(user, target, ability, null, everyone).execute()`, and check the result.

**Then check the damage.** Hover the button and read the tooltip's span. Compare it with the class's other abilities: a basic attack averages about 8 to 10, and enemies have roughly 7 to 10 HP.

---

## Enemy abilities

Enemies take the same `AbilityData` files. Add one to an enemy sheet's `abilities`, and the AI uses it.

- **The AI scores each option** from expected damage, knockout chance, status value, and a small penalty for limited uses. It judges a status by its numbers, so a Slow on an already-Slowed target is worth nothing.
- **`status_weight`** on its AI profile (`combat/ai/profiles/`) scales how much it values statuses.
- **A status-only ability** is worth only its status, so give enemies those sparingly.
- **An area** is scored as if it hit only the fighter it aims at, so the AI under-uses areas.
- **Check the balance.** New enemy statuses make fights harder. After a change, run `tests/test_ai.gd` and `tests/test_boss.gd` a few times, and play a couple of fights.

---

## Endless mode

The title's **Endless** button starts a run with no ending: floors keep coming, each a little bigger, and the party meets its recruits on random early floors. Every number for it is in one file, `common/endless_config.tres`. Select it and edit the fields in the Inspector. A field you leave alone keeps the default written in `common/scripts/endless_config.gd`.

| Field | What it does |
|---|---|
| `start_map_size`, `grow_every`, `max_map_size` | The first floor's side length, one more every this many floors, and the cap. 16 gives about 170 walkable cells |
| `first_floor_fights`, `floors_per_extra_fight`, `max_fights` | How many ordinary fights a floor aims for: this many on floor 1, one more every few floors, up to the cap. This, not the map size, is what sets how crowded a floor is |
| `fight_spacing` | Fights are also spread at least this many walkable cells apart, which only matters on a small floor |
| `first_boss_depth` | The first floor that can hold a boss |
| `extra_boss_every`, `max_bosses` | The most bosses a floor can hold: 1 from `first_boss_depth`, one more every this many floors, up to the cap. Each floor rolls 0 to that many from its seed, and each boss is its own marker on top of the ordinary fights |
| `boss_xp` | XP each boss is worth |
| `floors_per_enemy_level` | Enemies gain a level this often. Each level is one pick from their sheet's `pool`: an ability or a +1 stat |
| `extra_enemy_every`, `max_extra_enemies` | An extra fighter joins every ordinary pack this often, up to the cap |
| `earliest_recruit_floor`, `latest_recruit_floor` | Each recruit's first floor is rolled once per run inside this window |
| `recruit_level_lag` | A recruit joins this many levels below the party's lowest member. 0 is level with them |
| `level_xp` | Total XP for levels 1, 2, 3 and so on, quicker than story's 0, 25, 65, 130 |
| `xp_step_start`, `xp_step_growth` | Past the table, XP for the next level, and how much more each level after costs. Story mode stops at level 4 |
| `kill_bonus_share` | The share of a victim's XP the party member who landed the killing blow earns on top of the split. Only an ability's own damage counts, so poison ticks and a feat's splash don't |
| `hp_per_level` | Max HP a party member gains at each level-up, arriving full. Enemies get it too, but only once every `enemy_levels_per_hp` levels |
| `enemy_levels_per_hp` | An enemy gains `hp_per_level` max HP once every this many of its levels (2) |
| `armor_per_dexterity` | Points of DEX for each point of armor: 2 means every second point of DEX adds 1 armor |
| `intelligence_per_damage` | Points of INT for each +1 damage on every damaging ability, never on heals: 3 means every third point |

**Level HP and stat passives.** In endless mode every level-up adds `hp_per_level` max HP (1) to every class alike, arriving full. DEX and INT also do something on their own, the way STR's +2 max HP does: every `armor_per_dexterity` points of DEX (2) add 1 armor, and every `intelligence_per_damage` points of INT (3) add 1 damage to each hit of a damaging ability. A very low INT (-3 or less) takes damage off instead. Points from +1 stat feats count, and enemies on endless floors get the passives too, so a Spitter's 2 DEX is 1 armor. Story mode uses none of this.

**The party's endless stats** are the sheets in `entities/stats/endless/`: +1 in the class's damage stat and 0 elsewhere, and a `base_hp` of their own, so an endless class can have more or less HP than its story sheet. Each one sets `pool_source` to its story sheet, so it offers the story sheet's level-up cards as well as its own, and a new card added to a story sheet shows up in both modes. To give endless mode a card of its own, add an `Unlockable` to the endless sheet's `pool`. The three +1 stat feats are there, with `max_takes` 0 so a member can take them again and again.

**Making an enemy level up.** Enemies level by floor, not by XP, and each level is one pick from their class sheet's `pool` (`entities/stats/slime.tres`, `spitter.tres`, `shaman.tres`, `boss.tres`), drawn the way the party's are. Abilities come on even levels and +1 stat feats on odd ones, and once the abilities run out every level is a stat. Put an ability `Unlockable` in the pool with `min_level` for the enemy level that first allows it, and `uses` for a limited one. Each pool also holds the three +1 stat feats (`max_takes` 0), with the class's main stat weighted 3, so leveled enemies grow into the same STR/DEX/INT passives as the party. Story mode never reads these pools.

---

## When something goes wrong

| Symptom | Likely cause |
|---|---|
| The new feat class isn't in the **New Resource** list | Godot hasn't scanned the script yet. Click the editor window, or **Project > Reload Current Project**. Check the script has a `class_name` and no parse error |
| "Unexpected indent" or "Parse Error" in a feat | Spaces instead of tabs, or a `func` that isn't at the far left |
| A button is greyed out | Its `cost` is already spent this turn, or its uses are 0. Check the tooltip's red line |
| The ability does almost nothing | `effect` and the dice disagree (Damage with `dice_count` 0 deals only the stat modifier), or `status_chance` is 0 |
| An area hits nobody | `affects` is set to the wrong side, or a wall is between the aimed cell and the targets |
| A feat never triggers | The wrong hook for the situation, or it was never added to the member's `feats`. Remember `on_hit_taken` is about the owner being *hit*, not hitting |
| The same card can't be offered twice | By design: a taken ability or feat is removed from the pool |
| A card never appears | Its `requires` aren't taken yet, `min_level` is above the pick level, or it's the wrong kind for the level |
| The level-up card text is cut off | Shorten the feat's `description` |
| Git shows changes to files you didn't edit | Godot rewrites resources it re-saves. Run `git diff`, and revert any file you didn't mean to change |
