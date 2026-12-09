## Single owner of raw input (board item #14).
##
## Nothing else in the project reads `Input` or implements `_input` / `_unhandled_input`:
## everything subscribes to the intent signals below instead. That keeps rebinding a key a
## project-settings change rather than a code change, and it is what makes the input lock
## below actually hold -- a node reading `Input` on its own would ignore it.
##
## Raw events are turned into *intent*, not into actions. `cell_selected` says which cell
## the player pointed at; it does not know whether that means "walk there" or "target that
## enemy". The listener for the current context decides.
##
## The active context follows `GameManager`'s state, so world intents -- movement, camera,
## cell hover and selection -- only fire in the context they belong to. `confirm`, `cancel`
## and `pause` are deliberately cross-context, because every context wants them; they still
## do nothing while the context is `NONE`.
class_name InputController
extends Node

## Which set of intents is live. Derived from `GameManager`, never set from outside.
enum Context {
	NONE,  ## Nothing accepted: no camera, or between states.
	EXPLORATION,  ## Free movement on the hub/overworld.
	COMBAT,  ## Grid selection during a fight.
	MENU,  ## Dialogue, pause, game over, victory, main menu.
}

## Camera yaw steps and zoom steps are deliberately discrete (see SPEC.md #17): one press
## is one step, and holding does not accumulate.
signal camera_rotate_requested(steps: int)
signal camera_zoom_requested(steps: int)
signal day_night_preview_requested()

## Developer keys. Each exists because a public build must not expose what it reaches, and
## none is bound to a gamepad: a player with a pad in their hands cannot press one by
## accident, and `input_contract` checks that no d-pad button collides with the cursor.
##
## F7 flips `zoom_out_locked`; the rig listens and holds player zoom-out at the default
## framing while it is on (#199). F8 is the only way to hand the party's turns to the AI now
## that the HUD has no button for it (#200). F9 toggles the exploration aggro-range debug
## overlay (#191).
signal zoom_out_lock_changed(is_locked: bool)
signal party_autoplay_toggle_requested()
signal aggro_overlay_toggle_requested()

## Screen-space movement intent, x right and y down, already deadzoned. Emitted only when
## it changes, including the change back to zero. The listener maps it into world space --
## this cannot do that itself without knowing the camera's yaw, which is the rig's business.
##
## `EXPLORATION` only. In a fight the same keys and the same stick step the cell cursor
## instead, and a press would otherwise arrive twice: once as a cursor step and once as a
## walk intent, which would walk a unit on every step as soon as anything subscribes.
signal move_axis_changed(axis: Vector2)

signal confirm_pressed()
signal cancel_pressed()
signal pause_pressed()

## One step through a menu, from the same keys and stick that move a character in the
## world. Only fires in `MENU`, where the world axis is dead, so a dialogue choice list or
## a pause menu can be driven without a mouse and without reading `Input` itself.
##
## Discrete rather than an axis, and emitted on each press including key repeat, because a
## menu wants one row per press and a held key to keep stepping -- not a velocity.
signal navigate_requested(step: Vector2i)

## Grid cell under the cursor, emitted on change only. `cell_selected` is the click.
## `hover_cleared` fires when the cursor leaves the grid, or when a lock or a context
## switch drops the hover: without it a highlight would stay lit on the last cell forever.
##
## The mouse and the d-pad share this one cursor rather than having one each, so the
## gamepad lights the same highlights and fills the same readouts the mouse does, and
## whichever device moved last is the one that owns the cell.
signal cell_hovered(cell: Vector2i)
signal hover_cleared()
signal cell_selected(cell: Vector2i)

signal context_changed(context: Context)
signal lock_changed(is_locked: bool)
signal input_device_changed(using_pad: bool)

## A stick has to be pushed this far past centre to count as one step, and has to fall back
## below the second number before it can step again. One threshold is not enough: a stick
## resting near it crosses it on its own jitter, and the cursor walks off by itself.
const STICK_STEP_PUSH: float = 0.6
const STICK_STEP_RELEASE: float = 0.35

## How far a stick has to move before it counts as the player picking the pad up. Higher
## than a deadzone on purpose: a pad left on the desk with a drifting stick must not take
## the UI's focus away from somebody playing with a mouse.
const PAD_WAKE_PUSH: float = 0.5

## Exploration clicks and camera turns can pass these movement locks.
const WALK_LOCK := &"unit_mover"
const FOLLOW_LOCK := &"party_follow"

## Height of the plane cursor rays are intersected against. Zero is the grid floor.
@export var pick_plane_height: float = 0.0

var context: Context = Context.NONE

## Whether player-driven zoom-out is pinned to the camera's default framing. On during
## normal play, so the player cannot see past the intended frame or out of the dungeon;
## F7 turns it off for a developer and on again. Set through `toggle_zoom_out_lock` rather
## than assigned, so the rigs hear about it.
var zoom_out_locked: bool = true

## Reason -> how many holders currently hold it. Counted rather than a set, so two
## overlapping holders that pick the same reason do not unlock each other.
var _locks: Dictionary[StringName, int] = {}
var _move_axis: Vector2 = Vector2.ZERO

## Set whenever held movement is dropped. A key that was already down when input was taken
## away must be released and pressed again before it walks anyone: the world may have moved
## on in the meantime -- most obviously the camera yaw, which would send the same key in a
## different world direction.
var _axis_needs_repress: bool = false
## Last cardinal direction the stick was reported in while stepping a menu or the cell
## cursor. Held so a stick that stays pushed over does not keep stepping.
var _step_direction: Vector2i = Vector2i.ZERO
var _hovered_cell: Vector2i = Vector2i.ZERO
var _has_hover: bool = false
## True while the cell under the cursor got there by d-pad rather than by mouse. It is
## what makes `confirm` mean "pick this cell": with no cursor of its own a pad would
## otherwise be confirming whatever cell a mouse last happened to pass over.
var _cursor_is_stepped: bool = false
## Where a stepped cursor starts when no mouse has moved. Seeded from whoever is acting,
## and from the cursor's own cell whenever a lock takes the highlight down.
var _cursor_seed: Vector2i = Vector2i.ZERO
## Set when a lock cleared a stepped cursor, so the lock lifting can put it back. A tween
## or a camera rotation is not the player changing their mind about which cell they want.
var _cursor_resumes: bool = false
var _using_pad: bool = false

## Where the camera was last frame, so a view moving under a still mouse updates the hover
var _seen_camera := Transform3D()

var combat_pointer_picker: Callable
## Set by WorldEntities: in exploration a click on a character's body picks their cell
var exploration_pointer_picker: Callable


func _ready() -> void:
	# Pause still has to be dismissable while the tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.turn_started.connect(_on_turn_started)
	_sync_context()


## Hold input off while a tween or transition owns the screen (camera rotation, a cell
## step, a scene fade). Reasons are named so an unbalanced lock is debuggable rather than
## leaving input mysteriously dead.
func lock(reason: StringName) -> void:
	var was_locked := is_locked()
	_locks[reason] = _locks.get(reason, 0) + 1
	if not was_locked:
		# The cursor's cell survives a lock. A camera rotation or a walk tween takes the
		# highlight down for its duration, but the player has not changed their mind about
		# which cell they were on, and starting them back at the acting fighter would undo
		# every step they had taken.
		_release_held_input(true)
		lock_changed.emit(true)


func release(reason: StringName) -> void:
	var held: int = _locks.get(reason, 0)
	if held == 0:
		push_warning("InputController: released a lock that was never taken: %s" % reason)
		return
	if held == 1:
		_locks.erase(reason)
	else:
		_locks[reason] = held - 1
	if not is_locked():
		lock_changed.emit(false)
		_resume_cursor()


func is_locked() -> bool:
	return not _locks.is_empty()


## Flips the zoom-out lock and tells the rigs. Public so a test can reach it without
## synthesising an F7 press.
func toggle_zoom_out_lock() -> void:
	zoom_out_locked = not zoom_out_locked
	zoom_out_lock_changed.emit(zoom_out_locked)


## Every lock currently held, for debugging a stuck input state.
func active_locks() -> Array[StringName]:
	return _locks.keys()


## Whether a gamepad is the device in the player's hands. The UI asks before taking the
## keyboard off the world: a focused Control eats Space, Enter and the arrow keys and
## stands this controller down, which is what a pad needs and what a mouse-and-keyboard
## player must not have.
func is_pad_driving() -> bool:
	return _using_pad


func _on_state_changed(_new_state: int) -> void:
	_sync_context()


func _sync_context() -> void:
	var next := _context_for_state(GameManager.current_state)
	if next == context:
		return
	context = next
	# Intent from the old context must not survive into the new one.
	_release_held_input()
	context_changed.emit(context)


func _context_for_state(state: int) -> Context:
	match state:
		GameManager.State.EXPLORATION:
			return Context.EXPLORATION
		GameManager.State.COMBAT:
			return Context.COMBAT
		_:
			return Context.MENU


## Drops anything that is only true while a key is held, so a lock or a context switch
## cannot leave a character walking forever. `keep_cursor` is for a lock, which is a pause
## in the player's turn rather than the end of it.
func _release_held_input(keep_cursor: bool = false) -> void:
	_axis_needs_repress = true
	_step_direction = Vector2i.ZERO
	if _move_axis != Vector2.ZERO:
		_move_axis = Vector2.ZERO
		move_axis_changed.emit(_move_axis)
	_clear_hover(keep_cursor)


func _clear_hover(keep_cursor: bool = false) -> void:
	_cursor_resumes = keep_cursor and _cursor_is_stepped
	if _cursor_resumes:
		_cursor_seed = _hovered_cell
	_cursor_is_stepped = false
	if not _has_hover:
		return
	_has_hover = false
	hover_cleared.emit()


## Lights the cursor again on the cell the lock took it off. Combat only: a cursor cleared
## by leaving the fight does not come back, and `_cursor_resumes` is already false in that
## case because a context switch does not keep it.
func _resume_cursor() -> void:
	if not _cursor_resumes or context != Context.COMBAT:
		return
	_cursor_resumes = false
	_move_cursor(_cursor_seed)


## Seeds the stepped cursor on whoever is acting. A cursor moved by a d-pad has to start
## somewhere, and the acting fighter's own cell is the one cell certain to be on the grid
## and on screen -- it is also what every move cost and every range is measured from.
##
## Only the seed: the cursor stays dark until a direction is pressed, so a mouse player
## does not get a highlight and a hover readout thrown up at the start of every turn.
func _on_turn_started(actor: Node) -> void:
	if actor == null or not is_instance_valid(actor) or not ("cell" in actor):
		return
	_cursor_seed = actor.cell
	if _cursor_is_stepped:
		# A pad is driving, so follow the fight: the cursor belongs on the new actor
		# rather than wherever the last one left it.
		_move_cursor(_cursor_seed)


## Watches which device the player is holding, and consumes nothing. This is the one thing
## that cannot be answered from `_unhandled_input`: a focused Control eats exactly the
## events that would answer it, so a pad walking the HUD's buttons would never be seen at
## all and the HUD would decide it was a mouse the moment it took focus.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		if (event as InputEventJoypadButton).pressed:
			_set_using_pad(true)
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) >= PAD_WAKE_PUSH:
			_set_using_pad(true)
	elif event is InputEventMouseMotion or event is InputEventMouseButton:
		_set_using_pad(false)
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.is_echo():
			_set_using_pad(false)


func _set_using_pad(using_pad: bool) -> void:
	if _using_pad == using_pad:
		return
	_using_pad = using_pad
	input_device_changed.emit(_using_pad)


func _process(_delta: float) -> void:
	_refresh_hover_under_moving_camera()
	# Held movement is polled rather than event-driven: a held key emits no new events, and
	# an analog stick resting off-center emits none either.
	# A focused Control owns the keyboard: typing WASD into a text field must not also walk
	# the character. `_unhandled_input` gets this for free; polled input has to ask.
	if not _accepts_world_input() or context != Context.EXPLORATION:
		# Covers focus being taken without a lock or a state change.
		if _move_axis != Vector2.ZERO:
			_release_held_input()
		return

	var axis := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	if _axis_needs_repress:
		if axis != Vector2.ZERO:
			return
		_axis_needs_repress = false
	if axis.is_equal_approx(_move_axis):
		return
	_move_axis = axis
	move_axis_changed.emit(axis)


func _unhandled_input(event: InputEvent) -> void:
	# `_unhandled_input`, not `_input`: a focused Control gets first refusal, so typing in
	# the UI never reaches the world.

	if event.is_action_pressed(&"pause"):
		# Only consume it if it actually paused: a state that refuses PAUSE should let the
		# press fall through to whatever else wants Escape.
		if _handle_pause():
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"day_night_preview"):
		if context == Context.EXPLORATION or context == Context.COMBAT:
			day_night_preview_requested.emit()
			get_viewport().set_input_as_handled()
		return

	# Developer keys sit above the lock check and outside the context gate, for the same
	# reason `pause` does: a key whose whole job is to get a developer out of the state the
	# build is in is no use if the build's own state can swallow it.
	if event.is_action_pressed(&"zoom_out_unlock"):
		toggle_zoom_out_lock()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"party_autoplay_toggle"):
		party_autoplay_toggle_requested.emit()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"aggro_overlay_toggle"):
		aggro_overlay_toggle_requested.emit()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"camera_rotate_left") or event.is_action_pressed(&"camera_rotate_right"):
		if _accepts_input_during_movement():
			camera_rotate_requested.emit(-1 if event.is_action_pressed(&"camera_rotate_left") else 1)
			get_viewport().set_input_as_handled()
		return

	if is_locked():
		if context == Context.EXPLORATION and _accepts_input_during_movement() \
				and event is InputEventMouseButton and event.is_action_pressed(&"select"):
			_select_pointer_cell(event.position)
		return

	# Confirm and cancel are the two intents every context wants -- advancing dialogue,
	# backing out of a menu, committing a selection -- so they are not gated to the world
	# contexts. They are still gated to *having* a context.
	if context == Context.NONE:
		return

	if event.is_action_pressed(&"confirm"):
		# In a fight, with the cursor on a cell the d-pad put it on, confirm is the pad's
		# click: it commits that cell. It is the same press either way, read against which
		# device is driving -- a mouse player's confirm still means confirm, because a
		# cursor the mouse moved is not a stepped one.
		if context == Context.COMBAT and _cursor_is_stepped and _has_hover:
			cell_selected.emit(_hovered_cell)
		else:
			confirm_pressed.emit()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"cancel"):
		cancel_pressed.emit()
		get_viewport().set_input_as_handled()
		return

	if context == Context.MENU:
		var menu_step := _discrete_step(event)
		if menu_step != Vector2i.ZERO:
			navigate_requested.emit(menu_step)
			get_viewport().set_input_as_handled()
		return

	if not _accepts_world_input():
		return

	# A direction in a fight steps the cell cursor, which is the whole of what a pad was
	# missing: somewhere to point before `confirm` commits it.
	#
	# Discrete steps, not `move_axis_changed`: the axis is a velocity and a held stick
	# would run the cursor off the far edge of the board before the player let go. The
	# stick is tracked by direction here for the same reason a menu is.
	if context == Context.COMBAT:
		var cell_step := _discrete_step(event)
		if cell_step != Vector2i.ZERO:
			_step_cursor(cell_step)
			get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed(&"camera_zoom_in"):
		camera_zoom_requested.emit(1)
	elif event.is_action_pressed(&"camera_zoom_out"):
		camera_zoom_requested.emit(-1)
	elif event is InputEventMouseMotion:
		_update_hover(event.position)
		return  # Motion is not a decision; leave it for anyone else watching the cursor.
	elif event.is_action_pressed(&"select") and event is InputEventMouseButton:
		_select_pointer_cell(event.position)
		return
	else:
		return
	get_viewport().set_input_as_handled()


func _select_pointer_cell(screen: Vector2) -> void:
	var cell = _pointer_cell_at_screen(screen)
	if cell != null:
		cell_selected.emit(cell)
		get_viewport().set_input_as_handled()


## One discrete step from `event`, or zero. Steps a menu row or a cell, depending on the
## context that asked.
##
## A key repeats: holding a direction walks down a choice list, which is what key echo is
## for. A d-pad button is a single press with no echo and no analog value, so it takes the
## same path and one press is one step.
##
## A stick is the awkward one. It sends a fresh motion event for every twitch past the
## deadzone and `is_echo()` is always false on those, so taking them at face value would
## race the cursor through the list while the stick was merely being held. It is therefore
## tracked as a direction and only reported when that direction changes -- one step per
## flick, and falling back toward centre arms the next one. The two thresholds are what
## stop a stick resting near the edge of one from stepping on its own jitter.
func _discrete_step(event: InputEvent) -> Vector2i:
	if event is InputEventJoypadMotion:
		if not (
			event.is_action(&"move_left")
			or event.is_action(&"move_right")
			or event.is_action(&"move_up")
			or event.is_action(&"move_down")
		):
			return Vector2i.ZERO
		var axis := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
		var magnitude := axis.length()
		var direction := _step_direction
		if magnitude <= STICK_STEP_RELEASE:
			direction = Vector2i.ZERO
		elif magnitude >= STICK_STEP_PUSH:
			if absf(axis.y) >= absf(axis.x):
				direction = Vector2i(0, int(signf(axis.y)))
			else:
				direction = Vector2i(int(signf(axis.x)), 0)
		# Between the two thresholds the last reported direction stands: neither a new step
		# nor a re-arm.
		if direction == _step_direction:
			return Vector2i.ZERO
		_step_direction = direction
		return direction
	if not (event is InputEventKey or event is InputEventAction or event is InputEventJoypadButton):
		return Vector2i.ZERO
	# Echo allowed: a held key should keep stepping.
	if event.is_action_pressed(&"move_up", true):
		return Vector2i(0, -1)
	if event.is_action_pressed(&"move_down", true):
		return Vector2i(0, 1)
	if event.is_action_pressed(&"move_left", true):
		return Vector2i(-1, 0)
	if event.is_action_pressed(&"move_right", true):
		return Vector2i(1, 0)
	return Vector2i.ZERO


## Pause is the one intent that survives a lock, or the game could be locked permanently by
## an unbalanced lock during a tween. Gating stays with `GameManager`, which owns the
## allowed transitions.
func _handle_pause() -> bool:
	if not GameManager.is_state(GameManager.State.PAUSE) \
			and not GameManager.can_change_to(GameManager.State.PAUSE):
		return false
	pause_pressed.emit()
	return true


func _accepts_world_input() -> bool:
	return not is_locked() and _has_world_focus()


func _accepts_input_during_movement() -> bool:
	if not _has_world_focus():
		return false
	for reason in _locks:
		if reason != WALK_LOCK and reason != FOLLOW_LOCK:
			return false
	return true


func _has_world_focus() -> bool:
	var viewport := get_viewport()
	return (
		(context == Context.EXPLORATION or context == Context.COMBAT)
		and (viewport == null or viewport.gui_get_focus_owner() == null)
	)


func _update_hover(screen: Vector2) -> void:
	var cell = _pointer_cell_at_screen(screen)
	if cell == null:
		_clear_hover()
		return
	# The mouse has taken the cursor back, so `confirm` goes back to meaning confirm.
	_cursor_is_stepped = false
	if _has_hover and cell == _hovered_cell:
		return
	_hovered_cell = cell
	_has_hover = true
	cell_hovered.emit(cell)


## Walks the cell cursor one step. Reported as a hover, not as a signal of its own, so
## every highlight and readout that already follows the mouse follows the d-pad for free.
func _step_cursor(step: Vector2i) -> void:
	var from := _hovered_cell if _has_hover else _cursor_seed
	_move_cursor(from + _cell_delta_for(step))


## A screen-space step (x right, y down) -> the cell delta it means, turned by however the
## camera is turned. With the view square on it is the identity; once the rig can yaw, a
## d-pad "right" has to follow the board as the player sees it rather than world X, or
## after a quarter turn every direction sends the cursor somewhere else.
##
## Taken off the live camera's basis rather than asked of the rig, so this stays ignorant
## of which rig is in use -- the world's or the fight's -- and of how yaw is stored.
func _cell_delta_for(step: Vector2i) -> Vector2i:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return step
	var basis := camera.global_transform.basis
	# Flattened onto the grid plane: the camera is pitched, so its own axes point into the
	# ground. +basis.z is the way back toward the viewer, which is screen-down on the board.
	var right := Vector3(basis.x.x, 0.0, basis.x.z)
	var toward_viewer := Vector3(basis.z.x, 0.0, basis.z.z)
	if right.length_squared() < 0.01 or toward_viewer.length_squared() < 0.01:
		return step  # Looking straight down the Y axis; there is no screen-right to use.
	var delta := right.normalized() * float(step.x) + toward_viewer.normalized() * float(step.y)
	return Vector2i(roundi(delta.x), roundi(delta.z))


## Nothing clamps the cell to the grid, because this does not know where the grid is and
## should not: `CellCursor` filters it. A step off the edge lights nothing and one step
## back brings the cursor home.
func _move_cursor(cell: Vector2i) -> void:
	_cursor_is_stepped = true
	if _has_hover and cell == _hovered_cell:
		return
	_hovered_cell = cell
	_has_hover = true
	cell_hovered.emit(cell)


## A visible character's body under the pointer picks their cell, if the current context's
## picker finds one. Otherwise the floor cell under the pointer. Gamepad selection still
## follows the stepped grid cursor.
func _pointer_cell_at_screen(screen: Vector2) -> Variant:
	var picker := Callable()
	if context == Context.COMBAT:
		picker = combat_pointer_picker
	elif context == Context.EXPLORATION:
		picker = exploration_pointer_picker
	if picker.is_valid():
		var picked: Variant = picker.call(screen)
		if picked is Vector2i:
			return picked
	return _cell_at_screen(screen)



## Screen position -> the grid cell under it, or `null` when there is no camera or the ray
## runs away from the grid plane.
##
## The cursor goes through `IsoMetrics.screen_to_camera` first. `Camera3D`'s own projection
## does not know about the #17 clip-space stretch the world shaders apply, so raycasting
## from a raw mouse position lands on the wrong cell -- increasingly wrong toward the top
## and bottom of the screen.
func _cell_at_screen(screen: Vector2) -> Variant:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return null
	var corrected := IsoMetrics.screen_to_camera(screen, get_viewport().get_visible_rect().size)
	var origin := camera.project_ray_origin(corrected)
	var direction := camera.project_ray_normal(corrected)
	if is_zero_approx(direction.y):
		return null
	var distance := (pick_plane_height - origin.y) / direction.y
	if distance < 0.0:
		return null
	return IsoMetrics.world_to_cell(origin + direction * distance)
	
	
## The camera can move while the mouse is still, which changes the cell it points at
func _refresh_hover_under_moving_camera() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.global_transform.is_equal_approx(_seen_camera):
		return
	_seen_camera = camera.global_transform
	if (_has_hover and not _cursor_is_stepped and not _using_pad and _accepts_world_input()
			and get_viewport().gui_get_hovered_control() == null):
		_update_hover(get_viewport().get_mouse_position())
