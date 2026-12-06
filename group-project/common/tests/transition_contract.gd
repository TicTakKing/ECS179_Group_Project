## Checks the screen transition contract (#26) without manual playtesting:
## 1) `transition.gdshader` loads cleanly.
## 2) `TransitionController` builds a full-screen `ColorRect` + `ShaderMaterial` at layer 100
##    with `PROCESS_MODE_ALWAYS` and idle state `visible == false` / `MOUSE_FILTER_IGNORE`.
## 3) `&"fade"` uses mode 0; `&"wipe"`, `&"dungeon_wipe"`, `&"dungeon_entry"` use mode 1.
## 4) Active transitions block mouse input (`MOUSE_FILTER_STOP`), tween `progress`, emit
##    `EventBus.transition_finished(kind)`, and return cleanly to idle.
## 5) Interrupting an active transition kills the old tween cleanly without emitting stale
##    completion or leaving the overlay stuck visible.
##
## Run from the project root:
##     godot --headless --path . common/tests/transition_contract.tscn
extends Node

const TransitionControllerScript := preload("res://common/scripts/transition_controller.gd")
const SHADER_PATH := "res://common/shaders/transition.gdshader"

var _failures: int = 0
var _finished_kinds: Array[StringName] = []


func _ready() -> void:
	await get_tree().process_frame
	EventBus.transition_finished.connect(_on_transition_finished)
	_check_shader()
	await _check_controller()
	EventBus.transition_finished.disconnect(_on_transition_finished)
	if _failures == 0:
		print("transition contract: all checks passed")
	else:
		printerr("transition contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _on_transition_finished(kind: StringName) -> void:
	_finished_kinds.append(kind)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _check_shader() -> void:
	print("-- shader")
	var shader := load(SHADER_PATH) as Shader
	_expect(shader != null, "transition.gdshader loads as Shader")
	if shader != null:
		_expect(shader.get_mode() == Shader.MODE_CANVAS_ITEM, "shader mode is canvas_item")


func _check_controller() -> void:
	print("-- controller")
	var controller: CanvasLayer = TransitionControllerScript.new()
	controller.duration_sec = 0.08
	add_child(controller)
	await get_tree().process_frame

	_expect(controller.layer == 100, "TransitionController renders on layer 100")
	_expect(
		controller.process_mode == Node.PROCESS_MODE_ALWAYS,
		"TransitionController uses PROCESS_MODE_ALWAYS"
	)

	var overlay: ColorRect = controller.get_overlay()
	_expect(overlay != null, "ColorRect overlay is created in _ready()")
	if overlay == null:
		controller.queue_free()
		return

	_expect(
		is_equal_approx(overlay.anchor_right, 1.0) and is_equal_approx(overlay.anchor_bottom, 1.0),
		"overlay anchors fill the screen"
	)
	var mat := overlay.material as ShaderMaterial
	_expect(mat != null, "overlay uses a ShaderMaterial")
	if mat != null:
		_expect(
			mat.shader != null and mat.shader.resource_path == SHADER_PATH,
			"ShaderMaterial references transition.gdshader"
		)
		_expect(
			Color(mat.get_shader_parameter(&"color")).is_equal_approx(UiDesign.INK),
			"default shader color matches UiDesign.INK"
		)

	_expect(not overlay.visible, "idle overlay is hidden")
	_expect(
		overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"idle overlay ignores mouse input"
	)
	_expect(not controller.is_playing(), "idle controller reports is_playing() == false")
	_expect(is_zero_approx(controller.current_progress()), "idle progress is 0.0")

	await _run_cycle_check(controller, overlay, mat, &"fade", 0)
	await _run_cycle_check(controller, overlay, mat, &"wipe", 1)
	await _run_cycle_check(controller, overlay, mat, &"dungeon_wipe", 1)
	await _run_cycle_check(controller, overlay, mat, &"dungeon_entry", 1)

	print("-- play_in / play_out / set_instant")
	controller.play_in(&"dungeon_entry")
	await _wait_until_idle(controller)
	_expect(
		is_equal_approx(controller.current_progress(), 1.0)
		and overlay.visible
		and overlay.mouse_filter == Control.MOUSE_FILTER_STOP,
		"play_in reaches progress 1.0 while visible and blocking input"
	)
	controller.play_out(&"dungeon_entry")
	await _wait_until_idle(controller)
	_expect(
		is_zero_approx(controller.current_progress())
		and not overlay.visible
		and overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"play_out returns to idle (progress 0.0, hidden, MOUSE_FILTER_IGNORE)"
	)

	controller.set_instant(0.5, &"wipe")
	_expect(
		is_equal_approx(controller.current_progress(), 0.5)
		and int(mat.get_shader_parameter(&"mode")) == 1
		and overlay.visible
		and overlay.mouse_filter == Control.MOUSE_FILTER_STOP,
		"set_instant(0.5, wipe) applies mode 1 and progress 0.5"
	)
	controller.set_instant(0.0, &"fade")
	_expect(
		is_zero_approx(controller.current_progress())
		and not overlay.visible
		and overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"set_instant(0.0) restores idle state"
	)

	print("-- interruption")
	controller.duration_sec = 0.25
	_finished_kinds.clear()
	EventBus.transition_requested.emit(&"fade")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(controller.is_playing(), "initial transition is active before interruption")
	EventBus.transition_requested.emit(&"dungeon_entry")
	_expect(
		int(mat.get_shader_parameter(&"mode")) == 1 and controller.is_playing(),
		"interrupting transition switches mode to 1 cleanly"
	)
	await _wait_until_idle(controller)
	_expect(
		_finished_kinds == [&"dungeon_entry"],
		"only the interrupting transition emits transition_finished"
	)
	_expect(
		not overlay.visible
		and is_zero_approx(controller.current_progress())
		and is_zero_approx(float(mat.get_shader_parameter(&"progress")))
		and overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and not controller.is_playing(),
		"interrupted cycle settles cleanly back to idle"
	)

	print("-- remove / re-add mid-tween")
	controller.duration_sec = 0.25
	_finished_kinds.clear()
	EventBus.transition_requested.emit(&"fade")
	await get_tree().process_frame
	_expect(controller.is_playing(), "transition is active before remove_child")
	remove_child(controller)
	_expect(
		not controller.is_playing()
		and is_zero_approx(controller.current_progress())
		and not overlay.visible
		and overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"removing controller mid-tween resets overlay and state to idle"
	)
	add_child(controller)
	await get_tree().process_frame
	controller.duration_sec = 0.08
	_finished_kinds.clear()
	EventBus.transition_requested.emit(&"dungeon_entry")
	_expect(
		controller.is_playing(),
		"re-added controller reconnects to EventBus.transition_requested"
	)
	await _wait_until_idle(controller)
	_expect(
		_finished_kinds == [&"dungeon_entry"]
		and not overlay.visible
		and is_zero_approx(controller.current_progress())
		and overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"re-added controller completes transition and settles back to idle"
	)

	controller.queue_free()


func _run_cycle_check(
	controller: CanvasLayer,
	overlay: ColorRect,
	mat: ShaderMaterial,
	kind: StringName,
	expected_mode: int
) -> void:
	print("-- cycle %s" % String(kind))
	_finished_kinds.clear()
	EventBus.transition_requested.emit(kind)
	_expect(controller.is_playing(), "%s starts playing immediately" % String(kind))
	_expect(overlay.visible, "%s sets overlay visible" % String(kind))
	_expect(
		overlay.mouse_filter == Control.MOUSE_FILTER_STOP,
		"%s blocks mouse input while active" % String(kind)
	)
	_expect(
		int(mat.get_shader_parameter(&"mode")) == expected_mode,
		"%s sets shader mode to %d" % [String(kind), expected_mode]
	)

	var observed_progress := false
	var guard := 0
	while controller.is_playing() and guard < 120:
		await get_tree().process_frame
		if controller.current_progress() > 0.0:
			observed_progress = true
		guard += 1

	_expect(observed_progress, "%s tweens progress above 0.0" % String(kind))
	_expect(not controller.is_playing(), "%s finishes playing within timeout" % String(kind))
	_expect(_finished_kinds == [kind], "%s emits EventBus.transition_finished" % String(kind))
	_expect(not overlay.visible, "%s hides overlay at completion" % String(kind))
	_expect(
		overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"%s restores MOUSE_FILTER_IGNORE at completion" % String(kind)
	)
	_expect(
		is_zero_approx(controller.current_progress())
		and is_zero_approx(float(mat.get_shader_parameter(&"progress"))),
		"%s resets progress to 0.0 at completion" % String(kind)
	)


func _wait_until_idle(controller: CanvasLayer) -> void:
	var guard := 0
	while controller.is_playing() and guard < 120:
		await get_tree().process_frame
		guard += 1
