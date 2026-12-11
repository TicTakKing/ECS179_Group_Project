## Visual feedback for hits and heals in combat (board item #26):
## sprite flash, brief hitstop, camera shake, and floating numbers projected through `IsoMetrics`.
class_name HitFeedback
extends Node

## An HP change was shown on target. from_ability is false for one an ability didn't cause, like a poison tick
signal hit_shown(target: Character, amount: int, is_heal: bool, lethal: bool, from_ability: bool)

const DEFAULT_FLASH_SEC := 0.10
const DEFAULT_HITSTOP_SEC := 0.06
const DEFAULT_HITSTOP_TIME_SCALE := 0.05
const STRIKE_SHAKE_PX := Vector2(2.0, 1.0)
const DEFEAT_SHAKE_PX := Vector2(5.0, 3.0)
const DEFEAT_FLASH_COLOR := Color(1.0, 0.46, 0.34)
const DEFEAT_FLASH_SEC := 0.18
const STRIKE_RECOIL_SEC := 0.04
const STRIKE_SETTLE_SEC := 0.08
const DEFAULT_FLOAT_SEC := 0.65
const DEFAULT_FLOAT_DISTANCE_PX := 22.0
const DEFAULT_WORLD_OFFSET := Vector3(0.0, 1.0, 0.0)
## Status names float longer than numbers: they're words to read, not a glance
const DEFAULT_STATUS_FLOAT_SEC := 1.0
## Gap between pop-ups that start together over one fighter, before zoom
const STATUS_STACK_PX := 16.0
## The theme's outlined floating-text look (ui/theme/game_theme.tres), so a light status
## colour stays readable over a bright floor. A variation rather than an override: this
## script is kept free of per-control theme calls
const STATUS_VARIATION := &"WorldLabel"
## Floor at 0.5x so a 16px pixel-font label stays legible when CameraRig zooms out to 0.25x.
const MIN_ZOOM_SCALE := 0.5
const MAX_ZOOM_SCALE := CameraRig.ZOOM_MAX

## Node whose `Character` children are watched for `hp_changed`.
@export var fighters: Node:
	set(value):
		if fighters == value:
			return
		_unbind_fighters()
		fighters = value
		if is_inside_tree():
			_bind_fighters()

## Optional camera rig (expects a `Camera3D` child) or `Camera3D`; falls back to viewport camera.
@export var camera_rig: Node
@export var hitstop_enabled: bool = true
@export var hitstop_sec: float = DEFAULT_HITSTOP_SEC
@export var hitstop_time_scale: float = DEFAULT_HITSTOP_TIME_SCALE
@export var flash_sec: float = DEFAULT_FLASH_SEC
@export var float_sec: float = DEFAULT_FLOAT_SEC
@export var status_float_sec: float = DEFAULT_STATUS_FLOAT_SEC
@export var float_distance_px: float = DEFAULT_FLOAT_DISTANCE_PX
@export var world_offset: Vector3 = DEFAULT_WORLD_OFFSET
## Layer 0 draws above the 3D scene and below `UI` / `Menus` / `Transition` (layer 1).
@export var overlay_layer: int = 0

var _canvas_layer: CanvasLayer = null
var _bound_fighters: Node = null
var _watched: Dictionary[Character, bool] = {}
var _last_hp: Dictionary[Character, int] = {}
## Statuses that landed while an ability was resolving, held until its hit is shown so the
## name doesn't pop up during the dice roll or before the swing (the same rule as numbers)
var _pending_statuses: Dictionary[Character, Array] = {}
## Per fighter: the frame pop-ups last started over it (x) and how many did (y), so a number
## and the statuses landing with it stack instead of printing on top of each other
var _stack: Dictionary[Character, Vector2i] = {}
var _flash_records: Dictionary = {}
var _flash_gen: int = 0
var _hitstop_gen: int = 0
var _shake_camera: Camera3D
var _shake_origin := Vector2.ZERO
var _shake_tween: Tween
var _last_defeat_shake_frame := -1


func _enter_tree() -> void:
	_bind_fighters()
	if not EventBus.state_changed.is_connected(_on_state_changed):
		EventBus.state_changed.connect(_on_state_changed)
	if not EventBus.turn_skipped.is_connected(_on_turn_skipped):
		EventBus.turn_skipped.connect(_on_turn_skipped)


func _ready() -> void:
	_ensure_layer()
	_bind_fighters()


func _exit_tree() -> void:
	if EventBus.state_changed.is_connected(_on_state_changed):
		EventBus.state_changed.disconnect(_on_state_changed)
	if EventBus.turn_skipped.is_connected(_on_turn_skipped):
		EventBus.turn_skipped.disconnect(_on_turn_skipped)
	_unbind_fighters()
	_reset_hitstop()
	_clear_strike_shake()
	_restore_all_flashes()


## Plays the full feedback sequence on `target`: flash, floating number, and hitstop (damage only).
func play_hit(target: Node3D, amount: int, is_heal: bool = false, lethal: bool = false) -> void:
	if target == null or not is_instance_valid(target):
		return
	var flash_color := UiDesign.GOOD if is_heal else Color.WHITE
	var duration := flash_sec
	if lethal and not is_heal:
		flash_color = DEFEAT_FLASH_COLOR
		duration = maxf(flash_sec, DEFEAT_FLASH_SEC)
	flash_node(target, flash_color, duration)
	if not is_heal:
		trigger_hitstop(hitstop_sec)
	var world_pos: Vector3 = target.global_position if target.is_inside_tree() else target.position
	spawn_number(world_pos, amount, is_heal)


## Flashes `target` and any sprite/billboard visuals in its subtree, then restores cleanly.
func flash_node(target: Node3D, color: Color = Color.WHITE, duration: float = flash_sec) -> void:
	if target == null or not is_instance_valid(target):
		return
	var visual_nodes: Array[Node] = []
	_collect_visuals(target, visual_nodes)
	for visual: Node in visual_nodes:
		var mat := _flash_shader_material(visual)
		if mat != null:
			_flash_shader(mat, color, duration)
		elif visual is SpriteBase3D:
			_flash_sprite(visual as SpriteBase3D, color, duration)


## Briefly slows `Engine.time_scale` using an unscaled timer; overlapping calls do not restore early.
func trigger_hitstop(duration: float = hitstop_sec) -> void:
	if not hitstop_enabled or duration <= 0.0 or not is_inside_tree():
		return
	_hitstop_gen += 1
	var gen := _hitstop_gen
	Engine.time_scale = hitstop_time_scale
	await get_tree().create_timer(duration, true, false, true).timeout
	if not is_inside_tree() or gen != _hitstop_gen:
		return
	Engine.time_scale = 1.0


func _shake_on_strike(lethal: bool) -> void:
	var camera := _resolve_camera()
	if camera == null or not camera.is_current() or camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		return
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var extent := viewport_size.x if camera.keep_aspect == Camera3D.KEEP_WIDTH else viewport_size.y
	if extent <= 0.0:
		return
	var frame := Engine.get_process_frames()
	if _shake_camera == camera and _last_defeat_shake_frame == frame and not lethal:
		return
	# An area attack reports each target at the same impact. Restart from the same
	# camera offset so a hit on several fighters looks like a single strike.
	_clear_strike_shake()
	_shake_camera = camera
	_shake_origin = Vector2(camera.h_offset, camera.v_offset)
	if lethal:
		_last_defeat_shake_frame = frame
	var shake_px := DEFEAT_SHAKE_PX if lethal else STRIKE_SHAKE_PX
	var offset := shake_px * (camera.size / extent)
	_set_shake_offset(offset)
	_shake_tween = create_tween().set_ignore_time_scale(true)
	_shake_tween.tween_method(_set_shake_offset, offset, -offset * 0.4, STRIKE_RECOIL_SEC)
	_shake_tween.tween_method(_set_shake_offset, -offset * 0.4, Vector2.ZERO, STRIKE_SETTLE_SEC)
	_shake_tween.tween_callback(_clear_strike_shake)


func _set_shake_offset(offset: Vector2) -> void:
	if is_instance_valid(_shake_camera):
		_shake_camera.h_offset = _shake_origin.x + offset.x
		_shake_camera.v_offset = _shake_origin.y + offset.y


func _clear_strike_shake() -> void:
	if _shake_tween != null:
		_shake_tween.kill()
		_shake_tween = null
	_set_shake_offset(Vector2.ZERO)
	_shake_camera = null
	_last_defeat_shake_frame = -1


## Spawns a damage or heal (`+N`) floating label at `world_pos`.
func spawn_number(world_pos: Vector3, amount: int, is_heal: bool = false) -> Label:
	var mag := absi(amount)
	var text: String
	var color: Color
	if is_heal:
		text = "+%d" % mag
		color = UiDesign.GOOD
	else:
		text = "-%d" % mag if mag > 0 else "0"
		color = UiDesign.DANGER
	return spawn_text(world_pos, text, color)


## Spawns a floating `Label` at `world_pos` projected through `IsoMetrics.camera_to_screen`.
## `rise_px` starts it that much higher (before zoom) so labels that land together stack.
## `duration` overrides `float_sec`. `variation` names a theme type variation for the label;
## numbers leave it empty and take the plain Label look.
func spawn_text(
	world_pos: Vector3, text: String, color: Color,
	rise_px: float = 0.0, duration: float = -1.0, variation: StringName = &"",
) -> Label:
	if not is_inside_tree():
		return null
	_ensure_layer()
	var label := Label.new()
	label.text = text
	label.self_modulate = color
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.theme_type_variation = variation
	_canvas_layer.add_child(label)

	var seconds := float_sec if duration <= 0.0 else duration
	var zoom_scale := _resolve_zoom_scale()
	var screen_pos := project_to_screen(world_pos)
	var text_size := label.get_combined_minimum_size()
	var start_pos := screen_pos - text_size * 0.5 - Vector2(0.0, rise_px * zoom_scale)
	label.size = text_size
	label.pivot_offset = text_size * 0.5
	label.scale = Vector2.ONE * zoom_scale
	label.position = start_pos

	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(
		label, "position:y", start_pos.y - float_distance_px * zoom_scale, seconds
	).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(
		label, "self_modulate:a", 0.0, seconds * 0.65
	).set_delay(seconds * 0.35).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(label.queue_free)
	return label


## Floats a status's name over `character` in the status's colour. `slot` stacks it that
## many lines up, for when several pop-ups start over one fighter in the same frame
func spawn_status(character: Character, effect: StatusEffectData, slot: int = 0) -> Label:
	if character == null or not is_instance_valid(character) or effect == null:
		return null
	var world_pos: Vector3 = character.global_position if character.is_inside_tree() else character.position
	return spawn_text(world_pos, effect.shown_name(), effect.popup_color(),
		STATUS_STACK_PX * slot, status_float_sec, STATUS_VARIATION)


## Projects `world_pos + world_offset` into screen space, compensating for the iso clip stretch.
func project_to_screen(world_pos: Vector3) -> Vector2:
	var viewport := get_viewport()
	var viewport_size: Vector2 = (
		viewport.get_visible_rect().size if viewport != null else Vector2(UiDesign.DESIGN_SIZE)
	)
	if viewport_size == Vector2.ZERO:
		viewport_size = Vector2(UiDesign.DESIGN_SIZE)
	var cam := _resolve_camera()
	if cam == null or not is_instance_valid(cam) or not cam.is_inside_tree():
		return viewport_size * 0.5
	var projected: Vector2 = cam.unproject_position(world_pos + world_offset)
	return IsoMetrics.camera_to_screen(projected, viewport_size)


## Returns active floating `Label` nodes currently managed by this controller.
func floating_labels() -> Array[Label]:
	var out: Array[Label] = []
	if _canvas_layer == null or not is_instance_valid(_canvas_layer):
		return out
	for child: Node in _canvas_layer.get_children():
		if child is Label and not child.is_queued_for_deletion():
			out.append(child as Label)
	return out


func clear_floating_labels() -> void:
	if _canvas_layer == null or not is_instance_valid(_canvas_layer):
		return
	for child: Node in _canvas_layer.get_children():
		child.queue_free()


func _ensure_layer() -> void:
	if _canvas_layer != null and is_instance_valid(_canvas_layer):
		return
	_canvas_layer = get_node_or_null(^"FloatingNumbers") as CanvasLayer
	if _canvas_layer == null:
		_canvas_layer = CanvasLayer.new()
		_canvas_layer.name = &"FloatingNumbers"
		_canvas_layer.layer = overlay_layer
		add_child(_canvas_layer)


func _resolve_camera() -> Camera3D:
	if camera_rig != null and is_instance_valid(camera_rig):
		if camera_rig is Camera3D:
			return camera_rig as Camera3D
		var child_cam := camera_rig.get_node_or_null(^"Camera3D") as Camera3D
		if child_cam != null:
			return child_cam
	var viewport := get_viewport()
	return viewport.get_camera_3d() if viewport != null else null


func _resolve_zoom_scale() -> float:
	var raw_zoom: float = 1.0
	var resolved := false
	if camera_rig != null and is_instance_valid(camera_rig):
		var rig_zoom: Variant = camera_rig.get("zoom")
		if rig_zoom is float or rig_zoom is int:
			var numeric_zoom := float(rig_zoom)
			if is_finite(numeric_zoom) and numeric_zoom > 0.0:
				raw_zoom = numeric_zoom
				resolved = true
	if not resolved:
		var cam := _resolve_camera()
		if (
			cam != null
			and is_instance_valid(cam)
			and cam.projection == Camera3D.PROJECTION_ORTHOGONAL
			and cam.size > 0.0
		):
			raw_zoom = IsoMetrics.ORTHO_WIDTH / cam.size
	return clampf(raw_zoom, MIN_ZOOM_SCALE, MAX_ZOOM_SCALE)


func _bind_fighters() -> void:
	if fighters == null or not is_instance_valid(fighters) or _bound_fighters == fighters:
		return
	_bound_fighters = fighters
	if not _bound_fighters.child_entered_tree.is_connected(_on_fighter_child_entered):
		_bound_fighters.child_entered_tree.connect(_on_fighter_child_entered)
	for child: Node in _bound_fighters.get_children():
		_watch_character(child)


func _unbind_fighters() -> void:
	if _bound_fighters != null and is_instance_valid(_bound_fighters):
		if _bound_fighters.child_entered_tree.is_connected(_on_fighter_child_entered):
			_bound_fighters.child_entered_tree.disconnect(_on_fighter_child_entered)
	_bound_fighters = null
	for character: Character in _watched.keys():
		_unwatch_character(character)
	_watched.clear()
	_last_hp.clear()
	_pending_statuses.clear()
	_stack.clear()


func _on_fighter_child_entered(node: Node) -> void:
	_watch_character(node)


func _watch_character(node: Node) -> void:
	var character := node as Character
	if character == null or character.is_queued_for_deletion():
		return
	if _watched.has(character):
		return
	_watched[character] = true
	if character.data != null:
		_last_hp[character] = character.data.hp
	var hp_cb := _on_character_hp_changed.bind(character)
	if not character.hp_changed.is_connected(hp_cb):
		character.hp_changed.connect(hp_cb)
	var impact_cb := _on_ability_impact_presented.bind(character)
	if not character.ability_impact_presented.is_connected(impact_cb):
		character.ability_impact_presented.connect(impact_cb)
	var status_cb := _on_character_status_applied.bind(character)
	if not character.status_applied.is_connected(status_cb):
		character.status_applied.connect(status_cb)
	var exit_cb := _on_character_exiting.bind(character)
	if not character.tree_exiting.is_connected(exit_cb):
		character.tree_exiting.connect(exit_cb)


func _unwatch_character(character: Character) -> void:
	if is_instance_valid(character):
		var hp_cb := _on_character_hp_changed.bind(character)
		if character.hp_changed.is_connected(hp_cb):
			character.hp_changed.disconnect(hp_cb)
		var impact_cb := _on_ability_impact_presented.bind(character)
		if character.ability_impact_presented.is_connected(impact_cb):
			character.ability_impact_presented.disconnect(impact_cb)
		var status_cb := _on_character_status_applied.bind(character)
		if character.status_applied.is_connected(status_cb):
			character.status_applied.disconnect(status_cb)
		var exit_cb := _on_character_exiting.bind(character)
		if character.tree_exiting.is_connected(exit_cb):
			character.tree_exiting.disconnect(exit_cb)
	_last_hp.erase(character)
	_pending_statuses.erase(character)
	_stack.erase(character)
	_watched.erase(character)


func _on_character_hp_changed(current_hp: int, _max_hp: int, character: Character) -> void:
	if not is_instance_valid(character) or character.is_queued_for_deletion():
		return
	if not _last_hp.has(character):
		_last_hp[character] = current_hp
		return
	var prev_hp: int = int(_last_hp[character])
	_last_hp[character] = current_hp
	if character.ability_impact_hp_before < 0:
		var lethal := prev_hp > 0 and current_hp <= 0
		_play_hp_delta(character, current_hp - prev_hp, lethal, false)
		if lethal and GameManager.is_state(GameManager.State.COMBAT):
			_shake_on_strike(true)


func _on_ability_impact_presented(hp_delta: int, lethal: bool, character: Character) -> void:
	_play_hp_delta(character, hp_delta, lethal, true)
	if hp_delta < 0 and GameManager.is_state(GameManager.State.COMBAT):
		_shake_on_strike(lethal)
	_flush_statuses(character)


func _on_character_status_applied(effect: StatusEffectData, character: Character) -> void:
	if not is_instance_valid(character) or character.is_queued_for_deletion():
		return
	# The same test `_on_character_hp_changed` makes: while the animator holds this fighter's
	# HP for an ability's impact, hold the status too, and show both when the hit lands
	if character.ability_impact_hp_before >= 0:
		_pending_statuses.get_or_add(character, []).append(effect)
		return
	spawn_status(character, effect, _next_slot(character))


## Shows the statuses held for `character`, stacked above the number that just went up
func _flush_statuses(character: Character) -> void:
	var held: Array = _pending_statuses.get(character, [])
	_pending_statuses.erase(character)
	for effect: StatusEffectData in held:
		spawn_status(character, effect, _next_slot(character))


## The next free line over `character` this frame. A new frame starts again from the bottom
func _next_slot(character: Character) -> int:
	var frame := Engine.get_process_frames()
	var entry: Vector2i = _stack.get(character, Vector2i(-1, 0))
	var slot := entry.y if entry.x == frame else 0
	_stack[character] = Vector2i(frame, slot + 1)
	return slot


func _play_hp_delta(character: Character, delta: int, lethal: bool, from_ability: bool) -> void:
	if delta != 0:
		# The number takes the bottom line, so statuses that land with it stack above
		_next_slot(character)
		play_hit(character, absi(delta), delta > 0, lethal)
		hit_shown.emit(character, absi(delta), delta > 0, lethal, from_ability)


func _on_character_exiting(character: Character) -> void:
	_unwatch_character(character)


func _on_state_changed(new_state: int) -> void:
	if new_state != GameManager.State.COMBAT:
		_clear_strike_shake()
	if new_state != GameManager.State.COMBAT and new_state != GameManager.State.PAUSE:
		_reset_hitstop()
		_restore_all_flashes()
		clear_floating_labels()
		_pending_statuses.clear()
		_stack.clear()


func _reset_hitstop() -> void:
	_hitstop_gen += 1
	Engine.time_scale = 1.0


func _collect_visuals(node: Node, out: Array[Node]) -> void:
	if node is GeometryInstance3D or node is Sprite2D:
		out.append(node)
	for child: Node in node.get_children():
		_collect_visuals(child, out)


func _flash_shader_material(node: Node) -> ShaderMaterial:
	var mat: ShaderMaterial
	if node is Sprite2D:
		mat = node.material as ShaderMaterial
	elif node is GeometryInstance3D:
		mat = node.material_override as ShaderMaterial
	if mat == null and node is MeshInstance3D:
		var mesh_inst := node as MeshInstance3D
		if mesh_inst.get_surface_override_material_count() > 0:
			mat = mesh_inst.get_surface_override_material(0) as ShaderMaterial
	if mat != null and _shader_has_uniform(mat.shader, &"hit_flash"):
		return mat
	return null


func _shader_has_uniform(shader: Shader, uniform_name: StringName) -> bool:
	if shader == null:
		return false
	for info: Dictionary in shader.get_shader_uniform_list():
		if String(info.get("name", "")) == String(uniform_name):
			return true
	return false


func _flash_shader(mat: ShaderMaterial, color: Color, duration: float) -> void:
	var has_color := _shader_has_uniform(mat.shader, &"flash_color")
	if not _flash_records.has(mat):
		var base_flash_val: Variant = mat.get_shader_parameter(&"hit_flash")
		var base_flash: float = float(base_flash_val) if base_flash_val != null else 0.0
		var base_col_val: Variant = mat.get_shader_parameter(&"flash_color") if has_color else null
		var base_color: Color = base_col_val as Color if base_col_val is Color else Color.WHITE
		_flash_records[mat] = {
			"kind": &"shader",
			"gen": 0,
			"base_flash": base_flash,
			"base_color": base_color,
			"has_flash_color": has_color,
		}
	_flash_gen += 1
	var gen := _flash_gen
	var rec: Dictionary = _flash_records[mat]
	rec["gen"] = gen
	mat.set_shader_parameter(&"hit_flash", 1.0)
	if has_color:
		mat.set_shader_parameter(&"flash_color", color)

	if is_inside_tree() and duration > 0.0:
		await get_tree().create_timer(duration, true, false, true).timeout
	if not is_instance_valid(mat) or not _flash_records.has(mat):
		return
	var current_rec: Dictionary = _flash_records[mat]
	if int(current_rec["gen"]) != gen:
		return
	mat.set_shader_parameter(&"hit_flash", current_rec["base_flash"])
	if bool(current_rec["has_flash_color"]):
		mat.set_shader_parameter(&"flash_color", current_rec["base_color"])
	_flash_records.erase(mat)


func _flash_sprite(sprite: SpriteBase3D, color: Color, duration: float) -> void:
	if not _flash_records.has(sprite):
		_flash_records[sprite] = {
			"kind": &"sprite",
			"gen": 0,
			"base_modulate": sprite.modulate,
		}
	_flash_gen += 1
	var gen := _flash_gen
	var rec: Dictionary = _flash_records[sprite]
	rec["gen"] = gen
	var base: Color = rec["base_modulate"]
	sprite.modulate = Color(color.r * 3.0, color.g * 3.0, color.b * 3.0, base.a)

	if is_inside_tree() and duration > 0.0:
		await get_tree().create_timer(duration, true, false, true).timeout
	if not is_instance_valid(sprite) or not _flash_records.has(sprite):
		return
	var current_rec: Dictionary = _flash_records[sprite]
	if int(current_rec["gen"]) != gen:
		return
	sprite.modulate = current_rec["base_modulate"]
	_flash_records.erase(sprite)


func _restore_all_flashes() -> void:
	_flash_gen += 1
	for key: Variant in _flash_records.keys():
		if not is_instance_valid(key):
			continue
		var rec: Dictionary = _flash_records[key]
		if rec["kind"] == &"shader":
			var mat := key as ShaderMaterial
			mat.set_shader_parameter(&"hit_flash", rec["base_flash"])
			if bool(rec["has_flash_color"]):
				mat.set_shader_parameter(&"flash_color", rec["base_color"])
		elif rec["kind"] == &"sprite":
			(key as SpriteBase3D).modulate = rec["base_modulate"]
	_flash_records.clear()


func _on_turn_skipped(actor: Node) -> void:
	if actor is Node3D and is_instance_valid(actor):
		spawn_text((actor as Node3D).global_position, "Stunned", UiDesign.ACCENT)
