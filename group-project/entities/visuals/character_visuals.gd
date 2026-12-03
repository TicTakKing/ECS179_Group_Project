class_name CharacterVisuals
extends Node3D

## A one-shot action finished (attack, hurt, death). Not emitted for looping actions.
signal action_finished(action: StringName)
## The attack's damage frame. Keyed by a method-call track on `emit_hit()`.
signal hit

const DIRECTIONS: Array[StringName] = [&"down", &"left", &"right", &"up"]
## Every visual must have all of these in all four directions. `run` is optional.
const REQUIRED_ACTIONS: Array[StringName] = [&"idle", &"walk", &"attack", &"hurt", &"death"]
const LOOPING_ACTIONS: Array[StringName] = [&"idle", &"walk", &"run"]
const RESTING_ACTION: StringName = &"idle"
## Holds its last frame instead of returning to idle.
const FINAL_ACTION: StringName = &"death"

@export var player: AnimationPlayer
@export var sprite: Sprite3D  ## Must be an IsoSprite3D; checked in the warnings below.

var current_action: StringName = RESTING_ACTION
var current_direction: StringName = &"down"


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if player == null:
		push_error("CharacterVisual '%s' has no AnimationPlayer assigned" % name)
		return
	player.animation_finished.connect(_on_animation_finished)
	play_action(RESTING_ACTION, current_direction)


## Plays `{action}_{direction}`. `direction` is a screen direction (down/left/right/up);
## turning the character's grid facing into one, using the camera's yaw, is the caller's job.
func play_action(action: StringName, direction: StringName = current_direction) -> void:
	var anim := _anim_name(action, direction)
	if not player.has_animation(anim):
		push_warning("CharacterVisual '%s' has no animation '%s'" % [name, anim])
		# Anyone awaiting this must not hang the turn queue on a missing animation.
		# Deferred, because the caller awaits the signal only after this call returns.
		if action not in LOOPING_ACTIONS:
			action_finished.emit.call_deferred(action)
		return

	var looping := player.get_animation(anim).loop_mode != Animation.LOOP_NONE
	current_action = action
	current_direction = direction
	# Callers may re-request "walk_left" every step; restarting would stutter it.
	# A one-shot always restarts, so two attacks in a row both play.
	if looping and player.current_animation == anim and player.is_playing():
		return
	player.play(anim)


## Called from a method-call track on the attack animations, at the impact frame.
func emit_hit() -> void:
	hit.emit()


func _on_animation_finished(anim_name: StringName) -> void:
	# Only non-looping animations get here.
	var action := StringName(String(anim_name).rsplit("_", true, 1)[0])
	if action != FINAL_ACTION:
		# Back to rest first, so a caller that reacts to the signal by playing
		# something else is not overridden by us.
		play_action(RESTING_ACTION, current_direction)
	action_finished.emit(action)


func _anim_name(action: StringName, direction: StringName) -> StringName:
	return StringName("%s_%s" % [action, direction])


## The designer's checklist, shown on the node in the editor.
func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if sprite == null:
		warnings.append("Assign `sprite`. Without an IsoSprite3D the character draws nothing.")
	elif sprite.get_script() == null or sprite.get_script().get_global_name() != &"IsoSprite3D":
		warnings.append("`sprite` is a plain Sprite3D, which renders squashed in game. Use IsoSprite3D.")
	if player == null:
		warnings.append("Assign `player` to this scene's AnimationPlayer.")
		return warnings

	var missing: PackedStringArray = []
	var bad_loop: PackedStringArray = []
	for action in REQUIRED_ACTIONS:
		for direction in DIRECTIONS:
			var anim := _anim_name(action, direction)
			if not player.has_animation(anim):
				missing.append(anim)
				continue
			var loops := player.get_animation(anim).loop_mode != Animation.LOOP_NONE
			if loops != (action in LOOPING_ACTIONS):
				bad_loop.append(anim)
	if not missing.is_empty():
		warnings.append("Missing animations: " + ", ".join(missing))
	if not bad_loop.is_empty():
		warnings.append("Loop mode is wrong on: %s. Idle and walk must loop; attack, hurt and death must not, or `action_finished` never fires." % ", ".join(bad_loop))
	return warnings
