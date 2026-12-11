class_name EndlessConfig
extends Resource
## Every tuning number for endless mode, so balancing it is one file. Edit common/endless_config.tres in the
## Inspector, or change a default here. Depth is the floor number, 1 for the first floor

## Side of the first floor's generated map, in the generator's own cells (a 16 gives about 180 walkable cells)
@export var start_map_size := 16
## The floor grows by 2 every this many floors, up to max_map_size
@export var grow_every := 1
@export var max_map_size := 48
## About one ordinary fight for every this many walkable cells, at most. Story floors use 10. Higher leaves more room
## between fights, so a party has somewhere to go when it wants to avoid one
@export var fight_spacing := 14
## How many ordinary fights a floor aims for, which is the real limit: floor 1 has this many, and one more joins every
## floors_per_extra_fight floors, up to max_fights. The map grows faster than this, so a floor never fills up with enemies
@export var first_floor_fights := 4
@export var floors_per_extra_fight := 3
@export var max_fights := 14

## The first floor that can hold a boss. From there each floor rolls 0 to max_boss_count(depth) boss markers,
## each its own fight on top of the floor's ordinary ones
@export var first_boss_depth := 5
## The most bosses a floor can roll goes up by 1 every this many floors after first_boss_depth, up to max_bosses
@export var extra_boss_every := 3
@export var max_bosses := 12
## XP each boss is worth, split across the party like any fight's. The story boss gives none
@export var boss_xp := 60

## Enemies get one more level every this many floors. Each level teaches them an ability from their sheet's pool
@export var floors_per_enemy_level := 3
## An extra fighter joins every ordinary pack every this many floors, up to max_extra_enemies
@export var extra_enemy_every := 5
@export var max_extra_enemies := 4

## The recruits, and the floors they can first turn up on. A floor is picked per run for each of them
@export var recruit_ids: Array[StringName] = [&"rook", &"mira", &"vella"]
@export var earliest_recruit_floor := 1
@export var latest_recruit_floor := 5
## A recruit joins this many levels below the party's lowest member, at the XP that level takes
@export var recruit_level_lag := 0

## Total XP for levels 1, 2, 3... in endless mode, quicker than story's 0, 25, 65, 130 so builds come sooner
@export var level_xp: Array[int] = [0, 20, 45, 80, 125]
## Past the list, the next level costs this much more than the last step, and each level after costs growth more
@export var xp_step_start := 55
@export var xp_step_growth := 10
## A party member who lands a killing blow earns this share of the victim's XP on top of their own split
@export_range(0.0, 2.0) var kill_bonus_share := 0.5
## Max HP a party member gains at each level-up
@export var hp_per_level := 1
## Enemies gain hp_per_level max HP once every this many enemy levels, slower than the party's every level
@export var enemy_levels_per_hp := 1
## Points of DEX for each point of armor: 2 means every second point adds 1
@export var armor_per_dexterity := 2
## Points of INT for each +1 damage on every damaging ability: 3 means every third point adds 1
@export var intelligence_per_damage := 3


static func default() -> EndlessConfig:
	return load("res://common/endless_config.tres") as EndlessConfig


## Side of the generated map for a floor
func map_size(depth: int) -> int:
	@warning_ignore("integer_division")
	return mini(start_map_size + (maxi(depth, 1) - 1) * 2 / maxi(grow_every, 1), max_map_size)


## The most bosses floor `depth` can roll: 0 before first_boss_depth, then 1, and 1 more every extra_boss_every floors
func max_boss_count(depth: int) -> int:
	if depth < first_boss_depth:
		return 0
	@warning_ignore("integer_division")
	return mini(1 + (depth - first_boss_depth) / maxi(extra_boss_every, 1), max_bosses)


## How many boss markers a floor holds, rolled 0 to max_boss_count from the floor's seed, so the same floor
## (a retry, a regeneration) always rolls the same
func boss_count(depth: int, seed_value: int) -> int:
	var cap := max_boss_count(depth)
	if cap <= 0:
		return 0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, depth, &"bosses"])
	return rng.randi_range(0, cap)



## How many ordinary fights a floor aims for
func fight_count(depth: int) -> int:
	@warning_ignore("integer_division")
	return mini(first_floor_fights + (maxi(depth, 1) - 1) / maxi(floors_per_extra_fight, 1), max_fights)


## The level the floor's enemies have reached
func enemy_level(depth: int) -> int:
	@warning_ignore("integer_division")
	return 1 + (maxi(depth, 1) - 1) / maxi(floors_per_enemy_level, 1)


## Fighters added to an ordinary pack
func extra_enemies(depth: int) -> int:
	@warning_ignore("integer_division")
	return mini((maxi(depth, 1) - 1) / maxi(extra_enemy_every, 1), max_extra_enemies)
