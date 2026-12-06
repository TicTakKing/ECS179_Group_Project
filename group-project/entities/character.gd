class_name Character
extends Node3D
## Scene actor for a fighter. Stats live on PartyMemberData; this node presents/syncs them.

signal hp_changed(current_hp: int, max_hp: int)
signal knocked_out

const DEFAULT_VISUAL := preload("res://entities/visuals/animation_scenes/character_visuals.tscn")

var data: PartyMemberData
## Grid cell for pathfinding / AI. While `grid` is set, every change keeps the grid's
## occupant registry in step, so "who is on this cell" can never go stale.
var cell: Vector2i = Vector2i.ZERO:
	set(value):
		cell = value
		if grid != null:
			grid.move_occupant(self, value)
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
## The look, made from `data.visual` by setup(). Only listens to this node.
var visuals: CharacterVisuals

func setup(from: PartyMemberData, start_cell: Vector2i = Vector2i.ZERO, player_side: bool = true) -> void:
	data = from
	name = from.display_name
	cell = start_cell
	_mount_visual(from.visual)
	is_player_side = player_side
	status_effects.clear()
	hp_changed.emit(data.hp, data.max_hp)


func apply_status(effect: StatusEffectData) -> void:
	if effect == null:
		return
	# Copy so counting down duration doesn't change the shared resource.
	status_effects.append(effect.duplicate())
	print("[Character] %s gained status %s" % [name, String(effect.id)])


## Called once at the start of this character's turn.
func tick_status_effects() -> void:
	for effect in status_effects:
		if effect.hp_per_turn < 0:
			apply_damage(-effect.hp_per_turn)
		elif effect.hp_per_turn > 0:
			heal(effect.hp_per_turn)
		effect.duration_turns -= 1
	status_effects = status_effects.filter(func(e): return e.duration_turns > 0)



func is_knocked_out() -> bool:
	return data == null or data.is_knocked_out()


func apply_damage(amount: int) -> void:
	if data == null:
		push_error("Character.apply_damage: call setup() first")
		return
	data.apply_damage(amount)
	hp_changed.emit(data.hp, data.max_hp)
	if data.is_knocked_out():
		knocked_out.emit()


## Lands an attack's raw damage after this unit's armor, returning what got through
func take_hit(raw: int) -> int:
	if data == null:
		push_error("Character.take_hit: call setup() first")
		return 0
	var dealt := data.stats.damage_taken(raw)
	apply_damage(dealt)
	return dealt


func heal(amount: int) -> void:
	if data == null:
		return
	data.heal(amount)
	hp_changed.emit(data.hp, data.max_hp)


func start_turn() -> void:
	has_action = true
	has_bonus_action = true
	moves_left = data.move_range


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
	

func _mount_visual(scene: PackedScene) -> void:
	if visuals != null:
		visuals.queue_free()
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
	add_child(visuals)
	visuals.bind(self)
