# Feats

A feat is a passive pick that changes how abilities play out. Each one is a small script here
(`<id>.gd`, extending `Feat` in `common/scripts/feat.gd`) plus a resource (`<id>.tres`) with its
name and card text.

- **Where they come from:** each class sheet's `pool` holds a feat `Unlockable` with `min_level` 3.
- **When they're offered:** the level-3 pick offers feats; levels 2 and 4 offer abilities.
- **Builds:** tags shared with abilities make the right feats likelier. For example, taking Ray of Frost makes Shatter likelier.
- **Who has them:** party members, and in endless mode enemies, which only take the three +1 stat feats (below), so the AI never has to value a hidden bonus.

> Step by step in the editor, with a worked feat: [../EDITOR_GUIDE.md](../EDITOR_GUIDE.md).

## The feats

| Feat | Class | What it does | Tags | Offered only after |
|---|---|---|---|---|
| Momentum | Fighter | Once a turn, a knockout gives back your bonus action | melee | |
| Juggernaut | Fighter | Melee hits deal +1 per 2 cells walked this turn. Pairs with Charge and the melee walk-in | melee | |
| Cleaving Blow | Fighter | A melee knockout swings 1d6+STR at an enemy beside the one that fell | melee | |
| Riposte | Fighter | Once between your turns, strike back at a melee attacker for 1d4+STR | guard | |
| Bulwark | Fighter | Allies beside you when your turn starts gain Shield | guard | |
| Iron Stomach | Fighter | Health Potions heal 2 more and cure Poison | | |
| Stunner | Fighter, Archer | A Stun or Root that isn't certain lands 30 points more often (60% becomes 90%) | | Shield Bash (Fighter) or Pinning Shot (Archer) |
| Splinter | Archer | A Bow hit splashes half its damage onto an enemy beside the target | range | |
| Sniper | Archer | +2 damage against targets 6 or more cells away | range | |
| Steady Aim | Archer | +1d4 damage if you haven't moved this turn | range | |
| Skirmisher | Archer | Once a turn, a damaging hit gives you 2 more moves | | |
| Relentless Mark | Archer | Damage on a Marked enemy refreshes the Mark | mark | Hunter's Mark |
| Guardian Angel | Healer | A heal on an ally below 25% HP also gives them Shield | guard | |
| Overflow | Healer | A heal that overflows by 3 or more gives Shield | guard | |
| Field Medic | Healer | Allies beside you heal 1 HP when your turn starts | | |
| Martyr | Healer | Mend on an ally also heals you for half as much | | |
| Blessed Strikes | Healer | Smite heals your most wounded ally for half its damage | | |
| Shatter | Mage | Damage on a Freezing enemy stuns it and ends the Freezing | frost | Ray of Frost or Frost Nova |
| Contagion | Mage | Knocking out a Poisoned enemy poisons the enemies next to it | poison | Poison Spray |
| Overcharge | Mage | A Zap that rolls a 10 arcs 1d10 to the nearest enemy within 3 | | |
| Arcane Recovery | Mage | Once a fight, a spell knockout regains a spent use | | |
| Opportunist | any | +1d6 damage against enemies with any status | mark | |
| Lucky | any | Once a turn, a roll below average gets +2 | | |
| Second Breath | any | Once a fight, a hit that leaves you under 25% HP heals you 1d6 | | |
| Tactician | any | +1 move every turn | | |
| Scavenger | any | Any kill has a 1/4 chance to give back a use of your most-spent limited ability | | |
| Ace | any | Each turn in a row you knock out an enemy, your next turn's first attack deals +1, stacking | | |

"Any" feats are in all four pools.

**+1 stat feats (endless mode).** Plus Strength, Plus Dexterity and Plus Intelligence (`stat_boost.gd`, `plus_*.tres`) add 1 to a stat each time they're taken. They sit in the pools of the endless class sheets (`entities/stats/endless/`) with `max_takes = 0`, so they can be taken again and again, and a class's own damage stat is offered more often. +1 STR also adds 2 max HP, and in endless mode +1 DEX and +1 INT count toward the passives too: every 2 DEX adds 1 armor and every 3 INT adds 1 damage (`common/endless_config.tres`). They never appear in story mode.
- "Once a turn" resets when the owner's turn starts.
- "Once a fight" resets when the next fight begins.

## How the hooks run

An ability rolls once, even for an area. Then, for each target, in this order:

1. The user's feats' `modify_roll`, which can add a bonus for this target alone (`ctx.bonus`)
2. The damage or heal lands
3. The status, if it lands, and the user's `on_status_applied`. The chance it rolls against is the ability's own, passed through each feat's `modify_status_chance` first and capped at 100
4. The user's `after_hit`
5. The target's own `on_hit_taken`, for damage that got through
6. The user's `on_knockout`, if the target dropped

`on_turn_start(owner, fighters)` runs once the owner's moves and actions are handed out.

A feat that remembers a whole turn, such as Ace, keeps a dictionary in `feat_memory[id]` and compares `ctx.roll` to tell one cast from the next, since an area rolls once for all its targets.

Damage that bypasses an ability runs no hooks. That covers poison ticks and a feat's own splash, so feats can't set each other off in a loop. It also means a poison knockout doesn't trigger Contagion or Momentum.

## Writing a feat

1. Add `combat/feats/<id>.gd`. It starts `class_name <Name>Feat` and `extends Feat`, and overrides only the hooks it needs.
2. Read the situation from the `AbilityContext`: `actor`, `target`, `ability`, `roll`, `rng`, `fighters`, and `statuses_before` (the target's status ids before the ability touched it), plus `hp_before` and `amount`.
3. **Hurting or healing someone other than the target:** use `ctx.hit(fighter, raw)` or `ctx.heal(fighter, amount)`, not `take_hit` or `heal`. That way the number shows when the ability lands, rather than a second early.
4. **Remembering something** ("already used this turn"): store it in `owner.feat_memory[id]`, never on the feat. One feat resource is shared by everyone who picks it.
   - To reset each turn, erase the key in `on_turn_start`.
   - A fight start clears it anyway.
5. `Feat.neighbours(fighters, cell, side, except)` lists living fighters on one side next to a cell.
6. Make the `.tres`: right-click `combat/feats/` > **New Resource** > your feat's class. Set `id` (the file name), `display_name` and `description`. The description is the card text, so keep it short.
7. Add an `Unlockable` to each class pool that should offer it:
   - Set `feat` to the new `.tres` and `min_level` to 3, plus any `tags`.
   - Use `requires` for abilities it needs, all of them. Use `requires_any` when one of several will do.
8. Add a check to `tests/test_flow_runner.gd`, as `_test_shatter` and `_test_feat_hooks` do.
