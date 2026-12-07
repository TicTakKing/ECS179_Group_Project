extends RefCounted
## Initiative-sorted round robin over living Character actors.

var _order: Array[Character] = []
var _index: int = 0


func _init(combatants: Array[Character] = []) -> void:
	reset(combatants)


func reset(combatants: Array[Character]) -> void:
	_order = combatants.duplicate()
	# sort_custom isn't stable, so ties fall back to spawn order to keep turn order repeatable
	var spawn_index := {}
	for i in combatants.size():
		spawn_index[combatants[i]] = i
	_order.sort_custom(func(a: Character, b: Character) -> bool:
		if a.initiative != b.initiative:
			return a.initiative > b.initiative
		return spawn_index[a] < spawn_index[b]
	)
	_index = 0


## Slots actor into the order by initiative, behind any it ties with, answering the position it took
## Slotted ahead of the next fighter up it waits for the next round, otherwise it acts this round
func add(actor: Character) -> int:
	var position := _order.size()
	for i in _order.size():
		var other := _order[i]
		if other != null and is_instance_valid(other) and other.initiative < actor.initiative:
			position = i
			break
	_order.insert(position, actor)
	# Keeps the pointer on the same next fighter
	if position < _index:
		_index += 1
	return position


func next_actor() -> Character:
	if _order.is_empty():
		return null
	var checked := 0
	while checked < _order.size():
		# Wrapped on the way in, not right after a pick, so one slotted in behind the round's last still acts this round
		if _index >= _order.size():
			_index = 0
		var actor: Character = _order[_index]
		_index += 1
		checked += 1
		if actor != null and is_instance_valid(actor) and not actor.is_knocked_out():
			return actor
	return null


## Living fighters in turn order, for the combat UI's initiative bar.
func order() -> Array[Character]:
	var out: Array[Character] = []
	for actor in _order:
		if actor != null and is_instance_valid(actor) and not actor.is_knocked_out():
			out.append(actor)
	return out


## Where actor sits in the full turn order, or -1.
func position_of(actor: Character) -> int:
	return _order.find(actor)
