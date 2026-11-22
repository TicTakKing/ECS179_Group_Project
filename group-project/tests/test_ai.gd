extends SceneTree
## Headless checks for the enemy AI, exits with 1 when any check fails
## Run from the repo root: godot --headless --path group-project --script res://tests/test_ai.gd

var _failures := 0


func _init() -> void:
	_test_reachable_respects_range_and_walls()
	_test_path_goes_around_walls()
	_test_attacks_most_wounded_in_reach()
	_test_prefers_knockout_over_bigger_hit()
	_test_ignores_down_units()
	_test_approaches_when_nothing_in_range()
	_test_waits_when_boxed_in()
	_test_waits_with_no_enemies()
	_test_skips_ability_on_cooldown()
	_test_cooldown_counts_own_turns()
	_test_closes_distance_and_wins()
	_test_top_choices_varies_pick()
	print("AI tests: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	quit(1 if _failures > 0 else 0)


func _check(passed: bool, label: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + label)


func _strike() -> AIAbility:
	var strike := AIAbility.new()
	strike.power = 5
	return strike


func _unit(display_name: String, team: AIUnit.Team, cell: Vector2i, hp := 20) -> AIUnit:
	var unit := AIUnit.new(display_name, team, cell)
	unit.hp = hp
	unit.abilities = [_strike()]
	return unit


func _seeded_rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = 179
	return rng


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
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(3, 3))
	var healthy := _unit("healthy", AIUnit.Team.PARTY, Vector2i(3, 5))
	var wounded := _unit("wounded", AIUnit.Team.PARTY, Vector2i(5, 3), 8)
	var battle := AIBattle.new(PathGrid.from_size(8, 8), [enemy, healthy, wounded])
	var action := AIController.choose_action(enemy, battle, AIProfile.new(), _seeded_rng())
	_check(action.target == wounded, "targets the wounded party member")
	_check(PathGrid.distance(action.move_to, wounded.cell) == 1, "moves next to its melee target")
	_check(action.path[0] == enemy.cell and action.path[-1] == action.move_to, "path runs from start to move_to")


func _test_prefers_knockout_over_bigger_hit() -> void:
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(0, 0))
	var adjacent := _unit("adjacent", AIUnit.Team.PARTY, Vector2i(1, 0))
	var finishable := _unit("finishable", AIUnit.Team.PARTY, Vector2i(0, 4), 4)
	var battle := AIBattle.new(PathGrid.from_size(6, 6), [enemy, adjacent, finishable])
	var action := AIController.choose_action(enemy, battle, AIProfile.new(), _seeded_rng())
	_check(action.target == finishable, "walks over to knock out a unit instead of a free full hit")


func _test_ignores_down_units() -> void:
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(0, 0))
	var down := _unit("down", AIUnit.Team.PARTY, Vector2i(1, 0), 0)
	var standing := _unit("standing", AIUnit.Team.PARTY, Vector2i(3, 0))
	var battle := AIBattle.new(PathGrid.from_size(5, 1), [enemy, down, standing])
	var action := AIController.choose_action(enemy, battle, AIProfile.new(), _seeded_rng())
	_check(action.target == standing, "never targets a down unit")
	_check(action.path.has(Vector2i(1, 0)), "walks past a down unit instead of being blocked by it")


func _test_approaches_when_nothing_in_range() -> void:
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(0, 0))
	enemy.move_range = 3
	var far := _unit("far", AIUnit.Team.PARTY, Vector2i(9, 0))
	var battle := AIBattle.new(PathGrid.from_size(10, 1), [enemy, far])
	var action := AIController.choose_action(enemy, battle, AIProfile.new(), _seeded_rng())
	_check(action.ability == null, "no attack when nothing is in range")
	_check(action.move_to == Vector2i(3, 0), "uses full move toward the party")
	_check(action.path.size() == 4, "path covers the 3 steps moved")


func _test_waits_when_boxed_in() -> void:
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(0, 0))
	var ally_right := _unit("ally right", AIUnit.Team.ENEMY, Vector2i(1, 0))
	var ally_below := _unit("ally below", AIUnit.Team.ENEMY, Vector2i(0, 1))
	var far := _unit("far", AIUnit.Team.PARTY, Vector2i(2, 2))
	var battle := AIBattle.new(PathGrid.from_size(3, 3), [enemy, ally_right, ally_below, far])
	var action := AIController.choose_action(enemy, battle, AIProfile.new(), _seeded_rng())
	_check(action != null, "returns an action when boxed in")
	_check(action.move_to == enemy.cell and action.ability == null, "boxed in means wait in place")


func _test_waits_with_no_enemies() -> void:
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(2, 2))
	var battle := AIBattle.new(PathGrid.from_size(5, 5), [enemy])
	var action := AIController.choose_action(enemy, battle, AIProfile.new(), _seeded_rng())
	_check(action.move_to == enemy.cell and action.ability == null, "no enemies left means wait in place")


func _test_skips_ability_on_cooldown() -> void:
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(0, 0))
	enemy.cooldowns[enemy.abilities[0]] = 1
	var adjacent := _unit("adjacent", AIUnit.Team.PARTY, Vector2i(1, 0))
	var battle := AIBattle.new(PathGrid.from_size(4, 4), [enemy, adjacent])
	var action := AIController.choose_action(enemy, battle, AIProfile.new(), _seeded_rng())
	_check(action.ability == null, "doesn't use an ability on cooldown")
	_check(action.move_to == enemy.cell, "already adjacent, so it holds position")


func _test_cooldown_counts_own_turns() -> void:
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(0, 0))
	var slam := enemy.abilities[0]
	slam.cooldown = 1
	var target := _unit("target", AIUnit.Team.PARTY, Vector2i(1, 0))
	var battle := AIBattle.new(PathGrid.from_size(4, 4), [enemy, target])
	var rng := _seeded_rng()
	battle.apply(AIAction.new(enemy, enemy.cell, slam, target), rng)
	_check(target.hp == 15, "a hit with no attack or defense deals the ability's power")
	_check(enemy.ready_abilities().is_empty(), "cooldown 1 blocks the next own turn")
	battle.apply(AIAction.new(enemy, enemy.cell), rng)
	_check(enemy.ready_abilities().has(slam), "ready again the turn after")


func _test_closes_distance_and_wins() -> void:
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(0, 0))
	enemy.move_range = 3
	var target := _unit("target", AIUnit.Team.PARTY, Vector2i(8, 0))
	var battle := AIBattle.new(PathGrid.from_size(10, 10), [enemy, target])
	var profile := AIProfile.new()
	var rng := _seeded_rng()
	var turns := 0
	while not target.is_down() and turns < 20:
		battle.apply(AIController.choose_action(enemy, battle, profile, rng), rng)
		turns += 1
	# 7 steps to get adjacent is 3 turns with a hit on the third, then 3 more hits for 20 HP
	_check(turns == 6, "walks 8 cells and knocks out a 20 HP unit in 6 turns, took %d" % turns)


func _test_top_choices_varies_pick() -> void:
	var enemy := _unit("enemy", AIUnit.Team.ENEMY, Vector2i(3, 3))
	var a := _unit("a", AIUnit.Team.PARTY, Vector2i(3, 5))
	var b := _unit("b", AIUnit.Team.PARTY, Vector2i(5, 3), 8)
	var battle := AIBattle.new(PathGrid.from_size(8, 8), [enemy, a, b])
	var rng := _seeded_rng()
	var sharp := AIProfile.new()
	var sloppy := AIProfile.new()
	sloppy.top_choices = 5
	var sharp_picks := {}
	var sloppy_picks := {}
	for _i in 50:
		var best := AIController.choose_action(enemy, battle, sharp, rng)
		sharp_picks[[best.move_to, best.target]] = true
		var loose := AIController.choose_action(enemy, battle, sloppy, rng)
		sloppy_picks[[loose.move_to, loose.target]] = true
	_check(sharp_picks.size() == 1, "top_choices 1 always makes the same pick")
	_check(sloppy_picks.size() > 1, "top_choices 5 spreads picks across options")
