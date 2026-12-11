class_name CharacterVisuals
extends Node3D

## A signal for a non-looping animation like attack, hurt, or death
signal animation_finished(anim: StringName)
## A signal for the exact moment in an animation where an attack hits (called in the AnimationPlayer itself)
signal hit

## Constant which determines what direction the character is facing.
const FACING := {
Vector2i(0, 1): &"down",
Vector2i(-1, 0): &"left",
Vector2i(1, 0): &"right",
Vector2i(0, -1): &"up",
}

## Animations which play then fall back to idle
const ONE_SHOTS: Array[StringName] = [&"attack", &"hurt"]

## Cell hash shared with Billboard so combat sprites start their loops out of step too.
const PHASE_MIX_X: int = 73856093
const PHASE_MIX_Y: int = 19349663
const PHASE_STEPS: int = 64

## Defaults to idle_down
var state: StringName = &"idle"
## The way the character faces on the grid, named as it reads with the camera unturned.
## The clip played is the row that shows this direction through the current camera, so
## a fighter keeps facing its target when the view turns (#203).
var facing: StringName = &"down"
## The sheet row actually playing: `facing` turned through the camera.
var _shown_facing: StringName = &"down"
var _character: Character
## Animation prefix specifically for shape changing boss
var form: StringName = &""
## Clips a transformation still has to play, front first. Played one by one from
## `_on_player_finished` rather than through `AnimationPlayer.queue()`, which reports the
## clip it left only after starting the next one.
var _transform_clips: Array[StringName] = []

var _last_hp: int = -1

@onready var sprite: IsoSprite3D = $IsoSprite3D
@onready var player: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	# connects signal
	player.animation_finished.connect(_on_player_finished)
	play(state, facing)

func play(new_state: StringName, new_facing: StringName = facing) -> void:
	state = new_state
	facing = new_facing
	if not is_node_ready():
		return # _ready() plays whatever was asked for before the scene was in the tree.
	_shown_facing = shown_facing()
	var wanted := find(state, _shown_facing)
	if wanted.is_empty():
		wanted = anim_name(state, _shown_facing)
		push_warning("%s has no animation '%s'" % [owner_name(), wanted])
		# Anyone awaiting this one-shot must not hang. Deferred, because the caller
		# starts awaiting only after play() returns.
		if state in ONE_SHOTS or state == &"death":
			animation_finished.emit.call_deferred(wanted)
		return
		# A looping animation that is already playing keeps going instead of restarting.
		# One-shots always restart, so two hits in a row both show.
	if player.current_animation == wanted and player.is_playing() and state not in ONE_SHOTS:
		return
	var animation := player.get_animation(wanted)
	_apply_sheet(animation)
	_transform_clips.clear()
	player.play(wanted)
	_apply_cell_phase(animation)


## Turns to face a grid direction, keeping the current state.
func face(direction: Vector2i) -> void:
	var new_facing: StringName = FACING.get(direction, facing)
	# Transformation clips have a single row; the idle that follows picks this facing up.
	if state == &"transform":
		facing = new_facing
		return
	play(state, new_facing)


## The sheet row that shows `facing` through the camera drawing this character.
func shown_facing() -> StringName:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	return IsoMetrics.screen_facing(facing, camera)


func _process(_delta: float) -> void:
	# A camera turn changes which row shows the same facing. Looping poses and the death pose
	# follow it. Attack and hurt keep the row they started in, because `play_and_wait` is
	# waiting on that clip's name, and the idle they fall back to picks up the new row.
	if state in ONE_SHOTS:
		return
	var turned := shown_facing()
	if turned == _shown_facing:
		return
	var wanted := find(state, turned)
	if wanted.is_empty():
		return
	var playing := player.is_playing()
	var position_s := player.current_animation_position if playing else 0.0
	_shown_facing = turned
	var animation := player.get_animation(wanted)
	_apply_sheet(animation)
	if state == &"death" and not playing:
		# Already lying there: show the new row's last frame without replaying the fall.
		player.assigned_animation = wanted
		player.seek(animation.length, true, true)
		return
	player.play(wanted)
	player.seek(fmod(position_s, maxf(animation.length, 0.001)), true)


## For combat: plays a one-shot and returns when that animation ends.
## `await visuals.play_and_wait(&"attack")`
func play_and_wait(new_state: StringName) -> void:
	play(new_state)
	var wanted := find(new_state, _shown_facing)
	if wanted.is_empty():
		wanted = anim_name(new_state, _shown_facing)
	while true:
		var finished: StringName = await animation_finished
		if finished == wanted:
			return


## Called by a method track in the designer's attack animations, on the impact frame.
func emit_hit() -> void:
	hit.emit()

## Whether this scene holds its own clips for a form.
func has_form(a_form: StringName) -> bool:
	return is_node_ready() and not _resolve(StringName("%s_idle_down" % a_form)).is_empty()


## Drops the current disguise, laughs in the mimic's own body, then takes the next one, idling
## in it once done. With no current form (the start of a fight) it begins at the laugh.
## A scene without `boss_laugh` still transforms, just without laughing.
func change_form(new_form: StringName) -> void:
	var had_form := not form.is_empty()
	var leave := _resolve(StringName("boss_reset_%s" % form)) if had_form else &""
	var laugh := _resolve(&"boss_laugh")
	var enter := _resolve(StringName("boss_to_%s" % new_form))
	form = new_form
	# The next hp_changed is the new form's HP share, not a blow, so it must not play hurt.
	_last_hp = -1
	if enter.is_empty() or (had_form and leave.is_empty()):
		play(&"idle")
		return
	var clips: Array[StringName] = []
	for clip: StringName in [leave, laugh, enter]:
		if not clip.is_empty():
			clips.append(clip)
	state = &"transform"
	_transform_clips = clips
	_play_next_transform_clip()


func _play_next_transform_clip() -> void:
	var clip: StringName = _transform_clips.pop_front()
	_apply_sheet(player.get_animation(clip))
	player.play(clip)


## Opens a fight in the mimic's own body: it laughs, then puts on the form it is wearing.
func reveal() -> void:
	var wearing := form
	form = &""
	change_form(wearing)


## Called once by Character after it adds this scene as a child.
func bind(character: Character) -> void:
	_character = character
	character.hp_changed.connect(_on_hp_changed)
	character.knocked_out.connect(_on_knocked_out)
	character.ability_impact_presented.connect(_on_ability_impact_presented)
	var current := player.current_animation
	if not current.is_empty() and player.is_playing():
		_apply_cell_phase(player.get_animation(current))


## Starts a loop at the same deterministic fraction of its cycle for every animation.
## One-shots always begin at their authored first frame.
func _apply_cell_phase(animation: Animation) -> void:
	if state in ONE_SHOTS or state == &"death" or animation.loop_mode == Animation.LOOP_NONE:
		return
	if _character == null:
		return
	var phase := _phase_for_cell(_character.cell)
	if phase > 0.0:
		player.seek(animation.length * phase, true)


static func _phase_for_cell(cell: Vector2i) -> float:
	var mixed: int = absi((cell.x * PHASE_MIX_X) ^ (cell.y * PHASE_MIX_Y))
	return float(mixed % PHASE_STEPS) / float(PHASE_STEPS)


## Set the sheet before playback so frame_coords keys address the new sheet
## even when their track comes first.
func _apply_sheet(anim: Animation) -> void:
	for property: StringName in [&"hframes", &"vframes", &"texture"]:
		var track := anim.find_track(NodePath("IsoSprite3D:%s" % property), Animation.TYPE_VALUE)
		if track >= 0 and anim.track_get_key_count(track) > 0:
			sprite.set(property, anim.track_get_key_value(track, 0))


## The full name the AnimationPlayer knows `<state>_<facing>` by: "idle_down" in the
## default library, "archer_animations/idle_down" in a library loaded from a file. A
## shapeshifter's `<form>_<state>_<facing>` clip wins. Empty if no library has either.
func find(a_state: StringName, a_facing: StringName) -> StringName:
	var bare := anim_name(a_state, a_facing)
	if not form.is_empty():
		var prefixed := _resolve(StringName("%s_%s" % [form, bare]))
		if not prefixed.is_empty():
			return prefixed
	return _resolve(bare)


func _resolve(bare: StringName) -> StringName:
	if player.has_animation(bare):
		return bare
	for library in player.get_animation_library_list():
		var full := StringName("%s/%s" % [library, bare])
		if player.has_animation(full):
			return full
	return &""



static func anim_name(a_state: StringName, a_facing: StringName) -> StringName:
	return StringName("%s_%s" % [a_state, a_facing])


func owner_name() -> String:
	return String(get_parent().name) if get_parent() != null else String(name)


## hp_changed also fires on setup and on heals. A drop above 0 plays hurt, and a drop to 0 is
## left to knocked_out, which plays death instead. A rise from the floor stands a downed fighter
## back up: a heal, or a Regen that ticks after they went down, leaves them upright and not lying there
func _on_hp_changed(current: int, _max_hp: int) -> void:
	if state == &"death" and current > 0:
		play(&"idle")
	if _character.ability_impact_hp_before < 0 and _last_hp >= 0 and current < _last_hp and current > 0:
		play(&"hurt")
	_last_hp = current


func _on_knocked_out() -> void:
	if _character.ability_impact_hp_before < 0:
		play(&"death")


func _on_ability_impact_presented(hp_delta: int, lethal: bool) -> void:
	if hp_delta < 0:
		play(&"death" if lethal else &"hurt")

func _on_player_finished(anim: StringName) -> void:
	# A transformation reports once, when its last clip ends.
	if state == &"transform" and not _transform_clips.is_empty():
		_play_next_transform_clip()
		return
	if state in ONE_SHOTS or state == &"transform":
		play(&"idle")
	animation_finished.emit(anim)
