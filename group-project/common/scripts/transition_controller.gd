extends CanvasLayer
## Full-screen transition overlay (fade and directional dungeon-entry wipe).
## Listens to EventBus.transition_requested and emits EventBus.transition_finished.

const SHADER_PATH := "res://common/shaders/transition.gdshader"
const MODE_FADE := 0
const MODE_WIPE := 1
const WIPE_KINDS: Array[StringName] = [&"wipe", &"dungeon_wipe", &"dungeon_entry"]

@export var duration_sec: float = 0.4
@export var wipe_dir: Vector2 = Vector2(1.0, 0.25)
@export var edge_softness: float = 0.12

var _overlay: ColorRect
var _material: ShaderMaterial
var _tween: Tween
var _progress: float = 0.0
var _mode: int = MODE_FADE
var _playing: bool = false


func _enter_tree() -> void:
	if not EventBus.transition_requested.is_connected(_on_transition_requested):
		EventBus.transition_requested.connect(_on_transition_requested)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100
	if _overlay == null:
		_build_overlay()


func _exit_tree() -> void:
	_kill_tween()
	if _overlay != null:
		_reset_to_idle()
	else:
		_playing = false
		_set_progress(0.0)
	if EventBus.transition_requested.is_connected(_on_transition_requested):
		EventBus.transition_requested.disconnect(_on_transition_requested)


func play(kind: StringName = &"fade") -> void:
	EventBus.transition_requested.emit(kind)


func play_in(kind: StringName = &"fade") -> void:
	if not _is_ready_in_tree():
		return
	var tween := _begin_transition(kind)
	tween.tween_method(_set_progress, _progress, 1.0, _half_duration())
	tween.finished.connect(func() -> void:
		_tween = null
		_playing = false
		_set_progress(1.0)
	)


func play_out(kind: StringName = &"fade") -> void:
	if not _is_ready_in_tree():
		return
	var tween := _begin_transition(kind)
	tween.tween_method(_set_progress, _progress, 0.0, _half_duration())
	tween.finished.connect(_reset_to_idle)


func set_instant(progress: float, kind: StringName = &"fade") -> void:
	if not _is_ready_in_tree():
		return
	_kill_tween()
	_playing = false
	_apply_mode(kind)
	_set_progress(progress)
	var is_idle := is_zero_approx(_progress)
	_overlay.visible = not is_idle
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE if is_idle else Control.MOUSE_FILTER_STOP


func is_playing() -> bool:
	return _playing


func current_progress() -> float:
	return _progress


func current_mode() -> int:
	return _mode


func get_overlay() -> ColorRect:
	return _overlay


func mode_for_kind(kind: StringName) -> int:
	return MODE_WIPE if WIPE_KINDS.has(kind) else MODE_FADE


func _build_overlay() -> void:
	_overlay = ColorRect.new()
	_overlay.name = "Overlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.color = Color.WHITE
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.visible = false

	var shader := load(SHADER_PATH) as Shader
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter(&"color", UiDesign.INK)
	_material.set_shader_parameter(&"mode", _mode)
	_material.set_shader_parameter(&"progress", 0.0)
	_material.set_shader_parameter(&"wipe_dir", wipe_dir)
	_material.set_shader_parameter(&"edge_softness", edge_softness)
	_overlay.material = _material
	add_child(_overlay)


func _on_transition_requested(kind: StringName) -> void:
	if not _is_ready_in_tree():
		return
	var half_sec := _half_duration()
	var tween := _begin_transition(kind)
	tween.tween_method(_set_progress, _progress, 1.0, half_sec)
	tween.tween_method(_set_progress, 1.0, 0.0, half_sec)
	tween.finished.connect(_on_cycle_finished.bind(kind))


func _is_ready_in_tree() -> bool:
	return _overlay != null and is_inside_tree()


func _begin_transition(kind: StringName) -> Tween:
	_kill_tween()
	_playing = true
	_apply_mode(kind)
	_overlay.visible = true
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	return _tween


func _half_duration() -> float:
	return maxf(duration_sec * 0.5, 0.01)


func _reset_to_idle() -> void:
	_kill_tween()
	_playing = false
	_set_progress(0.0)
	if _overlay != null:
		_overlay.visible = false
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _on_cycle_finished(kind: StringName) -> void:
	_reset_to_idle()
	EventBus.transition_finished.emit(kind)


func _apply_mode(kind: StringName) -> void:
	_mode = mode_for_kind(kind)
	if _material != null:
		_material.set_shader_parameter(&"mode", _mode)
		_material.set_shader_parameter(&"wipe_dir", wipe_dir)
		_material.set_shader_parameter(&"edge_softness", edge_softness)


func _set_progress(value: float) -> void:
	_progress = clampf(value, 0.0, 1.0)
	if _material != null:
		_material.set_shader_parameter(&"progress", _progress)


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
