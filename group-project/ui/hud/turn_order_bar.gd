class_name TurnOrderBar
extends HBoxContainer
## The initiative queue: who is up, who has been, and who is still to come.
##
## Accepts the initiative-sorted roster from `CombatManager.turn_order()` once when the
## fight begins, and drives each entry's marker from `CombatManager.turn_status()` (falling
## back to queue position when no status query is wired).

const SHEET := preload("res://ui/assets/combat_sheet.png")
## Macie's turn markers. The queue is a round robin, so position in it is also progress
## through the round: anyone before the current actor has been, anyone after has not.
const DONE_REGION := Rect2(104, 7, 18, 18)
const CURRENT_REGION := Rect2(136, 8, 16, 16)
const WAITING_REGION := Rect2(168, 8, 16, 16)

## Faded, for a combatant who is out of the fight.
const KNOCKED_OUT_ALPHA := 0.35
const ALLY_COLOR := Color(0.67, 0.87, 1.0)
const ENEMY_COLOR := Color(1.0, 0.71, 0.58)

## Matches `CombatManager.TurnStatus` (`NOT_STARTED = 0, IN_PROGRESS = 1, DONE = 2`).
const STATUS_NOT_STARTED := 0
const STATUS_IN_PROGRESS := 1
const STATUS_DONE := 2

## Room kept clear between the bar and each side of the screen
const EDGE_MARGIN := 6.0
## Narrowest a name shrinks to, so a crowded bar still shows the start of every name
const MIN_NAME_WIDTH := 22.0

## Widest the bar's panel may grow, 0 for the screen less EDGE_MARGIN at each side
@export var max_width := 0.0

## Optional `(Character) -> int` callable returning `CombatManager.TurnStatus`.
var status_query: Callable = Callable()

var _entries: Array[Control] = []
var _actors: Array[Character] = []
## Where the round had got to the last time a combatant in this queue acted. Held so an
## actor the bar does not know about -- a summon, or one freed mid-turn -- leaves the
## markers where they were instead of resetting every entry to waiting.
var _current: int = -1


func _get_tooltip(at_position: Vector2) -> String:
	for entry in _entries:
		if entry.get_rect().has_point(at_position):
			return str(entry.get_instance_id())
	return ""


func _make_custom_tooltip(entry_id: String) -> Object:
	var compose := _tooltip_lines.bind(int(entry_id))
	var tooltip := GameTooltip.build(compose.call())
	tooltip.refresh = compose
	return tooltip


func _tooltip_lines(entry_id: int) -> TooltipText.Lines:
	var lines := TooltipText.Lines.new()
	var entry := instance_from_id(entry_id) as Control
	var index := _entries.find(entry)
	if index < 0:
		return lines
	var raw: Variant = _actors[index]
	if not is_instance_valid(raw):
		return lines
	var actor := raw as Character
	var marker := entry.get_node("Marker") as TextureRect
	lines.name = (entry.get_node("Name") as Label).text
	lines.figures = [side_name(actor.is_player_side)]
	var region := (marker.texture as AtlasTexture).region
	if actor.is_knocked_out():
		lines.description = "Knocked out"
	elif region == CURRENT_REGION:
		lines.description = "Current turn"
	elif region == DONE_REGION:
		lines.description = "Turn complete"
	else:
		lines.description = "Waiting to act"
	return lines


static func side_name(is_ally: bool) -> String:
	return "Ally" if is_ally else "Enemy"


static func side_color(is_ally: bool) -> Color:
	return ALLY_COLOR if is_ally else ENEMY_COLOR


## Accepts `combatants` in turn order and draws one entry each. Call once per battle.
func set_combatants(combatants: Array[Character]) -> void:
	for entry in _entries:
		remove_child(entry)
		entry.queue_free()
	_entries.clear()
	_actors = combatants.duplicate()
	for raw: Variant in _actors:
		_entries.append(_build_entry(raw))
	_current = -1
	mark_current(null)
	_fit_names()


## Draws one more combatant at index, for a fighter joining a fight already under way
## index counts knocked-out entries too, since they keep their place on the bar, as in CombatManager.turn_position
func add_combatant(actor: Character, index: int) -> void:
	var at := clampi(index, 0, _actors.size())
	_actors.insert(at, actor)
	var entry := _build_entry(actor)
	_entries.insert(at, entry)
	move_child(entry, at)
	if _current >= at:
		_current += 1
	_fit_names()


## Marks whose turn it is, who has already had one this round, and who is still waiting,
## and fades whoever has been knocked out since the last turn.
func mark_current(actor_raw: Variant) -> void:
	# Three cases, and they are not the same. Nobody acting -- between turns -- clears the
	# marker. Someone this queue knows moves it. Someone it does not know (a summon, or an
	# actor freed mid-turn) leaves it where it was, rather than resetting the whole round's
	# progress to "waiting" over a combatant the bar was never told about.
	var actor: Character = actor_raw as Character if is_instance_valid(actor_raw) else null
	if actor_raw == null:
		_current = -1
	elif actor != null:
		var found := _actors.find(actor)
		if found >= 0:
			_current = found
	var current := _current
	for i in _actors.size():
		# Read as a Variant first: assigning a freed instance into a `Character`-typed
		# variable raises before any validity check could run.
		var raw: Variant = _actors[i]
		var entry := _entries[i]
		var live_entry_actor: Character = raw as Character if is_instance_valid(raw) else null
		var alive := live_entry_actor != null and not live_entry_actor.is_knocked_out()
		var region := _region_for_entry(i, raw, actor, current)
		var label := entry.get_node("Name") as Label
		label.theme_type_variation = (
			&"TooltipName" if alive and region == CURRENT_REGION else &"Figures"
		)
		entry.modulate.a = 1.0 if alive else KNOCKED_OUT_ALPHA
		var icon := entry.get_node("Marker") as TextureRect
		(icon.texture as AtlasTexture).region = region


func is_empty() -> bool:
	return _actors.is_empty()


func _region_for_entry(index: int, raw: Variant, actor: Variant, current: int) -> Rect2:
	if status_query.is_valid():
		if not is_instance_valid(raw):
			return WAITING_REGION
		var live_actor: Character = actor as Character if is_instance_valid(actor) else null
		match int(status_query.call(raw)):
			STATUS_DONE:
				return DONE_REGION
			STATUS_IN_PROGRESS:
				# Clearing the acting marker (`mark_current(null)`) overrides `IN_PROGRESS`
				# so between-turn clears work even if `current_actor` is still populated.
				if live_actor == null:
					return WAITING_REGION
				return CURRENT_REGION
			_:
				return WAITING_REGION
	return _region_for(index, current)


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


func _build_entry(actor: Variant) -> Control:
	var entry := HBoxContainer.new()
	entry.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := UiDesign.sprite(SHEET, WAITING_REGION)
	icon.name = "Marker"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.name = "Name"
	var side := Label.new()
	side.name = "Side"
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The archetype's own name, not the node name: a Character built without one shows up
	# as "@Node@12".
	var live_actor: Character = actor as Character if is_instance_valid(actor) else null
	if live_actor != null:
		var is_ally := live_actor.is_player_side
		# One letter keeps the initiative queue compact. The board and tooltip spell it out.
		side.text = "A" if is_ally else "E"
		side.add_theme_color_override(&"font_color", side_color(is_ally))
		label.text = (
			live_actor.data.display_name
			if live_actor.data != null and live_actor.data.display_name != ""
			else live_actor.name
		)
	else:
		label.text = "—"
	# Plain trim, since the pixel font has no ellipsis glyph
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_CHAR
	entry.add_child(icon)
	entry.add_child(side)
	entry.add_child(label)
	add_child(entry)
	return entry


## Gives every name its full width while the bar fits, and otherwise trims the longest names to a shared width
## A boss with its reinforcements can bring ten fighters, more than the screen holds at full width
func _fit_names() -> void:
	var labels: Array[Label] = []
	var natural: Array[float] = []
	var fixed := float(get_theme_constant(&"separation")) * maxi(_entries.size() - 1, 0)
	for entry in _entries:
		var label := entry.get_node("Name") as Label
		var font := label.get_theme_font(&"font")
		var font_size := label.get_theme_font_size(&"font_size")
		var width := ceilf(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
		labels.append(label)
		natural.append(width)
		label.custom_minimum_size.x = width
		fixed += float(entry.get_theme_constant(&"separation")) * (entry.get_child_count() - 1)
		for part in entry.get_children():
			if part != label:
				fixed += (part as Control).get_combined_minimum_size().x
	var panel := get_parent() as Control
	if panel != null and panel.has_theme_stylebox(&"panel"):
		fixed += panel.get_theme_stylebox(&"panel").get_minimum_size().x
	var limit := max_width if max_width > 0.0 else get_viewport_rect().size.x - 2.0 * EDGE_MARGIN
	var room := limit - fixed
	var total := 0.0
	for width in natural:
		total += width
	if total <= room:
		return
	# Whole pixels, since a label rounds its width up and half a pixel per name adds up across ten
	var cap := floorf(_shared_cap(natural, room))
	for i in labels.size():
		labels[i].custom_minimum_size.x = maxf(minf(natural[i], cap), MIN_NAME_WIDTH)


## The cap that, applied to every width above it, brings their sum down to total
static func _shared_cap(widths: Array[float], total: float) -> float:
	var sorted := widths.duplicate()
	sorted.sort()
	var remaining := total
	for i in sorted.size():
		var share := remaining / (sorted.size() - i)
		if sorted[i] >= share:
			return share
		remaining -= sorted[i]
	return sorted[-1] if not sorted.is_empty() else 0.0
