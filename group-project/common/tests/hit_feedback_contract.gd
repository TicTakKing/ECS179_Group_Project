## Checks the Hit and Damage Feedback contract (board item #26):
## 1) `billboard_sprite.gdshader` compiles and exposes `hit_flash` and `flash_color`.
## 2) `combat.tscn` wires `HitFeedback` to the combat root and `CameraRig`.
## 3) `Character.setup()` initial `hp_changed` does NOT spawn a label or trigger hitstop.
## 4) Damage spawns a `UiDesign.DANGER` floating `Label`, flashes mounted visuals
##    (`Billboard` shader `hit_flash` and `SpriteBase3D` `modulate`), triggers
##    `Engine.time_scale < 1.0`, and cleanly restores `Engine.time_scale == 1.0`
##    (including across overlapping hits and `_exit_tree()`).
## 5) Healing spawns a `+N` `UiDesign.GOOD` floating `Label` without leaving hitstop stuck.
## 6) Floating numbers project `world_pos + Vector3(0, 1, 0)` through `IsoMetrics.camera_to_screen()`.
## 7) Zero `theme_override_*` properties are set anywhere.
##
## Run from the project root:
##     godot --headless --path . common/tests/hit_feedback_contract.tscn
extends Node

const COMBAT_SCENE := preload("res://combat/combat.tscn")
const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const SHADER_PATH := "res://common/shaders/billboard_sprite.gdshader"
const FEEDBACK_SCRIPT_PATH := "res://combat/hit_feedback.gd"
const FIGHTER_STATS := preload("res://entities/stats/fighter.tres")

var _failures: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_check_shader_uniforms()
	_check_no_theme_overrides_in_script()
	_check_combat_scene_wiring()
	await _check_spawn_vs_damage_and_heal()
	await _check_billboard_flash_and_projection()
	await _check_mounted_sprite_flash()
	await _check_hitstop_overlap_and_exit_cleanup()
	await _check_state_change_cleanup_and_reentry()
	_check_missing_camera_fallback()
	_finish()


func _finish() -> void:
	Engine.time_scale = 1.0
	if _failures == 0:
		print("hit feedback contract: all checks passed")
	else:
		printerr("hit feedback contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _check_shader_uniforms() -> void:
	print("-- billboard_sprite.gdshader hit_flash uniforms")
	var shader := load(SHADER_PATH) as Shader
	_expect(shader != null, "billboard_sprite.gdshader loads as Shader")
	if shader == null:
		return
	var uniform_names: Array[String] = []
	for info: Dictionary in shader.get_shader_uniform_list():
		uniform_names.append(String(info.get("name", "")))
	_expect(uniform_names.has("hit_flash"), "shader exposes hit_flash uniform")
	_expect(uniform_names.has("flash_color"), "shader exposes flash_color uniform")

	var mat := ShaderMaterial.new()
	mat.shader = shader
	_expect(
		mat.get_shader_parameter(&"hit_flash") == null or is_equal_approx(float(mat.get_shader_parameter(&"hit_flash")), 0.0),
		"hit_flash defaults to 0.0"
	)


func _check_no_theme_overrides_in_script() -> void:
	print("-- zero theme_override_* usage")
	var src := FileAccess.get_file_as_string(FEEDBACK_SCRIPT_PATH)
	_expect(src != "", "hit_feedback.gd is readable")
	_expect(
		not src.contains("add_theme_") and not src.contains("theme_override_"),
		"hit_feedback.gd contains zero add_theme_* or theme_override_* calls"
	)


func _check_combat_scene_wiring() -> void:
	print("-- combat.tscn HitFeedback wiring")
	var combat := COMBAT_SCENE.instantiate()
	_expect(combat != null, "combat.tscn instantiates cleanly")
	if combat == null:
		return
	var feedback := combat.get_node_or_null(^"HitFeedback") as HitFeedback
	_expect(feedback != null, "combat.tscn has a HitFeedback node")
	if feedback != null:
		_expect(feedback.fighters == combat, "HitFeedback.fighters points to Combat root")
		_expect(
			feedback.camera_rig == combat.get_node_or_null(^"CameraRig"),
			"HitFeedback.camera_rig points to CameraRig"
		)
	combat.free()


func _check_spawn_vs_damage_and_heal() -> void:
	print("-- Character spawn suppression, damage feedback, and healing feedback")
	var rig := CameraRig.new()
	var cam := Camera3D.new()
	cam.name = &"Camera3D"
	rig.add_child(cam)
	add_child(rig)
	cam.make_current()

	var fighters_root := Node3D.new()
	add_child(fighters_root)

	var feedback := HitFeedback.new()
	feedback.fighters = fighters_root
	feedback.camera_rig = rig
	feedback.flash_sec = 0.08
	feedback.hitstop_sec = 0.06
	feedback.float_sec = 0.20
	add_child(feedback)
	await get_tree().process_frame

	var hero := CHARACTER_SCENE.instantiate() as Character
	fighters_root.add_child(hero)
	var data := PartyMemberData.new(&"hero", "Hero", FIGHTER_STATS)
	hero.setup(data, Vector2i(2, 2), true)

	_expect(
		feedback.floating_labels().is_empty(),
		"Character.setup() initial hp_changed spawns no floating number"
	)
	_expect(
		is_equal_approx(Engine.time_scale, 1.0),
		"Character.setup() initial hp_changed does not trigger hitstop"
	)

	var dealt := hero.take_hit(8)
	_expect(dealt > 0, "take_hit(8) deals %d damage" % dealt)
	_expect(
		Engine.time_scale < 1.0,
		"damage triggers hitstop (Engine.time_scale = %.3f < 1.0)" % Engine.time_scale
	)

	var labels := feedback.floating_labels()
	_expect(labels.size() == 1, "damage spawns 1 floating Label")
	if labels.size() == 1:
		var dmg_label := labels[0]
		_expect(
			dmg_label.text == "-%d" % dealt,
			"damage label shows '-%d' (got '%s')" % [dealt, dmg_label.text]
		)
		_expect(
			_rgb_approx(dmg_label.self_modulate, UiDesign.DANGER),
			"damage label uses UiDesign.DANGER"
		)
		_expect(
			_has_no_label_overrides(dmg_label),
			"damage label has zero theme overrides"
		)

	await get_tree().create_timer(0.14, true, false, true).timeout
	_expect(
		is_equal_approx(Engine.time_scale, 1.0),
		"Engine.time_scale restores to 1.0 after hitstop"
	)

	# Heal check: no hitstop stuck, GOOD color, +N text.
	feedback.clear_floating_labels()
	var before_hp := hero.data.hp
	hero.heal(5)
	var healed := hero.data.hp - before_hp
	_expect(healed > 0, "heal(5) restores %d HP" % healed)
	_expect(
		is_equal_approx(Engine.time_scale, 1.0),
		"healing does not trigger hitstop"
	)
	var heal_labels := feedback.floating_labels()
	_expect(heal_labels.size() == 1, "healing spawns 1 floating Label")
	if heal_labels.size() == 1:
		var heal_label := heal_labels[0]
		_expect(
			heal_label.text == "+%d" % healed,
			"heal label shows '+%d' (got '%s')" % [healed, heal_label.text]
		)
		_expect(
			_rgb_approx(heal_label.self_modulate, UiDesign.GOOD),
			"heal label uses UiDesign.GOOD"
		)
		_expect(
			_has_no_label_overrides(heal_label),
			"heal label has zero theme overrides"
		)

	# Wait past float_sec and confirm labels queue_free cleanly.
	await get_tree().create_timer(0.26, true, false, true).timeout
	await get_tree().process_frame
	_expect(
		feedback.floating_labels().is_empty(),
		"floating labels are freed after animation finishes"
	)

	feedback.queue_free()
	fighters_root.queue_free()
	rig.queue_free()
	await get_tree().process_frame


func _check_billboard_flash_and_projection() -> void:
	print("-- Billboard hit_flash shader and IsoMetrics.camera_to_screen projection")
	var rig := CameraRig.new()
	var cam := Camera3D.new()
	cam.name = &"Camera3D"
	rig.add_child(cam)
	add_child(rig)
	rig.focus_on_cell(Vector2i(5, 5))
	cam.make_current()

	var billboard := Billboard.new()
	billboard.cell = Vector2i(7, 2)  # Well off screen midline so stretch offset is non-trivial.
	add_child(billboard)

	var feedback := HitFeedback.new()
	feedback.camera_rig = rig
	feedback.hitstop_enabled = false
	feedback.flash_sec = 0.08
	feedback.float_sec = 0.25
	add_child(feedback)
	await get_tree().process_frame

	var mat := billboard.material_override as ShaderMaterial
	_expect(mat != null, "Billboard has ShaderMaterial material_override")
	feedback.play_hit(billboard, 12, false)

	if mat != null:
		var flash_val := float(mat.get_shader_parameter(&"hit_flash"))
		_expect(
			is_equal_approx(flash_val, 1.0),
			"Billboard shader hit_flash rises to 1.0 on hit (got %.2f)" % flash_val
		)

	var viewport_size := get_viewport().get_visible_rect().size
	var raw_projected := cam.unproject_position(billboard.global_position + Vector3(0.0, 1.0, 0.0))
	var expected_screen := IsoMetrics.camera_to_screen(raw_projected, viewport_size)
	var labels := feedback.floating_labels()
	_expect(labels.size() == 1, "play_hit on Billboard spawns floating Label")
	if labels.size() == 1:
		var label_center := labels[0].position + labels[0].size * 0.5
		_expect(
			label_center.distance_to(expected_screen) < 1.5,
			"floating number lands at IsoMetrics.camera_to_screen() %v (got %v)"
			% [expected_screen, label_center]
		)
		_expect(
			absf(raw_projected.y - expected_screen.y) > 5.0,
			"probe is off midline so unstretched vs stretched Y genuinely differ (%.1f vs %.1f)"
			% [raw_projected.y, expected_screen.y]
		)

	await get_tree().create_timer(0.12, true, false, true).timeout
	if mat != null:
		var restored_val := float(mat.get_shader_parameter(&"hit_flash"))
		_expect(
			is_equal_approx(restored_val, 0.0),
			"Billboard shader hit_flash restores to 0.0 after flash (got %.2f)" % restored_val
		)

	feedback.queue_free()
	billboard.queue_free()
	rig.queue_free()
	await get_tree().process_frame


func _check_mounted_sprite_flash() -> void:
	print("-- mounted SpriteBase3D modulate flash and restore")
	var fighters_root := Node3D.new()
	add_child(fighters_root)

	var feedback := HitFeedback.new()
	feedback.fighters = fighters_root
	feedback.hitstop_enabled = false
	feedback.flash_sec = 0.08
	feedback.float_sec = 0.20
	add_child(feedback)
	await get_tree().process_frame

	var hero := CHARACTER_SCENE.instantiate() as Character
	fighters_root.add_child(hero)
	var sprite := AnimatedSprite3D.new()
	hero.add_child(sprite)
	hero.setup(PartyMemberData.new(&"hero", "Hero", FIGHTER_STATS), Vector2i(1, 1), true)

	var base_modulate: Color = sprite.modulate
	var dealt := hero.take_hit(6)
	_expect(dealt > 0, "mounted-sprite take_hit(6) deals %d damage" % dealt)
	_expect(
		not sprite.modulate.is_equal_approx(base_modulate),
		"damage flashes mounted SpriteBase3D child modulate"
	)

	await get_tree().create_timer(0.14, true, false, true).timeout
	_expect(
		sprite.modulate.is_equal_approx(base_modulate),
		"mounted SpriteBase3D modulate restores cleanly after flash"
	)

	feedback.queue_free()
	fighters_root.queue_free()
	await get_tree().process_frame


func _check_hitstop_overlap_and_exit_cleanup() -> void:
	print("-- overlapping hitstop generation counter and _exit_tree() reset")
	var feedback := HitFeedback.new()
	feedback.hitstop_sec = 0.08
	add_child(feedback)
	await get_tree().process_frame

	feedback.trigger_hitstop(0.10)
	await get_tree().create_timer(0.04, true, false, true).timeout
	feedback.trigger_hitstop(0.16)
	# First timer expires at ~0.10s; at ~0.13s the second hitstop (~0.20s) must STILL be active.
	await get_tree().create_timer(0.09, true, false, true).timeout
	_expect(
		Engine.time_scale < 1.0,
		"overlapping hitstop does not restore early on first timer (time_scale = %.3f)" % Engine.time_scale
	)
	await get_tree().create_timer(0.12, true, false, true).timeout
	_expect(
		is_equal_approx(Engine.time_scale, 1.0),
		"overlapping hitstop restores to 1.0 after latest timer"
	)

	# Leaving tree mid-hitstop must immediately reset Engine.time_scale = 1.0.
	feedback.trigger_hitstop(0.50)
	_expect(Engine.time_scale < 1.0, "long hitstop engages before tree exit")
	remove_child(feedback)
	_expect(
		is_equal_approx(Engine.time_scale, 1.0),
		"_exit_tree() resets Engine.time_scale to 1.0 immediately"
	)
	feedback.free()


func _check_state_change_cleanup_and_reentry() -> void:
	print("-- state_changed mid-feedback cleanup, monotonic flash gen, and tree re-entry")
	var fighters_root := Node3D.new()
	add_child(fighters_root)

	var billboard := Billboard.new()
	add_child(billboard)

	var feedback := HitFeedback.new()
	feedback.fighters = fighters_root
	feedback.hitstop_sec = 0.50
	feedback.flash_sec = 0.08
	feedback.float_sec = 0.50
	add_child(feedback)
	await get_tree().process_frame

	var mat := billboard.material_override as ShaderMaterial
	feedback.play_hit(billboard, 9, false)
	_expect(Engine.time_scale < 1.0, "mid-combat hit engages hitstop before state change")
	_expect(
		mat != null and is_equal_approx(float(mat.get_shader_parameter(&"hit_flash")), 1.0),
		"mid-combat hit sets Billboard hit_flash to 1.0"
	)
	_expect(feedback.floating_labels().size() == 1, "mid-combat hit spawns floating Label")

	# Leaving COMBAT mid-hitstop / mid-flash / mid-float must clean up everything at once.
	EventBus.state_changed.emit(GameManager.State.EXPLORATION)
	_expect(
		is_equal_approx(Engine.time_scale, 1.0),
		"EventBus.state_changed leaving COMBAT resets Engine.time_scale to 1.0"
	)
	_expect(
		mat != null and is_equal_approx(float(mat.get_shader_parameter(&"hit_flash")), 0.0),
		"EventBus.state_changed leaving COMBAT restores Billboard hit_flash to 0.0"
	)
	_expect(
		feedback.floating_labels().is_empty(),
		"EventBus.state_changed leaving COMBAT clears floating labels"
	)

	# Monotonic _flash_gen: immediately re-flashing for 0.18s after _restore_all_flashes()
	# must NOT be cleared early when the earlier 0.08s timer expires.
	feedback.flash_sec = 0.18
	feedback.flash_node(billboard)
	await get_tree().create_timer(0.10, true, false, true).timeout
	_expect(
		mat != null and is_equal_approx(float(mat.get_shader_parameter(&"hit_flash")), 1.0),
		"earlier flash timer does not clear newer flash after _restore_all_flashes()"
	)
	await get_tree().create_timer(0.12, true, false, true).timeout
	_expect(
		mat != null and is_equal_approx(float(mat.get_shader_parameter(&"hit_flash")), 0.0),
		"newer flash restores to 0.0 after its own duration"
	)

	# Character removed from fighters has signals disconnected immediately; re-entering
	# HitFeedback into the tree rebinds state_changed and fighters cleanly.
	var hero := CHARACTER_SCENE.instantiate() as Character
	fighters_root.add_child(hero)
	hero.setup(PartyMemberData.new(&"hero", "Hero", FIGHTER_STATS), Vector2i(1, 1), true)
	fighters_root.remove_child(hero)
	feedback.hitstop_sec = 0.25
	hero.apply_damage(3)
	_expect(
		is_equal_approx(Engine.time_scale, 1.0) and feedback.floating_labels().is_empty(),
		"removed Character no longer triggers HitFeedback on hp_changed"
	)
	fighters_root.add_child(hero)

	remove_child(feedback)
	add_child(feedback)
	hero.apply_damage(2)
	_expect(
		Engine.time_scale < 1.0 and feedback.floating_labels().size() == 1,
		"re-attached HitFeedback rebinds fighters and triggers on damage"
	)
	EventBus.state_changed.emit(GameManager.State.EXPLORATION)
	_expect(
		is_equal_approx(Engine.time_scale, 1.0) and feedback.floating_labels().is_empty(),
		"re-attached HitFeedback reconnects EventBus.state_changed"
	)

	feedback.queue_free()
	billboard.queue_free()
	fighters_root.queue_free()
	await get_tree().process_frame


func _check_missing_camera_fallback() -> void:
	print("-- missing camera fallback")
	var feedback := HitFeedback.new()
	feedback.hitstop_enabled = false
	add_child(feedback)
	var label := feedback.spawn_text(Vector3(1.0, 0.0, 1.0), "MISS", UiDesign.ACCENT)
	_expect(label != null, "spawn_text with no Camera3D returns a Label cleanly")
	if label != null:
		var viewport_size := get_viewport().get_visible_rect().size
		var center := label.position + label.size * 0.5
		_expect(
			center.distance_to(viewport_size * 0.5) < 1.5,
			"missing camera falls back to viewport center"
		)
	feedback.queue_free()


func _rgb_approx(a: Color, b: Color) -> bool:
	return is_equal_approx(a.r, b.r) and is_equal_approx(a.g, b.g) and is_equal_approx(a.b, b.b)


func _has_no_label_overrides(label: Label) -> bool:
	return (
		not label.has_theme_color_override(&"font_color")
		and not label.has_theme_font_override(&"font")
		and not label.has_theme_font_size_override(&"font_size")
		and not label.has_theme_stylebox_override(&"normal")
	)
