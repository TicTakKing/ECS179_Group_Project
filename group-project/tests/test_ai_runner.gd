extends RefCounted
## The AI's turn-planning checks, loaded by test_ai.gd once the project autoloads are in the tree

const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const SWORD := preload("res://combat/abilities/sword.tres")
const BOW := preload("res://combat/abilities/bow.tres")
const ZAP := preload("res://combat/abilities/zap.tres")
const FIREBALL := preload("res://combat/abilities/fireball.tres")
const POTION := preload("res://combat/abilities/health_potion.tres")
const FIGHTER := preload("res://entities/stats/fighter.tres")
const ARCHER := preload("res://entities/stats/archer.tres")
const MAGE := preload("res://entities/stats/mage.tres")
const SLIME := preload("res://entities/stats/slime.tres")
const HEALER := preload("res://entities/stats/healer.tres")
const SMITE := preload("res://combat/abilities/smite.tres")
const MEND := preload("res://combat/abilities/mend.tres")
const SPIT := preload("res://combat/abilities/spit.tres")
const SPITTER := preload("res://entities/stats/spitter.tres")
const SHAMAN := preload("res://entities/stats/shaman.tres")

var _tree: SceneTree
var _failures := 0
## The Pathfinder autoload, fetched at runtime because --script mode registers autoloads after compile
var _paths: Node
## Loaded at runtime since its commands use the Pathfinder and EventBus autoloads
var AIPortScript: GDScript
var _made: Array[Character] = []


func run(tree: SceneTree) -> int:
	_tree = tree
	await _tree.process_frame
	_paths = _tree.root.get_node_or_null("Pathfinder")
	AIPortScript = load("res://combat/ai_port.gd") as GDScript
	if (_paths == null or not _paths.has_method("has_clear_line")
			or AIPortScript == null or not AIPortScript.can_instantiate()):
		push_error("AI tests require working Pathfinder and AIPort scripts")
		return 1
	_test_reachable_respects_range_and_walls()
	_test_path_goes_around_walls()
	_test_attacks_most_wounded_in_reach()
	_test_prefers_knockout_over_bigger_hit()
	_test_armor_steers_target()
	_test_ignores_down_units()
	_test_approaches_when_nothing_in_range()
	_test_waits_when_boxed_in()
	_test_waits_with_no_foes()
	_test_port_moves_then_attacks()
	_test_bystanders_block_the_ai()
	_test_ranged_shoots_without_closing_in()
	_test_clear_line_geometry()
	_test_walls_block_a_clear_line_and_units_dont()
	_test_steps_out_for_a_clear_line()
	_test_keeps_its_distance()
	_test_port_plays_the_class_profile()
	_test_support_heals_sooner()
	_test_action_and_bonus_split_targets()
	_test_fireball_takes_the_whole_turn()
	_test_skips_spent_abilities()
	_test_heals_only_when_low()
	_test_top_choices_varies_pick()
	_test_fight_through_ai_port()
	_test_aggro_ranges()
	_test_aggro_needs_a_clear_line()
	_test_aggro_corner_rule()
	_test_aggro_chains()
	_test_aggro_pulls_each_hostile_once()
	_test_aggro_find_joiners()
	print("AI tests: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	return 1 if _failures > 0 else 0


func _check(passed: bool, label: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + label)


## Test archetype with hp max HP, its STR added to each roll and no other stats
func _stats(hp: int, abilities: Array[AbilityData], strength := 0, armor := 0, move := 4) -> CharacterStats:
	var stats := CharacterStats.new()
	stats.display_name = "Test"
	stats.base_hp = hp - strength * CharacterStats.HP_PER_STRENGTH
	stats.strength = strength
	stats.armor = armor
	stats.move_range = move
	stats.abilities = abilities
	return stats


## A fighter on cell with its turn started, at full HP unless hp is given
func _unit(stats: CharacterStats, cell: Vector2i, hp := -1) -> Character:
	var actor := CHARACTER_SCENE.instantiate() as Character
	actor.setup(PartyMemberData.new(StringName(stats.display_name), stats.display_name, stats), cell)
	if hp >= 0:
		actor.data.hp = hp
	actor.start_turn()
	_made.append(actor)
	return actor


func _swordsman(cell: Vector2i, hp := 20) -> Character:
	return _unit(_stats(20, [SWORD]), cell, hp)


func _team(fighters: Array) -> Array[Character]:
	var team: Array[Character] = []
	team.assign(fighters)
	return team


## An open room of size with walls, routed by the real Pathfinder
func _room(size: Vector2i, walls: Array[Vector2i] = []) -> void:
	var grid := GridModel.new(Rect2i(Vector2i.ZERO, size))
	for wall in walls:
		grid.set_terrain(wall, TileType.Id.WALL)
	_paths.set_grid(grid)


func _seeded_rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = 179
	return rng


func _plan(actor: Character, foes: Array, allies: Array = [], profile := AIProfile.new()) -> AITurn:
	return AIController.plan_turn(actor, _team(foes), _team(allies), profile, _seeded_rng(), _paths)


func _cleanup() -> void:
	for actor in _made:
		actor.free()
	_made.clear()
	_paths.set_grid(null)


func _test_reachable_respects_range_and_walls() -> void:
	var grid := PathGrid.from_size(5, 5)
	var blocked: Dictionary[Vector2i, bool] = {}
	_check(grid.reachable(Vector2i(0, 0), 2, blocked).size() == 6, "range 2 from a corner reaches 6 cells")

	var walled := PathGrid.from_size(5, 5, [Vector2i(1, 0)])
	var reach := walled.reachable(Vector2i(0, 0), 2, blocked)
	_check(reach.size() == 4, "wall cuts range 2 from a corner to 4 cells")
	_check(not reach.has(Vector2i(2, 0)), "cell behind wall is 4 steps away, out of range 2")

	blocked[Vector2i(0, 1)] = true
	_check(walled.reachable(Vector2i(0, 0), 2, blocked).size() == 1, "wall plus blocker leaves only the start")


func _test_path_goes_around_walls() -> void:
	var grid := PathGrid.from_size(3, 3, [Vector2i(1, 0), Vector2i(1, 1)])
	var blocked: Dictionary[Vector2i, bool] = {}
	var route := grid.path(Vector2i(0, 0), Vector2i(2, 0), blocked)
	_check(route.size() == 7, "path around a 2-cell wall takes 6 steps")
	_check(route[0] == Vector2i(0, 0) and route[-1] == Vector2i(2, 0), "path includes both ends")
	for i in range(1, route.size()):
		_check(PathGrid.distance(route[i - 1], route[i]) == 1, "path moves one cell at a time")
		_check(grid.is_walkable(route[i]), "path stays on walkable cells")

	blocked[Vector2i(1, 2)] = true
	_check(grid.path(Vector2i(0, 0), Vector2i(2, 0), blocked).is_empty(), "path is empty when fully cut off")


func _test_attacks_most_wounded_in_reach() -> void:
	_room(Vector2i(8, 8))
	var enemy := _swordsman(Vector2i(3, 3))
	var healthy := _swordsman(Vector2i(3, 5))
	var wounded := _swordsman(Vector2i(5, 3), 8)
	var turn := _plan(enemy, [healthy, wounded])
	_check(turn.action == SWORD and turn.action_target == wounded, "swings at the wounded fighter")
	_check(PathGrid.distance(turn.move_to, wounded.cell) == 1, "stands next to its melee target")
	_cleanup()


func _test_prefers_knockout_over_bigger_hit() -> void:
	_room(Vector2i(6, 6))
	var enemy := _swordsman(Vector2i(0, 0))
	var adjacent := _swordsman(Vector2i(1, 0))
	var finishable := _swordsman(Vector2i(0, 4), 3)
	var turn := _plan(enemy, [adjacent, finishable])
	_check(turn.action_target == finishable, "walks over to knock out a fighter instead of a free full hit")
	_cleanup()


func _test_armor_steers_target() -> void:
	_room(Vector2i(5, 5))
	var enemy := _unit(_stats(20, [SWORD], 2), Vector2i(2, 2))
	var plated := _unit(_stats(20, [SWORD], 0, 10), Vector2i(1, 2))
	var soft := _swordsman(Vector2i(3, 2))
	var turn := _plan(enemy, [plated, soft])
	_check(turn.action_target == soft, "hits the fighter whose armor lets more damage through")
	_cleanup()


func _test_ignores_down_units() -> void:
	_room(Vector2i(5, 1))
	var enemy := _swordsman(Vector2i(0, 0))
	var down := _swordsman(Vector2i(1, 0), 0)
	var standing := _swordsman(Vector2i(3, 0))
	var turn := _plan(enemy, [down, standing])
	_check(turn.action_target == standing, "never targets a knocked out fighter")
	_check(turn.move_to == Vector2i(2, 0), "walks past a knocked out fighter instead of being blocked by it")
	_cleanup()


func _test_approaches_when_nothing_in_range() -> void:
	_room(Vector2i(10, 1))
	var enemy := _unit(_stats(20, [SWORD], 0, 0, 3), Vector2i(0, 0))
	var far := _swordsman(Vector2i(9, 0))
	var turn := _plan(enemy, [far])
	_check(turn.action == null, "no attack when nothing is in range")
	_check(turn.move_to == Vector2i(3, 0), "uses its whole move toward the foe")
	_cleanup()


func _test_waits_when_boxed_in() -> void:
	_room(Vector2i(3, 3))
	var enemy := _swordsman(Vector2i(0, 0))
	var ally_right := _swordsman(Vector2i(1, 0))
	var ally_below := _swordsman(Vector2i(0, 1))
	var far := _swordsman(Vector2i(2, 2))
	var turn := _plan(enemy, [far], [enemy, ally_right, ally_below])
	_check(turn.move_to == enemy.cell and turn.action == null and turn.bonus == null, "boxed in means wait in place")
	_cleanup()


func _test_waits_with_no_foes() -> void:
	_room(Vector2i(5, 5))
	var enemy := _swordsman(Vector2i(2, 2))
	var turn := _plan(enemy, [])
	_check(turn.move_to == enemy.cell and turn.action == null and turn.bonus == null, "no foes left means wait in place")
	AIPortScript.build_turn(enemy, _team([])).execute_all()
	_check(enemy.cell == Vector2i(2, 2) and enemy.moves_left == 4 and enemy.has_action, "the Wait it queues changes nothing")
	_cleanup()


## AIPort queues the walk before the swing, so a foe only in reach after moving still gets hit
func _test_port_moves_then_attacks() -> void:
	_room(Vector2i(8, 1))
	var enemy := _swordsman(Vector2i(0, 0))
	var foe := _swordsman(Vector2i(3, 0))
	AIPortScript.build_turn(enemy, _team([foe])).execute_all()
	_check(enemy.cell == Vector2i(2, 0) and foe.data.hp < 20, "walks up and swings in the same turn")
	_cleanup()


## An in-place fight's NPCs and idle hostiles stop the AI like fighters do, for its walk and its pushes
func _test_bystanders_block_the_ai() -> void:
	_room(Vector2i(8, 1))
	var enemy := _swordsman(Vector2i(0, 0))
	var foe := _swordsman(Vector2i(4, 0))
	var npc: Dictionary[Vector2i, bool] = {Vector2i(2, 0): true}
	var turn := AIController.plan_turn(enemy, _team([foe]), _team([]), AIProfile.new(), _seeded_rng(), _paths, npc)
	_check(turn.move_to.x < 2, "the plan never walks onto or past an NPC in a corridor, got %s" % turn.move_to)
	AIPortScript.build_turn(enemy, _team([foe]), _team([]), npc).execute_all()
	_check(enemy.cell.x < 2 and foe.data.hp == 20, "the queued walk stops short of the NPC and the foe stays out of reach")
	_cleanup()

	# A foe in reach, so the port queues an ability, which must carry the bystanders for any push it makes
	_room(Vector2i(8, 1))
	var striker := _swordsman(Vector2i(0, 0))
	var near := _swordsman(Vector2i(1, 0))
	var queue = AIPortScript.build_turn(striker, _team([near]), _team([]), npc)
	var abilities := 0
	var carried := 0
	for command in queue._commands:
		if "blocked_cells" in command:
			abilities += 1
			if command.blocked_cells.has(Vector2i(2, 0)):
				carried += 1
	_check(abilities > 0 and carried == abilities, "every ability command the port queues knows the bystander cells")
	_cleanup()


func _test_ranged_shoots_without_closing_in() -> void:
	_room(Vector2i(8, 8))
	var archer := _unit(ARCHER, Vector2i(0, 0))
	var slime := _unit(SLIME, Vector2i(0, 6))
	var turn := _plan(archer, [slime])
	_check(turn.action == BOW and turn.action_target == slime, "shoots the slime in bow range")
	_check(turn.move_to == archer.cell, "doesn't walk up to a target it can already shoot")
	_cleanup()


## Which walls cut the line between two cell centres
func _test_clear_line_geometry() -> void:
	var row := PathGrid.from_size(5, 1, [Vector2i(2, 0)])
	_check(not row.has_clear_line(Vector2i(0, 0), Vector2i(4, 0)), "a wall in the row blocks the line")
	_check(not row.has_clear_line(Vector2i(4, 0), Vector2i(0, 0)), "and blocks it from the other end")
	_check(row.has_clear_line(Vector2i(0, 0), Vector2i(1, 0)), "next door is always clear")
	# The line from (0, 0) to (4, 1) crosses (1, 0), (2, 0), (2, 1) and (3, 1)
	var near := PathGrid.from_size(5, 2, [Vector2i(1, 1), Vector2i(3, 0)])
	_check(near.has_clear_line(Vector2i(0, 0), Vector2i(4, 1)), "walls the line passes beside don't block")
	var across := PathGrid.from_size(5, 2, [Vector2i(3, 1)])
	_check(not across.has_clear_line(Vector2i(0, 0), Vector2i(4, 1)), "a wall the line crosses blocks")
	var graze := PathGrid.from_size(3, 3, [Vector2i(1, 0)])
	_check(graze.has_clear_line(Vector2i(0, 0), Vector2i(2, 2)), "grazing one wall's corner gets through")
	var squeeze := PathGrid.from_size(3, 3, [Vector2i(1, 0), Vector2i(0, 1)])
	_check(not squeeze.has_clear_line(Vector2i(0, 0), Vector2i(2, 2)), "a corner walled on both sides blocks")
	_check(not squeeze.has_clear_line(Vector2i(2, 2), Vector2i(0, 0)), "and blocks it from the other end")

	var walls: Array[Vector2i] = [Vector2i(3, 1), Vector2i(3, 2), Vector2i(1, 4), Vector2i(5, 5), Vector2i(2, 2)]
	var room := PathGrid.from_size(7, 7, walls)
	var one_way := 0
	for ay in 7:
		for ax in 7:
			for by in 7:
				for bx in 7:
					var a := Vector2i(ax, ay)
					var b := Vector2i(bx, by)
					if not room.is_walkable(a) or not room.is_walkable(b):
						continue
					if room.has_clear_line(a, b) != room.has_clear_line(b, a):
						one_way += 1
	_check(one_way == 0, "every line reads the same from both ends")


## The rule a use is judged by: walls between block an ability that needs a clear line, fighters never do
func _test_walls_block_a_clear_line_and_units_dont() -> void:
	var ability_command: GDScript = load("res://combat/commands/ability_command.gd")
	_check(_paths.has_clear_line(Vector2i(0, 0), Vector2i(9, 9)), "with no grid every line is clear")
	_room(Vector2i(7, 3), [Vector2i(3, 1)])
	var archer := _unit(_stats(14, [BOW, SWORD]), Vector2i(0, 1))
	var behind := _swordsman(Vector2i(6, 1))
	var open := _swordsman(Vector2i(6, 0))
	var between := _swordsman(Vector2i(3, 0))
	_check(not ability_command.new(archer, behind, BOW).can_execute(), "can't shoot through the wall")
	archer.cell = Vector2i(0, 0)
	_check(ability_command.new(archer, open, BOW).can_execute(), "shoots down an open row past a fighter")
	_check(BOW.needs_clear_line and not SWORD.needs_clear_line, "the bow needs a clear line and the sword doesn't")
	_check(between.cell == Vector2i(3, 0), "the fighter in the way stayed put")
	_cleanup()


## An archer behind a pillar moves until the rules would let it shoot, rather than planning a shot they refuse
func _test_steps_out_for_a_clear_line() -> void:
	_room(Vector2i(7, 5), [Vector2i(3, 2)])
	var archer := _unit(_stats(14, [BOW]), Vector2i(0, 2))
	var slime := _unit(SLIME, Vector2i(6, 2))
	var turn := _plan(archer, [slime])
	_check(turn.action == BOW and turn.action_target == slime, "still shoots the slime")
	_check(turn.move_to != archer.cell, "steps out from behind the pillar first")
	_check(BOW.reaches(turn.move_to, slime.cell, _paths), "and only to a cell with a clear line")
	_cleanup()


## A skirmisher shoots from as far back as its range allows, where the shared profile shoots from where it stands
func _test_keeps_its_distance() -> void:
	_room(Vector2i(10, 1))
	var spitter := _unit(_stats(7, [SPIT]), Vector2i(5, 0))
	var foe := _swordsman(Vector2i(0, 0))
	var turn := _plan(spitter, [foe], [], SPITTER.ai_profile)
	_check(turn.action == SPIT and turn.move_to == Vector2i(6, 0), "backs off to the edge of its range, then spits")
	var plain := _plan(spitter, [foe])
	_check(plain.action == SPIT and plain.move_to == spitter.cell, "the shared profile spits from where it stands")
	_cleanup()


## AIPort plays a fighter by its class's profile, so the real Spitter backs off without being told
func _test_port_plays_the_class_profile() -> void:
	_room(Vector2i(10, 1))
	var spitter := _unit(SPITTER, Vector2i(5, 0))
	var foe := _swordsman(Vector2i(0, 0))
	AIPortScript.build_turn(spitter, _team([foe])).execute_all()
	_check(spitter.cell == Vector2i(6, 0) and foe.data.hp < 20, "the Spitter steps back and spits in one turn")
	_cleanup()


## The support profile mends an ally the shared one would leave, since it heals from three quarters HP
func _test_support_heals_sooner() -> void:
	_room(Vector2i(8, 3))
	var shaman := _unit(SHAMAN, Vector2i(2, 1))
	var ally := _unit(SLIME, Vector2i(3, 1), 6)
	var foe := _swordsman(Vector2i(6, 1))
	var turn := _plan(shaman, [foe], [shaman, ally], SHAMAN.ai_profile)
	_check(turn.bonus == MEND and turn.bonus_target == ally, "mends the Monster at 6 of 10 HP")
	var plain := _plan(shaman, [foe], [shaman, ally])
	_check(plain.bonus == null, "the shared profile keeps Mend for an ally at half HP or less")
	_cleanup()


## The healer's action and bonus action in one turn, on different targets
func _test_action_and_bonus_split_targets() -> void:
	_room(Vector2i(8, 8))
	var healer := _unit(HEALER, Vector2i(0, 0))
	var hurt := _swordsman(Vector2i(1, 0), 5)
	var slime := _unit(SLIME, Vector2i(0, 3))
	var turn := _plan(healer, [slime], [hurt])
	_check(turn.action == SMITE and turn.action_target == slime, "Smites the monster in range")
	_check(turn.bonus == MEND and turn.bonus_target == hurt, "and Mends the hurt ally in the same turn")
	_cleanup()


## Fireball costs the bonus action too, so a low unit carrying a potion can't drink it the turn it casts
func _test_fireball_takes_the_whole_turn() -> void:
	_room(Vector2i(8, 8))
	var caster := _unit(_stats(20, [FIREBALL, POTION]), Vector2i(0, 0), 5)
	caster.data.uses_left[POTION] = 2
	var slime := _unit(SLIME, Vector2i(0, 3))
	var turn := _plan(caster, [slime])
	_check(turn.action == FIREBALL and turn.bonus == null, "casts Fireball with nothing paired, since it spends the bonus action too")
	_cleanup()


func _test_skips_spent_abilities() -> void:
	_room(Vector2i(8, 8))
	var mage := _unit(MAGE, Vector2i(0, 0))
	mage.data.spend_use(FIREBALL)
	var slime := _unit(SLIME, Vector2i(0, 3))
	var turn := _plan(mage, [slime])
	_check(turn.action == ZAP and turn.bonus == null, "no Fireball once its use for the dungeon is spent")
	_cleanup()


func _test_heals_only_when_low() -> void:
	_room(Vector2i(5, 5))
	var fighter := _unit(FIGHTER, Vector2i(0, 0))
	var slime := _unit(SLIME, Vector2i(1, 0))
	var healthy := _plan(fighter, [slime])
	_check(healthy.action == SWORD and healthy.bonus == null, "keeps its potions at full HP")

	fighter.data.hp = 6
	var hurt := _plan(fighter, [slime])
	_check(hurt.action == SWORD and hurt.action_target == slime, "still swings when low")
	_check(hurt.bonus == POTION and hurt.bonus_target == fighter, "drinks a potion as the bonus action when low")
	_cleanup()


func _test_top_choices_varies_pick() -> void:
	_room(Vector2i(8, 8))
	var enemy := _swordsman(Vector2i(3, 3))
	var healthy := _swordsman(Vector2i(3, 5))
	var wounded := _swordsman(Vector2i(5, 3), 8)
	var foes := _team([healthy, wounded])
	var allies := _team([])
	var rng := _seeded_rng()
	var sharp := AIProfile.new()
	var loose := AIProfile.new()
	loose.top_choices = 5
	var sharp_targets := {}
	var loose_targets := {}
	for _i in 50:
		sharp_targets[AIController.plan_turn(enemy, foes, allies, sharp, rng, _paths).action_target] = true
		loose_targets[AIController.plan_turn(enemy, foes, allies, loose, rng, _paths).action_target] = true
	_check(sharp_targets.size() == 1, "top_choices 1 always makes the same pick")
	_check(loose_targets.size() > 1, "top_choices 5 spreads picks across targets")
	_cleanup()


## Turns played through AIPort's real commands until one side drops
func _test_fight_through_ai_port() -> void:
	_room(Vector2i(8, 8))
	var fighter := _unit(FIGHTER, Vector2i(0, 0))
	fighter.is_player_side = true
	var slime := _unit(SLIME, Vector2i(5, 5))
	var rounds := 0
	while not slime.is_knocked_out() and not fighter.is_knocked_out() and rounds < 12:
		for actor: Character in [fighter, slime]:
			if actor.is_knocked_out():
				continue
			var foe: Character = slime if actor == fighter else fighter
			actor.start_turn()
			AIPortScript.build_turn(actor, _team([foe]), _team([actor])).execute_all()
		rounds += 1
	_check(slime.is_knocked_out() and not fighter.is_knocked_out(), "the Fighter walks over and beats the Slime")
	_check(PathGrid.distance(fighter.cell, slime.cell) == 1, "the fight ends with the two side by side")
	_cleanup()


# -- AggroQuery (#182) ---------------------------------------------------------
#
# Pure cell arithmetic over a hand-made PathGrid: no world, no roster, no scene. The query
# reads `cell` off a hostile record and nothing else, which is what keeps the record's shape
# the roster's business, so these fixtures hand it records carrying only that.

func _hostiles(cells: Array[Vector2i]) -> Array:
	var records: Array = []
	for cell in cells:
		records.append({"cell": cell})
	return records


## The cells AggroQuery pulls, in the order it pulled them
func _pulled(hero: Vector2i, cells: Array[Vector2i], paths: PathGrid,
		aggro := 5, join := 4) -> Array[Vector2i]:
	var group := AggroQuery.find_group(hero, _hostiles(cells), paths, aggro, join)
	var out: Array[Vector2i] = []
	for record in group:
		out.append(record["cell"])
	return out


func _test_aggro_ranges() -> void:
	var row := PathGrid.from_size(16, 1)
	_check(_pulled(Vector2i(0, 0), [Vector2i(5, 0)], row) == [Vector2i(5, 0)],
		"a hostile exactly at aggro range is seen")
	_check(_pulled(Vector2i(0, 0), [Vector2i(6, 0)], row).is_empty(),
		"one cell past aggro range is not")
	_check(_pulled(Vector2i(0, 0), [Vector2i(0, 0)], row) == [Vector2i(0, 0)],
		"the old exact-cell trigger is the distance-0 case of the same rule")
	_check(_pulled(Vector2i(0, 0), [Vector2i(5, 0), Vector2i(9, 0)], row)
		== [Vector2i(5, 0), Vector2i(9, 0)], "a hostile exactly at join range joins the seed")
	_check(_pulled(Vector2i(0, 0), [Vector2i(5, 0), Vector2i(10, 0)], row) == [Vector2i(5, 0)],
		"one cell past join range stays idle")

	# Everything found at one point in the search is ordered by cell, y then x, so the same
	# room always pulls the same fight whatever order the roster holds.
	var room := PathGrid.from_size(6, 6)
	var scattered: Array[Vector2i] = [Vector2i(0, 1), Vector2i(2, 0), Vector2i(1, 0)]
	var expected: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1)]
	_check(_pulled(Vector2i(0, 0), scattered, room) == expected, "tied seeds come back in cell order")
	_check(_pulled(Vector2i(0, 0), scattered, room) == _pulled(Vector2i(0, 0), scattered, room),
		"the same input pulls the same order every time")


func _test_aggro_needs_a_clear_line() -> void:
	var walled := PathGrid.from_size(16, 1, [Vector2i(3, 0)])
	_check(_pulled(Vector2i(0, 0), [Vector2i(5, 0)], walled).is_empty(),
		"a wall between hero and hostile pulls nothing")
	_check(_pulled(Vector2i(4, 0), [Vector2i(5, 0)], walled) == [Vector2i(5, 0)],
		"and the same hostile is seen from the open side of that wall")
	# With no grid every line is clear, matching Pathfinder's open-floor fallback.
	_check(_pulled(Vector2i(0, 0), [Vector2i(5, 0)], null) == [Vector2i(5, 0)],
		"with no grid handed over sight is unobstructed")


## The #122 supercover rule on a diagonal, pinned as it behaves rather than as it reads:
## grazing one wall's corner gets through, and a corner walled on both sides does not.
func _test_aggro_corner_rule() -> void:
	var graze := PathGrid.from_size(3, 3, [Vector2i(1, 0)])
	_check(graze.has_clear_line(Vector2i(0, 0), Vector2i(2, 2))
		and _pulled(Vector2i(0, 0), [Vector2i(2, 2)], graze) == [Vector2i(2, 2)],
		"a diagonal grazing one wall corner still pulls the hostile behind it")
	var squeeze := PathGrid.from_size(3, 3, [Vector2i(1, 0), Vector2i(0, 1)])
	_check(not squeeze.has_clear_line(Vector2i(0, 0), Vector2i(2, 2))
		and _pulled(Vector2i(0, 0), [Vector2i(2, 2)], squeeze).is_empty(),
		"a corner walled on both sides blocks the pull from either end")


func _test_aggro_chains() -> void:
	var row := PathGrid.from_size(20, 1)
	var chain: Array[Vector2i] = [Vector2i(13, 0), Vector2i(5, 0), Vector2i(9, 0)]
	_check(_pulled(Vector2i(0, 0), chain, row) == [Vector2i(5, 0), Vector2i(9, 0), Vector2i(13, 0)],
		"a two-link chain pulls the seed, then each joiner in discovery order")
	var cut := PathGrid.from_size(20, 1, [Vector2i(11, 0)])
	_check(_pulled(Vector2i(0, 0), chain, cut) == [Vector2i(5, 0), Vector2i(9, 0)],
		"a wall across the second link leaves the far hostile idle")


func _test_aggro_pulls_each_hostile_once() -> void:
	var room := PathGrid.from_size(9, 9)
	var reachable_twice: Array[Vector2i] = [Vector2i(4, 4), Vector2i(4, 0), Vector2i(0, 4)]
	_check(_pulled(Vector2i(0, 0), reachable_twice, room)
		== [Vector2i(4, 0), Vector2i(0, 4), Vector2i(4, 4)],
		"a hostile both seeds can see joins once, after the seeds")


## The cells AggroQuery.find_joiners pulls, in discovery order
func _joined(fighters: Array[Vector2i], cells: Array[Vector2i], paths: PathGrid,
		join := 4, party: Array[Vector2i] = [], aggro := 5) -> Array[Vector2i]:
	var group := AggroQuery.find_joiners(fighters, _hostiles(cells), paths, join, party, aggro)
	var out: Array[Vector2i] = []
	for record in group:
		out.append(record["cell"])
	return out


func _test_aggro_find_joiners() -> void:
	var row := PathGrid.from_size(16, 1)
	var hostiles: Array[Vector2i] = [Vector2i(5, 0), Vector2i(9, 0), Vector2i(14, 0)]
	_check(_joined([Vector2i(0, 0)], hostiles, row).is_empty(),
		"a fighter past join range pulls nothing")
	_check(_joined([Vector2i(1, 0)], hostiles, row) == [Vector2i(5, 0), Vector2i(9, 0)],
		"a fighter moving into join range pulls the hostile in sight and chains within join range")

	var walled := PathGrid.from_size(16, 1, [Vector2i(2, 0)])
	_check(_joined([Vector2i(0, 0)], [Vector2i(4, 0)], walled).is_empty(),
		"a wall between fighter and idle hostile blocks joining")
	_check(_joined([Vector2i(0, 0), Vector2i(3, 0)], [Vector2i(4, 0)], walled) == [Vector2i(4, 0)],
		"another fighter on the open side of the wall still pulls the idle hostile")
	_check(_joined([Vector2i(0, 0)], [Vector2i(4, 0)], null) == [Vector2i(4, 0)],
		"with no grid handed over find_joiners treats sight as unobstructed")

	var room := PathGrid.from_size(8, 8)
	_check(_joined([Vector2i(0, 0), Vector2i(4, 4)], [Vector2i(4, 0)], room) == [Vector2i(4, 0)],
		"an idle hostile seen by multiple fighters joins once")

	# A party member sees as far in a fight as the hero does in exploration
	var origin: Array[Vector2i] = [Vector2i(0, 0)]
	_check(_joined(origin, [Vector2i(5, 0)], row).is_empty(),
		"an enemy fighter five cells off pulls nothing at join range")
	_check(_joined(origin, [Vector2i(5, 0)], row, 4, origin) == [Vector2i(5, 0)],
		"a party member five cells off with a clear line pulls the idle hostile at aggro range")
	_check(_joined(origin, [Vector2i(6, 0)], row, 4, origin).is_empty(),
		"a party member past aggro range pulls nothing")
	_check(_joined(origin, [Vector2i(4, 0)], walled, 4, origin).is_empty(),
		"a wall between party member and idle hostile blocks the pull at aggro range")
	_check(_joined(origin, [Vector2i(5, 0), Vector2i(10, 0), Vector2i(14, 0)], row, 4, origin)
		== [Vector2i(5, 0)],
		"a hostile the party pulls chains only within join range, not aggro range")
	_check(_joined(origin, [Vector2i(5, 0), Vector2i(9, 0)], row, 4, origin) == [Vector2i(5, 0), Vector2i(9, 0)],
		"a hostile the party pulls still brings its friends within join range")
