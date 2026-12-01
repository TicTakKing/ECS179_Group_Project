class_name TurnOrderBar
extends HBoxContainer
## The initiative queue: who is up, who has been, and who is still to come.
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

const SHEET := preload("res://common/assets/ui/combat_ui.png")
## Macie's turn markers. The queue is a round robin, so position in it is also progress
## through the round: anyone before the current actor has been, anyone after has not.
const DONE_REGION := Rect2(104, 7, 18, 18)
const CURRENT_REGION := Rect2(136, 8, 16, 16)
const WAITING_REGION := Rect2(168, 8, 16, 16)

## Faded, for a combatant who is out of the fight.
const KNOCKED_OUT_ALPHA := 0.35

var _entries: Array[Control] = []
var _actors: Array[Character] = []
## Where the round had got to the last time a combatant in this queue acted. Held so an
## actor the bar does not know about -- a summon, or one freed mid-turn -- leaves the
## markers where they were instead of resetting every entry to waiting.
var _current: int = -1


## Sorts `combatants` into initiative order and draws one entry each. Call once per battle.
func set_combatants(combatants: Array[Character]) -> void:
	for entry in _entries:
		remove_child(entry)
		entry.queue_free()
	_entries.clear()
	_actors = _in_initiative_order(combatants)
	for actor in _actors:
		_entries.append(_build_entry(actor))
	_current = -1
	mark_current(null)


## Marks whose turn it is, who has already had one this round, and who is still waiting,
## and fades whoever has been knocked out since the last turn.
func mark_current(actor: Character) -> void:
	# Three cases, and they are not the same. Nobody acting -- between turns -- clears the
	# marker. Someone this queue knows moves it. Someone it does not know (a summon, or an
	# actor freed mid-turn) leaves it where it was, rather than resetting the whole round's
	# progress to "waiting" over a combatant the bar was never told about.
	if actor == null:
		_current = -1
	else:
		var found := _actors.find(actor) if is_instance_valid(actor) else -1
		if found >= 0:
			_current = found
	var current := _current
	for i in _actors.size():
		# Read as a Variant first: assigning a freed instance into a `Character`-typed
		# variable raises before any validity check could run.
		var raw: Variant = _actors[i]
		var entry := _entries[i]
		var alive := is_instance_valid(raw) and not (raw as Character).is_knocked_out()
		var label := entry.get_node("Name") as Label
		label.theme_type_variation = &"TooltipName" if alive and i == current else &"Figures"
		entry.modulate.a = 1.0 if alive else KNOCKED_OUT_ALPHA
		var icon := entry.get_node("Marker") as TextureRect
		(icon.texture as AtlasTexture).region = _region_for(i, current)


func is_empty() -> bool:
	return _actors.is_empty()


## Before the current actor means already acted this round; at it means acting; after it
## means waiting. With nobody acting -- between turns -- everyone is waiting.
func _region_for(index: int, current: int) -> Rect2:
	if current < 0:
		return WAITING_REGION
	if index < current:
		return DONE_REGION
	if index == current:
		return CURRENT_REGION
	return WAITING_REGION


func _build_entry(actor: Character) -> Control:
	var entry := HBoxContainer.new()
	var icon := UiDesign.sprite(SHEET, WAITING_REGION)
	icon.name = "Marker"
	var label := Label.new()
	label.name = "Name"
	# The archetype's own name, not the node name: a Character built without one shows up
	# as "@Node@12".
	label.text = (
		actor.data.display_name if actor.data != null and actor.data.display_name != ""
		else actor.name
	)
	entry.add_child(icon)
	entry.add_child(label)
	add_child(entry)
	return entry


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
