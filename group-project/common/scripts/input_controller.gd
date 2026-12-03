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

## Test hooks, bound to F1-F4 in the input map. Not gameplay: a normal run has no way into
## COMBAT yet, so these hand a tester the entry points. `Main` decides what each one does.
## Delete this and the four actions in `project.godot` once something in the game starts a
## fight on its own -- board item #38.
const DEBUG_ACTIONS: Array[StringName] = [
	&"debug_encounter",
	&"debug_boss",
	&"debug_talk",
	&"debug_player_turns",
]

## Camera yaw steps and zoom steps are deliberately discrete (see SPEC.md #17): one press
## is one step, and holding does not accumulate.
signal camera_rotate_requested(steps: int)
signal camera_zoom_requested(steps: int)

## Screen-space movement intent, x right and y down, already deadzoned. Emitted only when
## it changes, including the change back to zero. The listener maps it into world space --
## this cannot do that itself without knowing the camera's yaw, which is the rig's business.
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
signal cell_hovered(cell: Vector2i)
signal hover_cleared()
signal cell_selected(cell: Vector2i)

## A test hook was pressed. `action` is one of `DEBUG_ACTIONS`. Separate from the gameplay
## intents above, and emitted in any context, because its whole job is to reach a state the
## game cannot reach on its own yet.
signal debug_requested(action: StringName)

signal context_changed(context: Context)
signal lock_changed(is_locked: bool)

## Height of the plane cursor rays are intersected against. Zero is the grid floor.
@export var pick_plane_height: float = 0.0

var context: Context = Context.NONE

## Reason -> how many holders currently hold it. Counted rather than a set, so two
## overlapping holders that pick the same reason do not unlock each other.
var _locks: Dictionary[StringName, int] = {}
var _move_axis: Vector2 = Vector2.ZERO

## Set whenever held movement is dropped. A key that was already down when input was taken
## away must be released and pressed again before it walks anyone: the world may have moved
## on in the meantime -- most obviously the camera yaw, which would send the same key in a
## different world direction.
var _axis_needs_repress: bool = false
## Last cardinal direction the stick was reported in while navigating a menu. Held so a
## stick that stays pushed over does not keep stepping.
var _menu_direction: Vector2i = Vector2i.ZERO
var _hovered_cell: Vector2i = Vector2i.ZERO
var _has_hover: bool = false


func _ready() -> void:
	# Pause still has to be dismissable while the tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.state_changed.connect(_on_state_changed)
	_sync_context()


## Hold input off while a tween or transition owns the screen (camera rotation, a cell
## step, a scene fade). Reasons are named so an unbalanced lock is debuggable rather than
## leaving input mysteriously dead.
func lock(reason: StringName) -> void:
	var was_locked := is_locked()
	_locks[reason] = _locks.get(reason, 0) + 1
	if not was_locked:
		_release_held_input()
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


func is_locked() -> bool:
	return not _locks.is_empty()


## Every lock currently held, for debugging a stuck input state.
func active_locks() -> Array[StringName]:
	return _locks.keys()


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
## cannot leave a character walking forever.
func _release_held_input() -> void:
	_axis_needs_repress = true
	_menu_direction = Vector2i.ZERO
	if _move_axis != Vector2.ZERO:
		_move_axis = Vector2.ZERO
		move_axis_changed.emit(_move_axis)
	_clear_hover()


func _clear_hover() -> void:
	if not _has_hover:
		return
	_has_hover = false
	hover_cleared.emit()


func _process(_delta: float) -> void:
	# Held movement is polled rather than event-driven: a held key emits no new events, and
	# an analog stick resting off-center emits none either.
	# A focused Control owns the keyboard: typing WASD into a text field must not also walk
	# the character. `_unhandled_input` gets this for free; polled input has to ask.
	var accepts := _accepts_world_input() and get_viewport().gui_get_focus_owner() == null
	if not accepts:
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

	# Test hooks come first and ignore the context and the lock, because the states they
	# exist to reach are the ones the game cannot reach by itself. They are still
	# `_unhandled_input`, so a focused Control swallows them before they get here.
	for action: StringName in DEBUG_ACTIONS:
		if event.is_action_pressed(action):
			debug_requested.emit(action)
			get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed(&"pause"):
		# Only consume it if it actually paused: a state that refuses PAUSE should let the
		# press fall through to whatever else wants Escape.
		if _handle_pause():
			get_viewport().set_input_as_handled()
		return

	if is_locked():
		return

	# Confirm and cancel are the two intents every context wants -- advancing dialogue,
	# backing out of a menu, committing a selection -- so they are not gated to the world
	# contexts. They are still gated to *having* a context.
	if context == Context.NONE:
		return

	if event.is_action_pressed(&"confirm"):
		confirm_pressed.emit()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"cancel"):
		cancel_pressed.emit()
		get_viewport().set_input_as_handled()
		return

	if context == Context.MENU:
		var step := _menu_step(event)
		if step != Vector2i.ZERO:
			navigate_requested.emit(step)
			get_viewport().set_input_as_handled()
		return

	if not _accepts_world_input():
		return

	if event.is_action_pressed(&"camera_rotate_left"):
		camera_rotate_requested.emit(-1)
	elif event.is_action_pressed(&"camera_rotate_right"):
		camera_rotate_requested.emit(1)
	elif event.is_action_pressed(&"camera_zoom_in"):
		camera_zoom_requested.emit(1)
	elif event.is_action_pressed(&"camera_zoom_out"):
		camera_zoom_requested.emit(-1)
	elif event is InputEventMouseMotion:
		_update_hover(event.position)
		return  # Motion is not a decision; leave it for anyone else watching the cursor.
	elif event.is_action_pressed(&"select") and event is InputEventMouseButton:
		# Pointer-only on purpose. `select` has no gamepad binding, because a pad has no
		# cursor to select *with* -- that needs a real gamepad cell cursor, which is still
		# outstanding (see SPEC.md). Binding it to the pad's confirm button instead would
		# be dead code: `confirm` is handled above and consumes the press first.
		var cell = _cell_at_screen(event.position)
		if cell == null:
			return
		cell_selected.emit(cell)
	else:
		return
	get_viewport().set_input_as_handled()


## One menu step from `event`, or zero.
##
## A key repeats: holding a direction walks down a choice list, which is what key echo is
## for. A stick does not. It sends a fresh motion event for every twitch past the deadzone
## and `is_echo()` is always false on those, so taking them at face value would race the
## cursor through the list while the stick was merely being held. The stick is therefore
## tracked as a direction and only reported when that direction changes -- one step per
## flick, and releasing it back to centre arms the next one.
func _menu_step(event: InputEvent) -> Vector2i:
	if event is InputEventJoypadMotion:
		var axis := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
		var direction := Vector2i.ZERO
		if absf(axis.y) >= absf(axis.x):
			direction = Vector2i(0, signi(roundi(axis.y)))
		else:
			direction = Vector2i(signi(roundi(axis.x)), 0)
		if direction == _menu_direction:
			return Vector2i.ZERO
		_menu_direction = direction
		return direction
	if not (event is InputEventKey or event is InputEventAction):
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
	return not is_locked() and (context == Context.EXPLORATION or context == Context.COMBAT)


func _update_hover(screen: Vector2) -> void:
	var cell = _cell_at_screen(screen)
	if cell == null:
		_clear_hover()
		return
	if _has_hover and cell == _hovered_cell:
		return
	_hovered_cell = cell
	_has_hover = true
	cell_hovered.emit(cell)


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
