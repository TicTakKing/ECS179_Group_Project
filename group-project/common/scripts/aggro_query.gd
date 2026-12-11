class_name AggroQuery
extends RefCounted
## Which idle hostiles a hero's step pulls into one fight (#182).
##
## Pure: cells in, records out. No scene, no autoloads, so the rule can be checked in
## `tests/test_ai_runner.gd` without a world. `WorldEntities` owns the roster and the two
## ranges; this only ever reads `cell` off a hostile record, so the rest of the record stays
## the roster's business and enemy spawning can change shape without touching aggro.
##
## Sight is `PathGrid.has_clear_line` -- the supercover rule from #122, where walls and void
## block and units do not -- and distance is Manhattan, matching `Pathfinder.distance`.


## The hostiles a hero standing on `hero_cell` pulls, or an empty array for none.
##
## Seeds are the hostiles the hero can see within `aggro_range`. Then breadth-first: an idle
## hostile joins when a group member already in can see it within `join_range`, and the same
## check repeats from every new joiner. Seeds come first, then joiners in discovery order,
## with everything found at the same point ordered by cell (y, then x) so one room always
## pulls the same fight.
##
## `paths` may be null, in which case every line is clear, the same fallback
## `Pathfinder.has_clear_line` makes with no grid handed over.
static func find_group(hero_cell: Vector2i, hostiles: Array, paths: PathGrid,
		aggro_range: int, join_range: int) -> Array:
	var pulled: Array[int] = []
	var claimed: Dictionary[int, bool] = {}
	for index in _seen_from(hero_cell, hostiles, paths, aggro_range, claimed):
		claimed[index] = true
		pulled.append(index)
	return _expand_and_collect(pulled, claimed, hostiles, paths, join_range)


## Idle hostiles pulled into an ongoing fight when any living fighter on `fighter_cells`
## comes within `join_range` with a clear line, chaining breadth-first across `hostiles`.
## A party member on `party_cells` reaches `aggro_range` instead, the same sight the hero has in exploration.
static func find_joiners(fighter_cells: Array[Vector2i], hostiles: Array, paths: PathGrid,
		join_range: int, party_cells: Array[Vector2i] = [], aggro_range := 0) -> Array:
	var pulled: Array[int] = []
	var claimed: Dictionary[int, bool] = {}
	for cell in party_cells:
		for index in _seen_from(cell, hostiles, paths, aggro_range, claimed):
			claimed[index] = true
			pulled.append(index)
	for cell in fighter_cells:
		for index in _seen_from(cell, hostiles, paths, join_range, claimed):
			claimed[index] = true
			pulled.append(index)
	return _expand_and_collect(pulled, claimed, hostiles, paths, join_range)


static func _expand_and_collect(pulled: Array[int], claimed: Dictionary[int, bool],
		hostiles: Array, paths: PathGrid, join_range: int) -> Array:
	# Widens over `pulled` as it grows, so each joiner is asked from in turn.
	var next := 0
	while next < pulled.size():
		var from: Vector2i = hostiles[pulled[next]].get("cell", Vector2i.ZERO)
		next += 1
		for index in _seen_from(from, hostiles, paths, join_range, claimed):
			claimed[index] = true
			pulled.append(index)
	var group: Array = []
	for index in pulled:
		group.append(hostiles[index])
	return group


## The unclaimed hostiles `from` can see within `reach`, ordered by cell.
static func _seen_from(from: Vector2i, hostiles: Array, paths: PathGrid, reach: int,
		claimed: Dictionary[int, bool]) -> Array[int]:
	var found: Array[int] = []
	for index in hostiles.size():
		if claimed.has(index):
			continue
		if _sees(from, hostiles[index].get("cell", Vector2i.ZERO), paths, reach):
			found.append(index)
	found.sort_custom(func(a: int, b: int) -> bool:
		return _before(hostiles[a].get("cell", Vector2i.ZERO), hostiles[b].get("cell", Vector2i.ZERO)))
	return found


static func _sees(from: Vector2i, to: Vector2i, paths: PathGrid, reach: int) -> bool:
	if PathGrid.distance(from, to) > reach:
		return false
	return paths == null or paths.has_clear_line(from, to)


## Reading order, so hostiles found at the same point in the search have one fixed sequence.
static func _before(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y if a.y != b.y else a.x < b.x
