extends RefCounted
## Initiative-sorted round robin over living Character actors.

var _order: Array[Character] = []
var _index: int = 0


func _init(combatants: Array[Character] = []) -> void:
	reset(combatants)


func reset(combatants: Array[Character]) -> void:
	_order = combatants.duplicate()
	_order.sort_custom(func(a: Character, b: Character) -> bool:
		return a.initiative > b.initiative
	)
	_index = 0


func next_actor() -> Character:
	if _order.is_empty():
		return null
	var checked := 0
	while checked < _order.size():
		var actor: Character = _order[_index]
		_index = (_index + 1) % _order.size()
		checked += 1
		if actor != null and is_instance_valid(actor) and not actor.is_knocked_out():
			return actor
	return null
