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
## 7) Floating number `scale`, `pivot_offset`, and float distance scale with `CameraRig.zoom`
##    (and fall back to orthogonal `Camera3D.size` when `camera_rig` is a bare `Camera3D`).
## 8) Zero `theme_override_*` properties are set anywhere.
## 9) A status that lands floats its name over the fighter in its own colour, in the theme's
##    outlined look; mid-ability it waits for the hit, shows once even when no HP moved, stacks
##    above the number it lands with, and is dropped when combat ends.
##
## Run from the project root:
##     godot --headless --path . common/tests/hit_feedback_contract.tscn
extends Node

const COMBAT_SCENE := preload("res://combat/combat.tscn")
const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const SHADER_PATH := "res://common/shaders/billboard_sprite.gdshader"
const FEEDBACK_SCRIPT_PATH := "res://combat/hit_feedback.gd"
const FIGHTER_STATS := preload("res://entities/stats/fighter.tres")
const HERO_VISUAL := preload("res://entities/visuals/hero_visuals.tscn")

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
	await _check_zoom_scaling_and_fallback()
	_check_missing_camera_fallback()
	await _check_in_place_combat_camera_rig()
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
	data.visual = HERO_VISUAL
	hero.setup(data, Vector2i(2, 2), true)

	_expect(
		feedback.floating_labels().is_empty(),
		"Character.setup() initial hp_changed spawns no floating number"
	)
	_expect(
		is_equal_approx(Engine.time_scale, 1.0),
		"Character.setup() initial hp_changed does not trigger hitstop"
	)

	# The mounted visual's canvas sprite flashes through the hit_flash uniform
	var sprite_mat := hero.visuals.sprite.artwork.material as ShaderMaterial
	# Unset until the first flash, which HitFeedback reads as 0.0 too
	var base_value: Variant = sprite_mat.get_shader_parameter(&"hit_flash")
	var base_flash: float = float(base_value) if base_value != null else 0.0
	var dealt := hero.take_hit(8)
	_expect(dealt > 0, "take_hit(8) deals %d damage" % dealt)
	_expect(
		Engine.time_scale < 1.0,
		"damage triggers hitstop (Engine.time_scale = %.3f < 1.0)" % Engine.time_scale
	)
	_expect(
		is_equal_approx(sprite_mat.get_shader_parameter(&"hit_flash"), 1.0),
		"damage flashes the Character's IsoSprite3D (hit_flash 1.0)"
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
	_expect(
		is_equal_approx(sprite_mat.get_shader_parameter(&"hit_flash"), base_flash),
		"the Character's IsoSprite3D hit_flash restores cleanly after flash"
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

	# A stunned fighter's skipped turn says so over its head, in the accent color
	feedback.clear_floating_labels()
	EventBus.turn_skipped.emit(hero)
	var stunned_labels := feedback.floating_labels()
	_expect(stunned_labels.size() == 1 and stunned_labels[0].text == "Stunned",
		"a skipped turn spawns a floating 'Stunned'")
	if stunned_labels.size() == 1:
		_expect(_rgb_approx(stunned_labels[0].self_modulate, UiDesign.ACCENT), "and it uses UiDesign.ACCENT")
	_expect(is_equal_approx(Engine.time_scale, 1.0), "and a skipped turn triggers no hitstop")
	feedback.clear_floating_labels()

	# A status that lands floats its name over the fighter, in its own colour
	var slow: StatusEffectData = preload("res://combat/status_effects/slow.tres")
	hero.apply_status(slow)
	var status_labels := feedback.floating_labels()
	_expect(status_labels.size() == 1 and status_labels[0].text == slow.shown_name(),
		"applying a status floats its name")
	if status_labels.size() == 1:
		_expect(_rgb_approx(status_labels[0].self_modulate, slow.popup_color()), "and it uses the status's colour")
		_expect(status_labels[0].theme_type_variation == HitFeedback.STATUS_VARIATION,
			"and it takes the theme's outlined look, set as a variation")
		_expect(_has_no_label_overrides(status_labels[0]), "and has zero per-control overrides")
	_expect(is_equal_approx(Engine.time_scale, 1.0), "and a status triggers no hitstop")
	feedback.clear_floating_labels()

	# Mid-ability it waits for the hit like a number does, and shows even when no HP moved
	hero.ability_impact_hp_before = hero.data.hp
	hero.apply_status(slow)
	_expect(feedback.floating_labels().is_empty(), "a status landing mid-ability waits for the hit")
	hero.ability_impact_hp_before = -1
	hero.ability_impact_presented.emit(0, false)
	_expect(feedback.floating_labels().size() == 1, "and shows once the impact is presented, though no HP moved")
	hero.ability_impact_presented.emit(0, false)
	_expect(feedback.floating_labels().size() == 1, "and only once")
	feedback.clear_floating_labels()

	# Landing with a number, it stacks above it rather than on top of it
	hero.ability_impact_hp_before = hero.data.hp
	hero.apply_status(slow)
	hero.ability_impact_hp_before = -1
	hero.ability_impact_presented.emit(3, false)
	var stacked := feedback.floating_labels()
	_expect(stacked.size() == 2, "a status landing with a heal shows beside its number (%d labels)" % stacked.size())
	if stacked.size() == 2:
		var number := stacked[0] if stacked[0].text.begins_with("+") else stacked[1]
		var name_label := stacked[1] if number == stacked[0] else stacked[0]
		_expect(number.text == "+3" and name_label.text == slow.shown_name(), "one is the number and one is the name")
		_expect(name_label.position.y < number.position.y, "and the name sits above the number")
	feedback.clear_floating_labels()

	# A status still held when combat ends is dropped, not shown in the next fight
	hero.ability_impact_hp_before = hero.data.hp
	hero.apply_status(slow)
	hero.ability_impact_hp_before = -1
	EventBus.state_changed.emit(GameManager.State.EXPLORATION)
	hero.ability_impact_presented.emit(0, false)
	_expect(feedback.floating_labels().is_empty(), "a held status is dropped when combat ends")
	feedback.clear_floating_labels()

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


func _check_zoom_scaling_and_fallback() -> void:
	print("-- zoom scaling with CameraRig.zoom and bare Camera3D fallback")
	var rig := CameraRig.new()
	var cam := Camera3D.new()
	cam.name = &"Camera3D"
	rig.add_child(cam)
	add_child(rig)
	rig.focus_on_cell(Vector2i(5, 5))
	cam.make_current()

	var feedback := HitFeedback.new()
	feedback.camera_rig = rig
	feedback.hitstop_enabled = false
	feedback.float_sec = 0.40
	add_child(feedback)
	await get_tree().process_frame

	var probe_world := IsoMetrics.cell_to_world(Vector2i(7, 3))
	var viewport_size := get_viewport().get_visible_rect().size
	var zoom_cases: Array[Dictionary] = [
		{"zoom": 1.0, "expected_scale": 1.0},
		{"zoom": 2.0, "expected_scale": 2.0},
		{"zoom": 0.5, "expected_scale": 0.5},
		{"zoom": 0.25, "expected_scale": HitFeedback.MIN_ZOOM_SCALE},
	]
	var start_ys: Dictionary = {}
	var tracked_labels: Dictionary = {}

	for entry: Dictionary in zoom_cases:
		var z: float = float(entry["zoom"])
		var expected_scale: float = float(entry["expected_scale"])
		rig.zoom = z
		await get_tree().process_frame

		var raw_projected := cam.unproject_position(probe_world + feedback.world_offset)
		var expected_screen := IsoMetrics.camera_to_screen(raw_projected, viewport_size)
		var resolved_screen := feedback.project_to_screen(probe_world)
		_expect(
			resolved_screen.distance_to(expected_screen) < 1.0,
			"project_to_screen matches IsoMetrics.camera_to_screen at zoom %.2f" % z
		)

		var label := feedback.spawn_text(probe_world, "-10", UiDesign.DANGER)
		_expect(label != null, "spawn_text returns Label at zoom %.2f" % z)
		if label != null:
			_expect(
				label.scale.is_equal_approx(Vector2.ONE * expected_scale),
				"label.scale equals %.2f at CameraRig.zoom %.2f (got %v)" % [expected_scale, z, label.scale]
			)
			_expect(
				label.pivot_offset.is_equal_approx(label.size * 0.5),
				"label.pivot_offset centers on text_size * 0.5 at zoom %.2f" % z
			)
			var visual_center := label.get_transform() * (label.size * 0.5)
			_expect(
				visual_center.distance_to(expected_screen) < 1.5,
				"scaled label remains centered on screen_pos at zoom %.2f" % z
			)
			_expect(
				_has_no_label_overrides(label),
				"zoomed label has zero theme overrides at zoom %.2f" % z
			)
			if is_equal_approx(z, 1.0) or is_equal_approx(z, 2.0) or is_equal_approx(z, 0.5):
				start_ys[z] = label.position.y
				tracked_labels[z] = label

	# Confirm float_distance_px scales with zoom during the tween.
	await get_tree().create_timer(0.14, true, false, true).timeout
	var l1 := tracked_labels.get(1.0) as Label
	var l2 := tracked_labels.get(2.0) as Label
	var l05 := tracked_labels.get(0.5) as Label
	if is_instance_valid(l1) and is_instance_valid(l2) and is_instance_valid(l05):
		var dy1: float = float(start_ys[1.0]) - l1.position.y
		var dy2: float = float(start_ys[2.0]) - l2.position.y
		var dy05: float = float(start_ys[0.5]) - l05.position.y
		_expect(
			dy2 > dy1 and dy1 > dy05 and dy05 > 0.0,
			"float distance scales with zoom (dy2=%.2f > dy1=%.2f > dy0.5=%.2f)" % [dy2, dy1, dy05]
		)
	else:
		_fail("tracked zoom labels remained alive mid-float to check float distance")

	# Bare Camera3D fallback (no `zoom` property): derive scale from IsoMetrics.ORTHO_WIDTH / cam.size.
	feedback.clear_floating_labels()
	var bare_cam := Camera3D.new()
	bare_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	bare_cam.keep_aspect = Camera3D.KEEP_WIDTH
	bare_cam.size = IsoMetrics.ORTHO_WIDTH / 2.0
	add_child(bare_cam)
	bare_cam.make_current()
	feedback.camera_rig = bare_cam
	await get_tree().process_frame

	var bare_2x := feedback.spawn_text(probe_world, "+7", UiDesign.GOOD)
	_expect(
		bare_2x != null and bare_2x.scale.is_equal_approx(Vector2(2.0, 2.0)),
		"bare orthogonal Camera3D at half ORTHO_WIDTH scales label to 2.0x"
	)
	_expect(
		bare_2x != null and _has_no_label_overrides(bare_2x),
		"bare Camera3D 2.0x label has zero theme overrides"
	)

	bare_cam.size = IsoMetrics.ORTHO_WIDTH / 0.5
	await get_tree().process_frame
	var bare_half := feedback.spawn_text(probe_world, "-4", UiDesign.DANGER)
	_expect(
		bare_half != null and bare_half.scale.is_equal_approx(Vector2(0.5, 0.5)),
		"bare orthogonal Camera3D at double ORTHO_WIDTH scales label to 0.5x"
	)
	_expect(
		bare_half != null and _has_no_label_overrides(bare_half),
		"bare Camera3D 0.5x label has zero theme overrides"
	)

	feedback.queue_free()
	bare_cam.queue_free()
	rig.queue_free()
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


func _check_in_place_combat_camera_rig() -> void:
	print("-- in-place combat switches HitFeedback.camera_rig to World/CameraRig and restores Combat/CameraRig")
	var main_scene := load("res://common/scenes/main.tscn") as PackedScene
	var main := main_scene.instantiate()
	add_child(main)
	await get_tree().process_frame

	var world := main.get_node("World")
	var combat := main.get_node("Combat")
	var world_rig := world.get_node("CameraRig") as CameraRig
	var world_cam := world_rig.get_node("Camera3D") as Camera3D
	var combat_rig := combat.get_node("CameraRig") as CameraRig
	var feedback := combat.get_node("HitFeedback") as HitFeedback
	feedback.hitstop_enabled = false
	feedback.float_sec = 0.25

	var saved_state := GameManager.current_state
	var saved_dungeon: Variant = GameManager.current_dungeon
	GameManager.change_state(GameManager.State.EXPLORATION)
	var dungeon := DungeonData.new()
	for y in range(10):
		for x in range(12):
			dungeon.walkable_cells.append(Vector2i(x, y))
	dungeon.player_spawn = Vector2i(2, 4)
	dungeon.encounter_cells = [Vector2i(8, 6)]
	GameManager.load_dungeon(dungeon)
	await get_tree().process_frame
	await get_tree().process_frame

	_expect(
		feedback.camera_rig == combat_rig,
		"HitFeedback starts wired to Combat/CameraRig before in-place combat"
	)

	combat_rig.bounds = Rect2i()
	combat_rig.focus = Vector3(200.0, 0.0, 200.0)
	var payload := EncounterData.with_cells(
		EncounterData.slime_default().to_dict(),
		[Vector2i(2, 4)] as Array[Vector2i],
		[Vector2i(8, 6)] as Array[Vector2i],
	)
	EventBus.encounter_started.emit(payload)
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if GameManager.is_state(GameManager.State.COMBAT) and combat.current_actor != null:
			break

	_expect(
		GameManager.is_state(GameManager.State.COMBAT) and feedback.camera_rig == world_rig,
		"HitFeedback.camera_rig switches to World/CameraRig during in-place combat"
	)
	world_rig.zoom = 1.5
	await get_tree().process_frame

	var probe_world := IsoMetrics.cell_to_world(Vector2i(3, 4))
	var viewport_size := get_viewport().get_visible_rect().size
	var expected_world := IsoMetrics.camera_to_screen(
		world_cam.unproject_position(probe_world + feedback.world_offset), viewport_size
	)
	var combat_cam := combat_rig.get_node("Camera3D") as Camera3D
	var expected_combat := IsoMetrics.camera_to_screen(
		combat_cam.unproject_position(probe_world + feedback.world_offset), viewport_size
	)
	var label := feedback.spawn_text(probe_world, "-5", UiDesign.DANGER)
	_expect(label != null, "in-place combat spawns floating damage label")
	if label != null:
		var visual_center := label.get_transform() * (label.size * 0.5)
		_expect(
			label.scale.is_equal_approx(Vector2.ONE * 1.5),
			"in-place floating label scales with World/CameraRig zoom 1.5 (got %v)" % label.scale
		)
		_expect(
			visual_center.distance_to(expected_world) < 1.5
			and expected_world.distance_to(expected_combat) > 10.0,
			"in-place floating label projects from World/CameraRig %v, not Combat/CameraRig %v (got %v)"
			% [expected_world, expected_combat, visual_center]
		)

	var striker_target := combat.current_actor as Character
	var original_offset := Vector2(world_cam.h_offset, world_cam.v_offset)
	var arena_offset := Vector2(combat_cam.h_offset, combat_cam.v_offset)
	_expect(striker_target != null, "in-place combat has a target for strike feedback")
	if striker_target != null:
		striker_target.ability_impact_presented.emit(3, false)
		_expect(Vector2(world_cam.h_offset, world_cam.v_offset) == original_offset,
			"healing does not shake the camera")
		striker_target.ability_impact_presented.emit(-3, false)
		var strike_offset := Vector2(world_cam.h_offset, world_cam.v_offset)
		_expect(strike_offset.distance_to(original_offset) > 0.0
			and Vector2(combat_cam.h_offset, combat_cam.v_offset) == arena_offset,
			"a damaging strike shakes the active world camera only")
		striker_target.ability_impact_presented.emit(-3, false)
		_expect(Vector2(world_cam.h_offset, world_cam.v_offset).is_equal_approx(strike_offset),
			"simultaneous impacts do not add camera offsets")
		var target_material := striker_target.visuals.sprite.artwork.material as ShaderMaterial
		_expect(_rgb_approx(target_material.get_shader_parameter(&"flash_color"), Color.WHITE),
			"an ordinary damaging strike keeps its white flash")
		striker_target.ability_impact_presented.emit(-3, true)
		var defeat_offset := Vector2(world_cam.h_offset, world_cam.v_offset)
		_expect(defeat_offset.distance_to(original_offset) > 2.0 * strike_offset.distance_to(original_offset),
			"a killing blow shakes the camera harder than an ordinary strike")
		_expect(_rgb_approx(target_material.get_shader_parameter(&"flash_color"), HitFeedback.DEFEAT_FLASH_COLOR),
			"a killing blow flashes the target red")
		var other_target: Character = combat._enemies[0] if striker_target.is_player_side else combat._party[0]
		other_target.ability_impact_presented.emit(-3, false)
		_expect(Vector2(world_cam.h_offset, world_cam.v_offset).is_equal_approx(defeat_offset),
			"a later target in the same area attack does not weaken the killing shake")
		Engine.time_scale = 0.05
		await get_tree().create_timer(0.24, true, false, true).timeout
		Engine.time_scale = 1.0
		_expect(Vector2(world_cam.h_offset, world_cam.v_offset) == original_offset,
			"strike shake finishes in real time despite hitstop")
		striker_target.ability_impact_presented.emit(-3, false)

	GameManager.request_pause()
	_expect(Vector2(world_cam.h_offset, world_cam.v_offset) == original_offset,
		"pausing clears the strike offset immediately")
	await get_tree().process_frame
	_expect(
		feedback.camera_rig == world_rig,
		"PAUSE keeps HitFeedback.camera_rig on World/CameraRig"
	)
	GameManager.resume_from_pause()
	await get_tree().process_frame
	_expect(
		feedback.camera_rig == world_rig,
		"resuming from PAUSE keeps HitFeedback.camera_rig on World/CameraRig"
	)

	if is_instance_valid(striker_target):
		striker_target.ability_impact_presented.emit(-3, false)
	combat._finish(true)
	_expect(Vector2(world_cam.h_offset, world_cam.v_offset) == original_offset,
		"leaving combat clears the strike offset immediately")
	await get_tree().process_frame
	_expect(
		feedback.camera_rig == combat_rig,
		"exiting in-place combat restores HitFeedback.camera_rig to Combat/CameraRig"
	)

	EventBus.encounter_started.emit(EncounterData.slime_default().to_dict())
	deadline = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if GameManager.is_state(GameManager.State.COMBAT) and combat.current_actor != null and combat.current_actor.is_player_side:
			break
	var arena_target := combat.current_actor as Character
	_expect(arena_target != null and arena_target.is_player_side, "arena combat reaches a player turn")
	if arena_target != null and arena_target.is_player_side:
		arena_target.ability_impact_presented.emit(-3, false)
		_expect(Vector2(combat_cam.h_offset, combat_cam.v_offset).distance_to(arena_offset) > 0.0
			and Vector2(world_cam.h_offset, world_cam.v_offset) == original_offset,
			"a damaging strike shakes the active arena camera only")
		var defeated: Character = combat._enemies[0]
		arena_target.cell = Vector2i.ZERO
		defeated.cell = Vector2i.RIGHT
		defeated.data.hp = 1
		var defeat_material := defeated.visuals.sprite.artwork.material as ShaderMaterial
		var visible_defeat := [0]
		defeated.ability_impact_presented.connect(func(delta: int, lethal: bool) -> void:
			if delta < 0 and lethal and combat.is_visible_in_tree() and defeated.is_visible_in_tree() \
				and _rgb_approx(defeat_material.get_shader_parameter(&"flash_color"), HitFeedback.DEFEAT_FLASH_COLOR):
				visible_defeat[0] = Time.get_ticks_msec()
		)
		var sword: AbilityData = preload("res://combat/abilities/sword.tres")
		_expect(combat.use_ability(sword, defeated), "the arena player can defeat the last enemy with Sword")
		deadline = Time.get_ticks_msec() + 6000
		while GameManager.is_state(GameManager.State.COMBAT) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		_expect(visible_defeat[0] > 0 and Time.get_ticks_msec() - visible_defeat[0] >= 150
			and GameManager.is_state(GameManager.State.EXPLORATION),
			"the final enemy flashes on screen before the arena closes")
	if GameManager.is_state(GameManager.State.COMBAT):
		combat._finish(true)

	GameManager.current_dungeon = saved_dungeon
	if GameManager.can_change_to(GameManager.State.MAIN_MENU):
		GameManager.change_state(GameManager.State.MAIN_MENU)
	if saved_state == GameManager.State.EXPLORATION and GameManager.can_change_to(saved_state):
		GameManager.change_state(saved_state)
	main.queue_free()
	await get_tree().process_frame


func _rgb_approx(a: Color, b: Color) -> bool:
	return is_equal_approx(a.r, b.r) and is_equal_approx(a.g, b.g) and is_equal_approx(a.b, b.b)


func _has_no_label_overrides(label: Label) -> bool:
	return (
		not label.has_theme_color_override(&"font_color")
		and not label.has_theme_font_override(&"font")
		and not label.has_theme_font_size_override(&"font_size")
		and not label.has_theme_stylebox_override(&"normal")
	)
