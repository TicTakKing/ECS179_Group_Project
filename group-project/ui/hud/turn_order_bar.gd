class_name TurnOrderBar
extends HBoxContainer
## The initiative queue, with the current actor marked.
##
## Initiative is rolled once at the start of a battle -- `randi_range(1, 20) + dex`, by
## `CombatManager` -- not per round, so this sorts once when the fight begins and after
## that only moves the marker. Re-sorting per turn would make the bar lie about an order
## that has not changed.
##
## The sort mirrors `TurnQueue.reset`: initiative descending, ties broken by spawn order,
## because `sort_custom` is not stable and a turn order that shuffles between runs is not
## debuggable. `CombatManager` keeps its roster private, so the order is rebuilt from the
## combatants parented to it; a public `turn_order()` would be better and is in SPEC.

## Faded like a dimmed choice row, for a combatant who is out of the fight.
const KNOCKED_OUT_ALPHA := 0.35

var _entries: Array[Label] = []
var _actors: Array[Character] = []


## Sorts `combatants` into initiative order and draws one entry each. Call once per battle.
func set_combatants(combatants: Array[Character]) -> void:
	for entry in _entries:
		remove_child(entry)
		entry.queue_free()
	_entries.clear()
	_actors = _in_initiative_order(combatants)
	for actor in _actors:
		var label := Label.new()
		# The archetype's own name, not the node name: a Character built without one shows
		# up as "@Node@12".
		label.text = (
			actor.data.display_name if actor.data != null and actor.data.display_name != ""
			else actor.name
		)
		add_child(label)
		_entries.append(label)
	mark_current(null)


## Marks whose turn it is, and fades whoever has been knocked out since the last turn.
func mark_current(actor: Character) -> void:
	for i in _actors.size():
		# Read as a Variant first: assigning a freed instance into an `Character`-typed
		# variable raises before any validity check could run.
		var raw: Variant = _actors[i]
		var entry := _entries[i]
		var alive := is_instance_valid(raw) and not (raw as Character).is_knocked_out()
		var combatant: Character = raw as Character if is_instance_valid(raw) else null
		entry.theme_type_variation = (
			&"TooltipName" if alive and combatant == actor else &"Figures"
		)
		entry.modulate.a = 1.0 if alive else KNOCKED_OUT_ALPHA


func is_empty() -> bool:
	return _actors.is_empty()


static func _in_initiative_order(combatants: Array[Character]) -> Array[Character]:
	var order: Array[Character] = combatants.duplicate()
	var spawn_index := {}
	for i in combatants.size():
		spawn_index[combatants[i]] = i
	order.sort_custom(func(a: Character, b: Character) -> bool:
		if a.initiative != b.initiative:
			return a.initiative > b.initiative
		return spawn_index[a] < spawn_index[b]
	)
	return order
