# Abilities

One file per ability: `combat/abilities/<id>.tres`, an `AbilityData` resource. A unit's
loadout is the `abilities` array on its sheet in `entities/stats/`. Statuses live in
`combat/status_effects/` as `StatusEffectData` resources.

- **From the start:** each class's first two abilities, plus the enemy and boss abilities.
- **Learned on level-up:** the abilities marked *new*. Each sits in its class sheet's `pool` as an `Unlockable`.
  - Winning a fight shares the defeated enemies' XP between the party: Slime 10, Spitter 12, Shaman 15. The boss gives none.
  - An NPC you fight instead of recruiting is worth 75 XP (`PartyManager.NPC_FIGHT_XP`).
  - A recruit joins with a quarter of the lowest member's XP (`RECRUIT_XP_SHARE`). They owe a pick for any level that reaches.
  - Levels 2, 3 and 4 need 25, 65 and 130 XP (`PartyManager.LEVEL_XP`). Each level-up offers 3 cards from the pool, and the player takes one.
  - Learned abilities belong to that party member. The boss's backup fighters don't get them.
  - The Unlockable's `uses` sets a learned ability's uses per dungeon.

> Step by step in the editor, with a worked feat: [../EDITOR_GUIDE.md](../EDITOR_GUIDE.md).

## How to read an entry

| Field | Meaning |
|---|---|
| **Cost** | **Action**, **Bonus** (bonus action), or **Both** (takes the whole turn). Each is usable once per turn. |
| **Range** | Grid steps from the user, counted along the grid with no diagonals. "Self" is range 0. |
| **Clear line** | A wall between the user and the target blocks it. Units never block. |
| **Roll** | Dice plus the user's modifier for one stat. The span shown is for the class that uses it. |
| **Area** | Everyone the footprint covers around the aimed cell, out to the radius (see below). Walls stop the spread. |
| **Catches** | Who an area hits: **enemies**, **allies** (the user included), or **everyone**. |
| **Status** | Applied to every target hit. A percentage is rolled separately for each target. |
| **Element** | What the ability is made of (see Elements below). Shown in its tooltip. An elemental ability only applies a status of the same element, or one with none. |
| **Uses** | Limited abilities have uses per dungeon. A new dungeon, from the start or down the stairs, refills them. |
| **Push** | The target is shoved this many cells straight away from the user, along the longer axis (x on a tie). A wall, the edge of the floor or any other fighter, standing or downed, stops it, and a push stopped short deals 1d6 more. |
| **Teleport** | The user moves to the aimed cell. It must be empty: no fighter, downed or standing, and no bystander. |

**Armor.** A hit's damage is multiplied by `10 / (10 + armor)`, rounded, and is always at least 1.
- A 10-point hit does 10 to armor 0, 7 to armor 4, and 5 to armor 10.
- Shield, Braced and Marked add to armor for as long as they last.
- Heals ignore armor and stop at max HP.

**Melee walk-in.** An ability aimed at an enemy with range 1 is melee: Sword, Shield Bash, Charge and Bash. The player can click a target further off, and the fighter walks in and strikes, if their moves reach a cell next to the target.

**Area shapes**, shown at radius 1 and 2 (`X` is the aimed cell, `#` is covered):

```
 Square 1    Diamond 1   Cross 1      Diamond 2      Cross 2
  # # #        . # .      . # .      . . # . .      . . # . .
  # X #        # X #      # X #      . # # # .      . . # . .
  # # #        . # .      . # .      # # X # #      # # X # #
                                     . # # # .      . . # . .
                                     . . # . .      . . # . .
```

**Walls stop an area.** A fighter in the footprint is only hit if the line from the aimed cell to them is clear, by the same rule as a clear-line attack. So a Lightning Lance aimed beside a wall stops at the wall. The hover footprint shows only the cells the blast reaches.

A **self-centred** area (range "self") is aimed at the user's own cell. If it catches enemies, it doesn't hit the user.

## Status effects

**Duration** counts the carrier's own turns, and each turn's count comes off at its **end**.
- **On an enemy:** a 1-turn Slow or Stun covers its next turn.
- **On yourself:** the turn you cast it counts. A 2-turn buff lasts until the end of your next turn, so it covers the enemy turns in between.
- **Reapplying:** a status that's already on the target refreshes to the longer duration; it doesn't stack.
- **Movement changes** (Slow, Haste, Rooted) also count on the turn they're applied.

| Status | File | Effect | Turns | Harmful |
|---|---|---|---|---|
| Stun | `stun.tres` | Loses its turn. The word "Stunned" floats up | 1 | yes |
| Slow | `slow.tres` | −2 moves | 1 | yes |
| Slow (long) | `slow_long.tres` | −2 moves. Same id as Slow, so it refreshes rather than stacks | 2 | yes |
| Rooted | `rooted.tres` | Can't move | 1 | yes |
| Poison | `poison.tres` | −2 HP at the end of each turn (6 total) | 3 | yes |
| Poison (light) | `poison_light.tres` | −1 HP at the end of each turn (2 total) | 2 | yes |
| Marked | `marked.tres` | −2 armor | 2 | yes |
| Bane | `bane.tres` | −1 damage on each hit it deals | 2 | yes |
| Shield | `shield.tres` | +2 armor | 2 | no |
| Braced | `braced.tres` | +3 armor | 2 | no |
| Bless | `bless.tres` | +1 damage on each hit it deals | 3 | no |
| Haste | `haste.tres` | +2 moves | 1 | no |
| Regen | `regen.tres` | +2 HP at the end of each turn (6 total) | 3 | no |
| Bleed | `bleed.tres` | −2 HP at the end of each turn (6 total). Its own status, so it runs beside Poison | 3 | yes |
| Saving Grace | `saving_grace.tres` | The first hit that would knock the carrier out leaves them on 1 HP instead, and ends the status. One save, not one per hit | 10 | no |
| Burning *new* | `burning.tres` | −2 HP at the end of each turn (4 total). Fire | 2 | yes |
| Freezing *new* | `freezing.tres` | −2 moves, the same numbers as Slow. Ice. Shatter looks for this one | 1 | yes |

## Elements

Every ability has an element: its damage type, which later synergies will read. Most elemental abilities apply no status, and the element alone says what kind of damage they deal. Fire, Ice, Lightning and Poison belong to the Mage so far. Bleed, Radiant and Nature are for the other classes. Weapon hits, healing and buffs have none.

| Element | Abilities | Status | Chance |
|---|---|---|---|
| Fire | Fireball | Burning | 50% |
| Ice | Ray of Frost, Frost Nova | Freezing | 100% |
| Lightning | Zap, Lightning Lance | none | |
| Poison | Poison Spray, Spit | Poison | as before |
| Bleed | Savage Attack | Bleed | as before |
| Radiant | Smite, Radiance | none | |
| Nature | Pinning Shot, Gust of Wind | Rooted (Pinning Shot) | as before |

Ensnaring Shot and the Slime's Bash keep a plain Slow, which has no element.

"Harmful" is what Cleanse removes.

---

## Fighter

STR +3, armor 4, 5 moves, 24 HP.

| Ability | Cost | Target | Range | Roll | Area | Status | Uses |
|---|---|---|---|---|---|---|---|
| Sword | Action | Enemy | 1 (melee) | 2d6+3 (5–15) | | | |
| Health Potion | Bonus | Self | self | 2d6 (2–12) heal | | | 2 |
| Shield Bash *new* | Action | Enemy | 1 (melee) | 1d6+3 (4–9) | | Stun, 60% | |
| Cleave *new* | Action | Cell | 1 | 1d8+3 (4–11) | Cross 1, enemies | | |
| Whirlwind *new* | Action | Cell | self | 1d10+3 (4–13) | Square 1, enemies | | 1 |
| Charge *new* | Both | Enemy | 1 (melee) | 2d8+3 (5–19) | | | |
| Savage Attack *new* | Action | Enemy | 1 (melee) | 1d8+3 (4–11) | | Bleed | 3 |
| Brace *new* | Bonus | Self | self | none | | Braced | |

- **Sword:** the Fighter's basic attack. A heavy swing at an enemy next to them.
- **Health Potion:** drink to heal yourself. No stat modifier applies.
- **Shield Bash:** a lighter hit than the Sword, with a 60% chance to Stun, making the target lose its next turn. It's melee, so it walks in.
- **Cleave:** aim at a cell beside you. Hits every enemy on that cell and the four cells around it. Best when enemies line up or cluster at a corner.
- **Whirlwind:** a spin that hits every enemy in the 8 cells around you. 1 use per dungeon.
- **Charge:** the hardest single hit in the Fighter's kit, at the cost of the whole turn, so no Potion that turn. It walks in like any melee attack, so it reaches anyone the Fighter's moves can get beside.
- **Brace:** +3 armor until the end of your next turn. A bonus action, so you can still swing.
- **Savage Attack:** a plain swing that always leaves the target bleeding, 2 a turn for 3 turns, past armor. It walks in like any melee attack. 3 uses per dungeon.

## Archer

DEX +3, armor 2, 6 moves, 16 HP.

| Ability | Cost | Target | Range | Roll | Area | Status | Uses |
|---|---|---|---|---|---|---|---|
| Bow | Action | Enemy | 1–10, clear line | 2d4+3 (5–11) | | | |
| Health Potion | Bonus | Self | self | 2d6 (2–12) heal | | | 1 |
| Ensnaring Shot *new* | Action | Enemy | 1–10, clear line | 1d6+3 (4–9) | | Slow (long) | |
| Hunter's Mark *new* | Bonus | Enemy | 1–10, clear line | none | | Marked | |
| Pinning Shot *new* | Action | Enemy | 1–10, clear line | 1d4+3 (4–7) | | Rooted, 60% | |
| Volley *new* | Action | Cell | 1–10, clear line | 2d4+3 (5–11) | Diamond 1, enemies | | 1 |
| Fleet *new* | Bonus | Self | self | none | | Haste | |
| Medkit *new* | Action | Ally | 0–1 | 1d10 heal | | | 2 |

- **Bow:** the Archer's basic attack, from anywhere in sight up to 10 cells.
- **Health Potion:** as the Fighter's, with 1 use.
- **Ensnaring Shot:** a lighter shot that Slows the target for its next 2 turns (−2 moves each), to keep melee enemies off you.
- **Hunter's Mark:** a bonus action that drops the target's armor by 2 for its next 2 turns. Every hit on it lands harder, the whole party's included. Pair it with the Bow on the same turn.
- **Pinning Shot:** a light shot with a 60% chance to Root the target, so it can't move on its next turn. It can still attack whatever is next to it.
- **Volley:** arrows over a diamond of cells: the aimed cell and the four around it. 1 use per dungeon.
- **Fleet:** +2 moves this turn, straight away. For getting out of reach or into a firing line.
- **Medkit:** patch up yourself or an ally standing next to you. No stat modifier applies. It takes the action, so it's the Archer's turn spent.

## Healer

INT +3, armor 1, 4 moves, 14 HP.

| Ability | Cost | Target | Range | Roll | Area | Status | Uses |
|---|---|---|---|---|---|---|---|
| Smite | Action | Enemy | 1–5, clear line | 1d8+3 (4–11) | | | |
| Mend | Bonus | Ally | 0–4 | 2d4+3 (5–11) heal | | | 3 |
| Shield of Faith *new* | Bonus | Ally | 0–4 | none | | Shield | |
| Bless *new* | Action | Cell | 0–4 | none | Square 1, allies | Bless | |
| Regenerate *new* | Action | Ally | 0–4 | none | | Regen | |
| Radiance *new* | Action | Cell | 1–5, no line needed | 1d6+3 (4–9) | Diamond 1, enemies | | |
| Mass Healing *new* | Both | Cell | 0–4 | 2d4+3 (5–11) heal | Diamond 2, allies | | 1 |
| Cleanse *new* | Bonus | Ally | 0–4 | none | | removes harmful | |
| Saving Grace *new* | Bonus | Ally | 0–8, clear line | none | | Saving Grace | 2 |
| Revive *new* | Action | Downed ally | 1–4 | 1d6+3 (4–9) heal | | removes harmful | 1 |

"Ally" includes the Healer.

- **Smite:** the Healer's basic attack, a short-range bolt.
- **Mend:** heals one ally, or yourself, within 4 cells.
- **Shield of Faith:** +2 armor on an ally, for 2 of their turns. A bonus action, so it pairs with Smite.
- **Bless:** every ally in a 3×3 square deals +1 damage on each hit for their next 3 turns. Aim it at the middle of the party. You can aim it at your own cell.
- **Regenerate:** an ally heals 2 HP at the end of each of their next 3 turns, 6 in all. Slower than Mend, but it doesn't use a bonus action or a limited use.
- **Radiance:** a burst of light over a diamond of cells. It can be aimed without a clear line, so it lands around corners and behind cover. Its burst still stops at walls.
- **Mass Healing:** heals every ally within 2 steps of the aimed cell, one roll for all of them. Takes the whole turn. 1 use per dungeon.
- **Cleanse:** removes every harmful status from one ally: Stun, Slow, Rooted, Poison, Bleed, Marked and Bane. Helpful ones like Bless and Shield stay.
- **Revive:** brings a downed ally back to their feet on the HP the roll gives, at least 1, and clears whatever harmful statuses were still on them. It targets a downed ally and only a downed one, so the button says "No downed ally in range" until someone falls. Offered at level 4, 1 use per dungeon. The AI never casts it, so an auto-playing party won't revive anyone.
- **Saving Grace:** for the next 10 of their turns, the first blow that would knock the ally out leaves them on 1 HP instead, and the status ends there. Damage over time counts as a blow, so a poison or bleed tick can use the save up.

## Mage

INT +3, armor 0, 4 moves, 12 HP.

| Ability | Cost | Target | Range | Roll | Area | Status | Uses |
|---|---|---|---|---|---|---|---|
| Zap | Action | Enemy | 1–8, clear line | 1d10+3 (4–13) | | | |
| Fireball | Both | Cell | 1–8, clear line | 8d6+3 (11–51) | Square 1, enemies | Burning, 50% | 1 |
| Ray of Frost *new* | Action | Enemy | 1–8, clear line | 1d8+3 (4–11) | | Freezing | |
| Poison Spray *new* | Action | Enemy | 1–3 | 1d6+3 (4–9) | | Poison | |
| Hold Person *new* | Action | Enemy | 1–6, clear line | none | | Stun, 90% | 1 |
| Frost Nova *new* | Action | Cell | self | 1d6+3 (4–9) | Diamond 2, enemies | Freezing | 1 |
| Lightning Lance *new* | Action | Cell | 1–6, clear line | 1d8+3 (4–11) | Cross 2, enemies | | |
| Gust of Wind *new* | Action | Enemy | 1–4, clear line | 1d8+3 (4–11) | | Push 5 | |
| Misty Step *new* | Bonus | Cell | 1–8, no line needed | none | | Teleport | 3 |

- **Zap:** the Mage's basic attack, swingy and long-ranged.
- **Fireball:** the biggest hit in the game, over a 3×3 square. Takes the whole turn and has 1 use per dungeon. It only hurts enemies.
- **Ray of Frost:** a ranged hit that Freezes the target, which slows it on its next turn.
- **Poison Spray:** a short-range hit that also Poisons, for 2 damage at the end of each of the target's next 3 turns. That's 6 more on top of the hit, past armor.
- **Hold Person:** no damage, but a 90% chance the target loses its next turn. 1 use per dungeon.
- **Frost Nova:** a ring of frost around the Mage, out to 2 steps. Hits and Freezes every enemy in it. For when you're surrounded. 1 use per dungeon.
- **Lightning Lance:** a bolt along both lines through the aimed cell, 2 cells each way. Hits enemies in corridors and rows.
- **Gust of Wind:** a light hit that shoves the target 5 cells straight away from the Mage. If something stops it short, the target takes 1d6 more. Low damage, high utility: push enemies off the party or into a wall. Offered at level 2 or 4 like the others.
- **Misty Step:** an endgame spell, offered only at level 4. Teleport to any empty cell within 8 steps, with no line needed. It's a bonus action, so the Mage can still cast. The AI never casts it.

## Enemies

| Unit | Ability | Cost | Range | Roll | Status | Uses |
|---|---|---|---|---|---|---|
| Slime (STR +1) | Bash | Action | 1 (melee) | 1d6+1 (2–7) | Slow, 30% | |
| Spitter (DEX +2) | Spit | Action | 2–6, clear line | 1d6+2 (3–8) | Poison (light), 50% | |
| Shaman (INT +1) | Hex | Action | 1–5, clear line | 1d6+1 (2–7) | Bane | |
| Shaman | Mend | Bonus | 0–4 | 2d4+1 (3–9) heal | | 2 |

- **Bash:** a slime slam. 30% of the time it also Slows the target on its next turn.
- **Spit:** acid from 2 to 6 cells away, never point-blank. A 50% chance to Poison, for 1 damage at the end of each of the target's next 2 turns.
- **Hex:** a curse that always lands Bane: −1 damage on each of the target's hits for 2 of its turns.
- **Mend:** the Shaman heals any of its pack at or below three-quarters HP (`combat/ai/profiles/support.tres`).

## The boss

The boss changes form as its HP falls. Each form has its own sheet: `boss.tres`, `boss_archer.tres`, `boss_healer.tres` and `boss_mage.tres`.

| Form | Abilities |
|---|---|
| Fighter Form (STR +2) | Sword, 2d6+2 (4–14) |
| Archer Form (DEX +3) | Bow, 2d4+3 (5–11) |
| Healer Form (INT +3) | Smite 1d8+3 (4–11), Mend 2d4+3 (5–11), 3 uses |
| Mage Form (INT +3) | Zap, 1d10+3 (4–13) |

Recruitable heroes the party didn't recruit fight beside the boss. They use their class sheets, so they have whatever is in that class's `abilities` array.

## Adding an ability

1. In Godot's FileSystem dock, right-click `combat/abilities/` > **New Resource** > **AbilityData**, then save it as `<id>.tres`.
2. Set `id` (the file name), `display_name`, `cost`, `target` and the range.
3. **Damage or heal:** set `effect`, `dice_count`, `dice_sides` and `stat`.
4. **Status only:** set `effect` to NONE and `dice_count` to 0. No dice are shown.
5. **Area:** set `target` to CELL, then `area_radius`, `area_shape` and `affects`.
   - For a self-centred area, set `min_range` and `max_range` to 0.
6. **Status:** drag a `.tres` from `combat/status_effects/` onto `status`, and set `status_chance` if it isn't certain.
7. **Push or teleport:** set `push_distance` for a shove, or `teleports` with a CELL target for a warp. Both play out in `AbilityCommand`, and the combat animator replays them from `fighter_moved` and `fighter_teleported`.
8. **Limited uses** go on the class sheet's `uses` dictionary for a starting ability, or on the `Unlockable`'s `uses` for a learned one. Never on the ability itself.
9. **To make it learnable,** add an `Unlockable` to the class sheet's `pool`, with `ability` set to it. Abilities that share a tag make each other likelier to be offered.

The tooltip builds its text from these fields, so there's no description to write. Update this README when you add or change an ability.
