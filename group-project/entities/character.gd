class_name Character
extends Node3D
## Scene actor for a fighter. Stats live on PartyMemberData; this node presents/syncs them.
##
## It draws nothing itself. `Character.tscn` is this script on a bare `Node3D`: the artwork
## is a child scene attached at runtime, which `face()` reaches by asking the children for a
## `face` method rather than by naming its class. Saving a sprite into `Character.tscn` would
## create a second rendering path alongside the mounted visual (#75).

signal hp_changed(current_hp: int, max_hp: int)
signal knocked_out
signal ability_impact_presented(hp_delta: int, lethal: bool)
signal status_applied(effect: StatusEffectData)

var data: PartyMemberData
## Set by the combat animator during an ability. Direct damage and healing leave it unset.
var ability_impact_hp_before: int = -1
## Grid cell for pathfinding / AI. While `grid` is set, every change keeps the grid's
## occupant registry in step, so "who is on this cell" can never go stale.
var cell: Vector2i = Vector2i.ZERO:
	set(value):
		cell = value
		if grid != null:
			grid.move_occupant(self, value)
		_apply_cell()

## Seconds the artwork takes to cross one cell when a move is stepped through `step_to()`.
## `UnitMover` walks these same units in exploration off the same constant, so the figure
## is agreed in one place rather than defaulted twice.
@export var seconds_per_step: float = CellStep.SECONDS_PER_STEP

## The catch-up tween of the step being taken, if one is. Kept so a cell written from
## anywhere else can cancel it, rather than leave the artwork sliding towards a cell the
## unit has already left.
var _move_tween: Tween = null

## The grid this character is registered on, if any. Set by whoever owns the grid
## (`TileController`), never by the character itself: combat's fighters, for one, are not on
## the world grid.
var grid: GridModel = null
var is_player_side: bool = true
var status_effects: Array = []
## Rolled once per battle by CombatManager (d20 + DEX).
var initiative: int = 0
## Per-turn resources (Combat Rules): reset by start_turn().
var has_action: bool = false
var has_bonus_action: bool = false
var moves_left: int = 0
## Moves this turn started with, plus any granted since, so steps_walked() can tell how far it's gone
var turn_moves: int = 0
## Per-fight memory for feats, keyed by feat id, such as "already used this turn"
## setup() clears it. A feat that resets each turn erases its own key in on_turn_start
var feat_memory := {}
## The attached scene that draws and animates this fighter.
var visuals: CharacterVisuals

func setup(from: PartyMemberData, start_cell: Vector2i = Vector2i.ZERO, player_side: bool = true) -> void:
	data = from
	name = from.display_name
	cell = start_cell
	_mount_visual(from.visual)
	is_player_side = player_side
	status_effects.clear()
	feat_memory.clear()
	hp_changed.emit(data.hp, data.max_hp)


## Puts the node where its cell is. Cells are authoritative and transforms are
## presentation, so every write to `cell` lands here, including the one `setup()` makes
## before the visual is mounted -- a fighter is placed before it is ever drawn.
##
## One cell is 1.0 world unit on XZ and a unit stands at the cell's centre: the contract
## `IsoMetrics` owns and `Billboard`, `GridModel` and `CameraRig.focus_on_cell` already
## share. The maths is not repeated here.
func _apply_cell() -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	_move_tween = null
	position = IsoMetrics.cell_to_world(cell)


## One cell, taken through `CellStep` -- the same helper `UnitMover` steps a hub walk with,
## so the snap-rewind-tween order is written down once. Await it to walk a route a step at
## a time.
##
## This is what a walk goes through instead of writing `cell` directly. `MoveCommand` does
## write it directly and `CombatManager` resolves a whole turn inside one frame, so in
## combat the tween is always catching up to a move that has already happened; a combat
## walk driver replays the route through here (`fighter_moved(actor, path)`, #48) rather
## than letting the one write teleport the fighter.
func step_to(to: Vector2i) -> void:
	face(to - cell)
	# The cell write inside `start()` runs `_apply_cell()`, which kills whatever tween was
	# in flight, so the assignment has to come after it rather than before.
	_move_tween = CellStep.start(self, to, seconds_per_step)
	if _move_tween == null:
		return
	await _move_tween.finished


## Walks a route one cell at a time, so a multi-cell move reads as a route rather than as
## a jump. `path` is a `Pathfinder` route: `path[0]` is the cell the unit is already on.
func walk_path(path: Array[Vector2i]) -> void:
	for i in range(1, path.size()):
		await step_to(path[i])


## Turns the attached visual to look along a grid step, keeping whatever it is doing.
## `CharacterVisuals.FACING` is what turns the direction into a sprite row.
##
## Asks the children rather than naming `CharacterVisuals`, on purpose: the visual is the
## artist's and is not on every branch yet, and a class named here that does not exist is
## a parse error for the whole script. A character with nothing attached faces nowhere.
func face(direction: Vector2i) -> void:
	if direction == Vector2i.ZERO:
		return
	for child in get_children():
		if child.has_method(&"face"):
			child.face(direction)
			return


func apply_status(effect: StatusEffectData) -> void:
	if effect == null:
		return
	if not effect.stacks:
		for existing: StatusEffectData in status_effects:
			if existing.id == effect.id:
				existing.duration_turns = max(((existing.duration_turns / 2) + effect.duration_turns), max(existing.duration_turns, effect.duration_turns))
				status_applied.emit(effect)
				return
	# Copy so counting down duration doesn't change the shared resource.
	status_effects.append(effect.duplicate())
	if effect.move_delta != 0:
		moves_left = maxi(0, moves_left + effect.move_delta)
		turn_moves = maxi(0, turn_moves + effect.move_delta)
	print("[Character] %s gained status %s" % [name, String(effect.id)])
	status_applied.emit(effect)

## Called once at the end of this character's turn.
func tick_status_effects() -> void:
	for effect in status_effects:
		if effect.hp_per_turn < 0:
			apply_damage(-effect.hp_per_turn)
		elif effect.hp_per_turn > 0:
			heal(effect.hp_per_turn)
		effect.duration_turns -= 1
	status_effects = status_effects.filter(func(e): return e.duration_turns > 0)


## The sum of one StatusEffectData field over every effect on this fighter
func status_total(field: StringName) -> int:
	var total := 0
	for effect: StatusEffectData in status_effects:
		total += int(effect.get(field))
	return total


func has_status(id: StringName) -> bool:
	return status_effects.any(func(e: StatusEffectData) -> bool: return e.id == id)


func is_stunned() -> bool:
	return status_effects.any(func(e: StatusEffectData) -> bool: return e.skip_turn)


## Damage a hit of raw would do to this fighter, after armor and any armor effects
## The AI scores with this too, so it sees Shield and Marked
func damage_from(raw: int) -> int:
	return data.stats.damage_taken(raw, status_total(&"armor_delta") + data.passive_armor())

## Steps taken this turn. Undoing a move puts moves_left back, so this follows along
func steps_walked() -> int:
	return turn_moves - moves_left


## This fighter's feats. Enemies have none, so their hooks never run
func feats() -> Array[Feat]:
	if data == null:
		return [] as Array[Feat]
	return data.feats



func is_knocked_out() -> bool:
	return data == null or data.is_knocked_out()


func apply_damage(amount: int) -> void:
	if data == null:
		push_error("Character.apply_damage: call setup() first")
		return
	# Here rather than in take_hit, so a feat's splash and a poison or bleed tick are caught too
	_land_damage(_after_saving_grace(amount))


## Lands an attack's raw damage after this unit's armor, returning what got through
func take_hit(raw: int) -> int:
	if data == null:
		push_error("Character.take_hit: call setup() first")
		return 0
	var dealt := _after_saving_grace(damage_from(raw))
	_land_damage(dealt)
	return dealt


## Takes HP off once Saving Grace has had its say
func _land_damage(amount: int) -> void:
	data.apply_damage(amount)
	hp_changed.emit(data.hp, data.max_hp)
	if data.is_knocked_out():
		knocked_out.emit()


## Saving Grace: the first blow that would knock this fighter out leaves them on 1 HP instead,
## and uses the status up
func _after_saving_grace(amount: int) -> int:
	if data == null or data.hp <= 0 or amount < data.hp:
		return amount
	if not status_effects.any(func(e: StatusEffectData) -> bool: return e.prevents_knockout):
		return amount
	status_effects = status_effects.filter(func(e: StatusEffectData) -> bool: return not e.prevents_knockout)
	print("[Character] %s was saved from a knockout" % name)
	return data.hp - 1


func heal(amount: int) -> void:
	if data == null:
		return
	data.heal(amount)
	hp_changed.emit(data.hp, data.max_hp)

## Takes another class sheet mid-fight, keeping its share of HP, and reports the HP it lands on
func take_form(form: CharacterStats) -> void:
	if data == null:
		return
	var previous_stats := data.stats
	data.take_form(form)
	if data.stats != previous_stats:
		var prefix := data.stats.form_anim_prefix
		if not prefix.is_empty() and is_instance_valid(visuals) and visuals.has_form(prefix):
			visuals.change_form(prefix)
		elif data.stats.form_visual != null:
			var facing := visuals.facing if is_instance_valid(visuals) else &"down"
			_mount_visual(data.stats.form_visual, facing)
	hp_changed.emit(data.hp, data.max_hp)

func start_turn() -> void:
	has_action = true
	has_bonus_action = true
	moves_left = maxi(0, data.move_range + status_total(&"move_delta"))
	turn_moves = moves_left


func can_pay(cost: AbilityData.Cost) -> bool:
	match cost:
		AbilityData.Cost.ACTION:
			return has_action
		AbilityData.Cost.BONUS_ACTION:
			return has_bonus_action
		_:
			return has_action and has_bonus_action


func pay(cost: AbilityData.Cost) -> void:
	if cost != AbilityData.Cost.BONUS_ACTION:
		has_action = false
	if cost != AbilityData.Cost.ACTION:
		has_bonus_action = false
	

func _mount_visual(scene: PackedScene, facing: StringName = &"down") -> void:
	if visuals != null:
		visuals.queue_free()
		remove_child(visuals)
		visuals = null
	if scene == null:
		push_warning("Character %s has no visual: set `visual` on its CharacterDefinition" % name)
		return
	var node := scene.instantiate()
	visuals = node as CharacterVisuals
	if visuals == null:
		push_error("Character %s: visual scene root must be a CharacterVisuals" % name)
		node.free()
		return
	if data != null:
		visuals.form = data.stats.form_anim_prefix
	visuals.play(&"idle", facing)
	add_child(visuals)
	visuals.bind(self)
