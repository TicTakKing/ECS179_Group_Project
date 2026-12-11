## Checks the Character Visuals v1 designer & runtime contract (#75):
## 1) Base scene `character_visuals.tscn` has an empty `IsoSprite3D` and zero animation
##    libraries on `AnimationPlayer` so no base art/library overrides inherited scenes.
## 2) Character visual scenes (`archer`, `hero`, `healer`, `mage`) carry a 32x32 `body_px`
##    footprint, canvas sprite with a flash shader,
##    exactly one non-default `AnimationLibrary`, valid `<state>_<facing>` tracks/keys/loops,
##    and self-contained lookup via `CharacterVisuals.find()`.
## 3) `Character.tscn` is a bare `Node3D` before `setup()`; each party `CharacterDefinition`
##    mounts `CharacterVisuals` before `hp_changed` (no initial `hurt`), keeps the artwork on a canvas sprite,
##    and handles `face()`, `play_and_wait(&"attack")` +
##    `hit`, non-lethal `take_hit()` -> `hurt` -> `idle`, lethal `take_hit()` -> `death`, and
##    missing declared one-shot `play_and_wait(&"attack")` on empty visuals without hanging.
## 4) `IsoSprite3D.use_measurable_art()` switches to `FakeArt.character()` (32x32, 1x1,
##    empty `body_px`, 32x32 footprint).
##
## The healer's `attack_uo` typo is tracked in #106.
##
## Run from the project root:
##     godot --headless --path . common/tests/visuals_contract.tscn
extends Node

const BASE_VISUAL_PATH := "res://entities/visuals/character_visuals.tscn"
const SHADER_PATH := "res://entities/visuals/combat_sprite.gdshader"
const CHARACTER_SCENE_PATH := "res://entities/Character.tscn"
const HERO_DEF_PATH := "res://entities/characters/hero.tres"

const CHARACTER_VISUAL_PATHS: Array[String] = [
	"res://entities/visuals/archer_visuals.tscn",
	"res://entities/visuals/hero_visuals.tscn",
	"res://entities/visuals/healer_visuals.tscn",
	"res://entities/visuals/mage_visuals.tscn",
]

const PARTY_DEF_PATHS: Array[String] = [
	"res://entities/characters/hero.tres",
	"res://entities/characters/rook.tres",
	"res://entities/characters/mira.tres",
	"res://entities/characters/vella.tres",
]

const LOOPING_STATES: Array[String] = ["idle", "walk", "run"]
const ONE_SHOT_STATES: Array[String] = ["attack", "bigattack", "hurt", "death"]
const VALID_FACINGS: Array[String] = ["down", "left", "right", "up"]
const REQUIRED_STATES: Array[StringName] = [&"idle", &"walk", &"attack", &"hurt", &"death"]
const REQUIRED_FACINGS: Array[StringName] = [&"down", &"left", &"right", &"up"]

var _failures: int = 0


func _ready() -> void:
	await get_tree().process_frame
	await _check_base_scene()
	for path: String in CHARACTER_VISUAL_PATHS:
		await _audit_character_visual_scene(path)
	await _check_character_definitions_and_mounting()
	await _check_runtime_cycle()
	await _check_cell_animation_phases()
	await _check_use_measurable_art()
	_finish()


func _finish() -> void:
	if _failures == 0:
		print("visuals contract: all checks passed")
	else:
		printerr("visuals contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _check_base_scene() -> void:
	print("-- base scene: %s" % BASE_VISUAL_PATH)
	var packed := load(BASE_VISUAL_PATH) as PackedScene
	_expect(packed != null, "character_visuals.tscn loads as PackedScene")
	if packed == null:
		return

	var instance := packed.instantiate()
	var visuals := instance as CharacterVisuals
	_expect(visuals != null and visuals is Node3D, "base root instantiates as CharacterVisuals (Node3D)")
	if visuals == null:
		instance.free()
		return

	var sprite := visuals.get_node_or_null(^"IsoSprite3D") as IsoSprite3D
	var player := visuals.get_node_or_null(^"AnimationPlayer") as AnimationPlayer
	_expect(sprite != null, "base scene contains IsoSprite3D child")
	_expect(player != null, "base scene contains AnimationPlayer child")
	if sprite != null:
		_expect(sprite.texture == null, "base IsoSprite3D.texture is null")
	if player != null:
		var libs := player.get_animation_library_list()
		var anim_count := 0
		for lib_name: StringName in libs:
			anim_count += player.get_animation_library(lib_name).get_animation_list().size()
		_expect(libs.is_empty() and anim_count == 0,
			"base AnimationPlayer has zero animation libraries/animations (libs=%s, count=%d)" % [libs, anim_count])

	add_child(visuals)
	await get_tree().process_frame
	if sprite != null:
		_expect(sprite.texture == null, "base IsoSprite3D.texture remains null after _ready()")
	visuals.queue_free()
	await get_tree().process_frame


func _audit_character_visual_scene(scene_path: String) -> void:
	print("-- auditing visual scene: %s" % scene_path)
	var packed := load(scene_path) as PackedScene
	_expect(packed != null, "%s loads as PackedScene" % scene_path.get_file())
	if packed == null:
		return

	var instance := packed.instantiate()
	var visuals := instance as CharacterVisuals
	_expect(visuals != null, "%s instantiates as CharacterVisuals" % scene_path.get_file())
	if visuals == null:
		instance.free()
		return

	var sprite := visuals.get_node_or_null(^"IsoSprite3D") as IsoSprite3D
	var player := visuals.get_node_or_null(^"AnimationPlayer") as AnimationPlayer
	_expect(sprite != null, "%s has IsoSprite3D child" % scene_path.get_file())
	_expect(player != null, "%s has AnimationPlayer child" % scene_path.get_file())
	if sprite == null or player == null:
		instance.free()
		return

	add_child(visuals)
	await get_tree().process_frame

	_expect(sprite.body_px.has_area(), "%s IsoSprite3D.body_px has area (%s)" % [scene_path.get_file(), sprite.body_px])
	_expect(sprite.body_px.size == Vector2i(32, 32), "%s IsoSprite3D.body_px is 32x32" % scene_path.get_file())
	_expect(sprite.footprint_px() == Vector2i(32, 32), "%s IsoSprite3D.footprint_px() == (32, 32)" % scene_path.get_file())

	var mat := sprite.artwork.material as ShaderMaterial
	_expect(mat != null, "%s artwork has a ShaderMaterial" % scene_path.get_file())
	if mat != null:
		_expect(mat.shader.resource_path == SHADER_PATH, "%s artwork has the canvas flash shader" % scene_path.get_file())
	visuals.play(&"idle", &"down")
	_expect(sprite.texture != null, "%s playing idle_down assigns non-null sprite texture" % scene_path.get_file())

	var all_libs := player.get_animation_library_list()
	var non_default_libs: Array[StringName] = []
	for lib_name: StringName in all_libs:
		if lib_name == &"":
			var default_anims := player.get_animation_library(&"").get_animation_list()
			_expect(default_anims.is_empty(),
				"%s default library '' is empty (got %s)" % [scene_path.get_file(), default_anims])
		else:
			non_default_libs.append(lib_name)

	_expect(non_default_libs.size() == 1,
		"%s carries exactly one non-default AnimationLibrary (got %s)" % [scene_path.get_file(), non_default_libs])
	if non_default_libs.is_empty():
		visuals.queue_free()
		await get_tree().process_frame
		return

	var lib_name := non_default_libs[0]
	var lib := player.get_animation_library(lib_name)
	_audit_library_animations(scene_path, lib)
	_audit_required_lookups(scene_path, visuals, lib_name)

	visuals.queue_free()
	await get_tree().process_frame


func _audit_library_animations(scene_path: String, lib: AnimationLibrary) -> void:
	var label := scene_path.get_file()
	var is_healer := scene_path.ends_with("healer_visuals.tscn")
	var anim_errors := 0

	for anim_name: StringName in lib.get_animation_list():
		var sname := String(anim_name)
		# AnimationLibrary keys use "RESET"; "RESET_" handles Godot's auto-suffixed reset tracks.
		if sname == "RESET" or sname.begins_with("RESET_"):
			continue
		if is_healer and anim_name == &"attack_uo":
			print("  note: %s carries tracked #106 typo 'attack_uo' (informational only)" % label)
			continue

		var parts := sname.split("_")
		if parts.size() != 2:
			_fail("%s animation '%s' does not match <state>_<facing>" % [label, sname])
			anim_errors += 1
			continue

		var state := parts[0]
		var facing := parts[1]
		var is_loop_state := state in LOOPING_STATES
		var is_one_shot_state := state in ONE_SHOT_STATES
		if not (is_loop_state or is_one_shot_state) or facing not in VALID_FACINGS:
			_fail("%s animation '%s' has invalid state/facing" % [label, sname])
			anim_errors += 1
			continue

		var anim := lib.get_animation(anim_name)
		var tex_ok := _check_key_at_zero(anim, NodePath("IsoSprite3D:texture"), label, sname)
		var hf_ok := _check_key_at_zero(anim, NodePath("IsoSprite3D:hframes"), label, sname)
		var vf_ok := _check_key_at_zero(anim, NodePath("IsoSprite3D:vframes"), label, sname)
		if not (tex_ok and hf_ok and vf_ok):
			anim_errors += 1
			continue

		var tex_val: Variant = _first_key_value(anim, NodePath("IsoSprite3D:texture"))
		var hf_val: int = int(_first_key_value(anim, NodePath("IsoSprite3D:hframes")))
		var vf_val: int = int(_first_key_value(anim, NodePath("IsoSprite3D:vframes")))
		if not (tex_val is Texture2D):
			_fail("%s '%s' IsoSprite3D:texture at t=0 is not a Texture2D" % [label, sname])
			anim_errors += 1
		if hf_val < 1 or vf_val < 1:
			_fail("%s '%s' has invalid grid dimensions hframes=%d vframes=%d" % [label, sname, hf_val, vf_val])
			anim_errors += 1
			continue

		if not _check_frame_coords(anim, hf_val, vf_val, label, sname):
			anim_errors += 1

		var expected_loop := Animation.LOOP_LINEAR if is_loop_state else Animation.LOOP_NONE
		if anim.loop_mode != expected_loop:
			_fail("%s '%s' loop_mode=%d, want %d" % [label, sname, anim.loop_mode, expected_loop])
			anim_errors += 1

	_expect(anim_errors == 0, "%s all library animations pass tracks/keys/bounds/loop audit" % label)


func _check_key_at_zero(anim: Animation, path: NodePath, label: String, sname: String) -> bool:
	var track := anim.find_track(path, Animation.TYPE_VALUE)
	if track < 0 or anim.track_get_key_count(track) == 0:
		_fail("%s '%s' missing track %s" % [label, sname, path])
		return false
	var t := anim.track_get_key_time(track, 0)
	if not is_zero_approx(t):
		_fail("%s '%s' track %s first key at %.4fs, want 0.0s" % [label, sname, path, t])
		return false
	return true


func _first_key_value(anim: Animation, path: NodePath) -> Variant:
	var track := anim.find_track(path, Animation.TYPE_VALUE)
	return anim.track_get_key_value(track, 0)


func _check_frame_coords(anim: Animation, hf: int, vf: int, label: String, sname: String) -> bool:
	var fc_path := NodePath("IsoSprite3D:frame_coords")
	if not _check_key_at_zero(anim, fc_path, label, sname):
		return false
	var track := anim.find_track(fc_path, Animation.TYPE_VALUE)

	var count := anim.track_get_key_count(track)
	var first_val: Variant = anim.track_get_key_value(track, 0)
	if not (first_val is Vector2i):
		_fail("%s '%s' frame_coords key 0 is not Vector2i" % [label, sname])
		return false
	if (first_val as Vector2i).x != 0:
		_fail("%s '%s' frame_coords starts at column %d, want 0" % [label, sname, (first_val as Vector2i).x])
		return false

	for k: int in count:
		var val: Variant = anim.track_get_key_value(track, k)
		if not (val is Vector2i):
			_fail("%s '%s' frame_coords key %d is not Vector2i" % [label, sname, k])
			return false
		var fc := val as Vector2i
		if fc.x < 0 or fc.x >= hf or fc.y < 0 or fc.y >= vf:
			_fail("%s '%s' frame_coords key %d (%s) out of bounds [0..%d, 0..%d]" % [
				label, sname, k, fc, hf - 1, vf - 1
			])
			return false
	return true


func _audit_required_lookups(scene_path: String, visuals: CharacterVisuals, lib_name: StringName) -> void:
	var label := scene_path.get_file()
	var is_healer := scene_path.ends_with("healer_visuals.tscn")
	var missing: Array[String] = []

	for state: StringName in REQUIRED_STATES:
		for facing: StringName in REQUIRED_FACINGS:
			if is_healer and state == &"attack" and facing == &"up":
				continue
			var expected := StringName("%s/%s_%s" % [lib_name, state, facing])
			var found := visuals.find(state, facing)
			if found != expected:
				missing.append("%s_%s (got '%s', want '%s')" % [state, facing, found, expected])

	_expect(missing.is_empty(),
		"%s finds all required state/facing animations in '%s'%s" % [
			label, lib_name, "" if missing.is_empty() else ": %s" % [missing]
		])


func _check_character_definitions_and_mounting() -> void:
	print("-- Character.tscn bare scene & CharacterDefinition mounting")
	var char_packed := load(CHARACTER_SCENE_PATH) as PackedScene
	_expect(char_packed != null, "Character.tscn loads as PackedScene")
	if char_packed == null:
		return

	var bare := char_packed.instantiate() as Character
	_expect(bare != null and bare is Node3D, "Character.tscn instantiates as Character (Node3D)")
	if bare != null:
		_expect(bare.get_child_count() == 0,
			"Character.tscn has zero saved children before setup() (got %d)" % bare.get_child_count())
		_expect(bare.visuals == null, "Character.visuals is null before setup()")
		bare.free()

	for def_path: String in PARTY_DEF_PATHS:
		var def := load(def_path) as CharacterDefinition
		_expect(def != null and def.visual != null, "%s loads with non-null visual" % def_path.get_file())
		if def == null or def.visual == null:
			continue

		var character := char_packed.instantiate() as Character
		var saw_hp_changed := [false]
		var visuals_mounted_at_hp_emit := [false]
		character.hp_changed.connect(func(_cur: int, _max_hp: int) -> void:
			saw_hp_changed[0] = true
			visuals_mounted_at_hp_emit[0] = character.visuals != null
		)

		add_child(character)
		character.setup(def.create_member())
		await get_tree().process_frame

		_expect(saw_hp_changed[0], "%s setup() emits hp_changed" % def.id)
		_expect(visuals_mounted_at_hp_emit[0], "%s mounts CharacterVisuals before emitting hp_changed" % def.id)
		_expect(character.visuals != null, "%s character.visuals is mounted" % def.id)
		if character.visuals != null:
			_expect(character.visuals.state == &"idle",
				"%s initial setup stays in idle rather than triggering hurt (state=%s)" % [def.id, character.visuals.state])
			var sprite := character.visuals.sprite
			_expect(sprite.artwork is Sprite2D, "%s mounts canvas artwork" % def.id)

		character.queue_free()
		await get_tree().process_frame


func _check_runtime_cycle() -> void:
	print("-- runtime Character visual cycle (hero.tres)")
	var char_packed := load(CHARACTER_SCENE_PATH) as PackedScene
	var hero_def := load(HERO_DEF_PATH) as CharacterDefinition
	if char_packed == null or hero_def == null:
		_fail("could not load Character.tscn or hero.tres")
		return

	var hero := char_packed.instantiate() as Character
	add_child(hero)
	hero.setup(hero_def.create_member())
	await get_tree().process_frame

	var visuals := hero.visuals
	_expect(visuals != null, "hero spawned with CharacterVisuals")
	if visuals == null:
		hero.queue_free()
		await get_tree().process_frame
		return

	var dir_cases: Array[Array] = [
		[Vector2i.LEFT, &"left"],
		[Vector2i.RIGHT, &"right"],
		[Vector2i.UP, &"up"],
		[Vector2i.DOWN, &"down"],
	]
	for pair: Array in dir_cases:
		var dir: Vector2i = pair[0]
		var expected_dir: StringName = pair[1]
		hero.face(dir)
		_expect(visuals.facing == expected_dir and visuals.state == &"idle",
			"face(%s) sets visuals.facing=%s and keeps idle" % [dir, expected_dir])
		_expect(visuals.player.current_animation == visuals.find(&"idle", expected_dir),
			"face(%s) plays idle_%s" % [dir, expected_dir])

	var idle_columns := visuals.sprite.hframes
	var tween := hero.create_tween()
	tween.tween_callback(func() -> void:
		visuals.play(&"walk")
		_expect(visuals.sprite.hframes != idle_columns,
			"hero walk and idle use different sheet widths")
	)
	tween.tween_callback(func() -> void:
		visuals.play(&"idle")
	)
	await tween.finished

	var hit_count := [0]
	visuals.hit.connect(func() -> void: hit_count[0] += 1)
	var attack_ok := await _play_and_wait_bounded(visuals, &"attack")
	_expect(attack_ok, "play_and_wait(&'attack') resolves before timeout")
	_expect(hit_count[0] >= 1, "hero attack animation emits hit signal (count=%d)" % hit_count[0])
	_expect(visuals.state == &"idle", "play_and_wait(&'attack') returns to &'idle'")

	var dealt := hero.take_hit(5)
	_expect(dealt > 0 and hero.data.hp > 0, "non-lethal take_hit(5) deals %d, leaving %d HP" % [dealt, hero.data.hp])
	_expect(visuals.state == &"hurt", "non-lethal take_hit() switches visuals to &'hurt'")
	var hurt_ok := await _wait_for_visual_finish(visuals, visuals.find(&"hurt", visuals.facing))
	_expect(hurt_ok and visuals.state == &"idle", "hurt animation finishes and returns to &'idle'")

	var ko_fired := [false]
	hero.knocked_out.connect(func() -> void: ko_fired[0] = true)
	hero.take_hit(999)
	_expect(ko_fired[0] and hero.is_knocked_out(), "lethal take_hit() emits knocked_out")
	_expect(visuals.state == &"death", "lethal take_hit() switches visuals to &'death'")
	_expect(visuals.player.current_animation == visuals.find(&"death", visuals.facing),
		"lethal take_hit() plays death_%s" % visuals.facing)
	var death_ok := await _wait_for_visual_finish(visuals, visuals.find(&"death", visuals.facing))
	_expect(death_ok and visuals.state == &"death", "death one-shot remains in &'death' after finishing")

	# A heal that lifts a downed fighter above 0 HP stands them back up, and a second knockdown lays them down again
	hero.heal(4)
	_expect(not hero.is_knocked_out() and visuals.state == &"idle",
		"healing a downed fighter returns the visuals to &'idle', not the death pose (%s)" % visuals.state)
	_expect(visuals.player.current_animation == visuals.find(&"idle", visuals.facing),
		"and plays idle_%s" % visuals.facing)
	hero.take_hit(999)
	_expect(hero.is_knocked_out() and visuals.state == &"death", "knocking them down again plays death again")
	# The same through a Regen status, which ticks at the end of a turn even for a fighter who is down
	var regen := StatusEffectData.new()
	regen.id = &"regen"
	regen.hp_per_turn = 2
	regen.duration_turns = 2
	hero.apply_status(regen)
	hero.tick_status_effects()
	_expect(hero.data.hp == 2 and visuals.state == &"idle",
		"a Regen tick on a downed fighter stands them up with their HP back (hp %d, %s)" % [hero.data.hp, visuals.state])
	hero.tick_status_effects()
	_expect(hero.data.hp == 4 and visuals.state == &"idle", "and they stay upright on the next tick")
	# A knocked out fighter nothing heals stays down
	hero.take_hit(999)
	_expect(visuals.state == &"death", "a fighter knocked down once more lies there")
	hero.status_effects.clear()
	hero.tick_status_effects()
	_expect(hero.is_knocked_out() and visuals.state == &"death", "and stays down while nothing heals them")

	var base_packed := load(BASE_VISUAL_PATH) as PackedScene
	var empty_visuals := base_packed.instantiate() as CharacterVisuals if base_packed != null else null
	_expect(empty_visuals != null, "character_visuals.tscn instantiates for missing one-shot test")
	if empty_visuals != null:
		add_child(empty_visuals)
		await get_tree().process_frame
		var finished_anim := [&""]
		empty_visuals.animation_finished.connect(func(anim: StringName) -> void:
			finished_anim[0] = anim
		)
		var missing_ok := await _play_and_wait_bounded(empty_visuals, &"attack", 2000)
		_expect(missing_ok and finished_anim[0] == &"attack_down",
			"play_and_wait(&'attack') on empty CharacterVisuals resolves cleanly without hanging")
		empty_visuals.queue_free()
		await get_tree().process_frame

	hero.queue_free()
	await get_tree().process_frame


func _check_cell_animation_phases() -> void:
	print("-- deterministic cell phases for looping visuals")
	var packed := load(BASE_VISUAL_PATH) as PackedScene
	if packed == null:
		_fail("could not load %s for animation phase check" % BASE_VISUAL_PATH)
		return

	var cells: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]
	var observed_positions: Array[float] = []
	for cell: Vector2i in cells:
		var visuals := packed.instantiate() as CharacterVisuals
		var player := visuals.get_node(^"AnimationPlayer") as AnimationPlayer
		var library := AnimationLibrary.new()
		var idle := _make_phase_test_animation(8.0, Animation.LOOP_LINEAR)
		var walk := _make_phase_test_animation(8.0, Animation.LOOP_LINEAR)
		var attack := _make_phase_test_animation(2.0, Animation.LOOP_NONE)
		library.add_animation(&"idle_down", idle)
		library.add_animation(&"walk_down", walk)
		library.add_animation(&"attack_down", attack)
		player.add_animation_library(&"", library)
		add_child(visuals)

		var character := Character.new()
		add_child(character)
		character.cell = cell
		visuals.bind(character)
		visuals.play(&"walk")

		var expected_position := walk.length * CharacterVisuals._phase_for_cell(cell)
		var actual_position := player.get_current_animation_position()
		observed_positions.append(actual_position)
		_expect(is_equal_approx(actual_position, expected_position),
			"cell %s looping animation starts at %.4fs (got %.4fs)" % [cell, expected_position, actual_position])

		visuals.play(&"attack")
		_expect(is_zero_approx(player.get_current_animation_position()),
			"cell %s one-shot animation starts at position 0" % cell)
		visuals.queue_free()
		character.queue_free()
		await get_tree().process_frame

	_expect(not is_equal_approx(observed_positions[0], observed_positions[1]),
		"different cells start the same looping animation at different positions")


func _make_phase_test_animation(duration: float, loop_mode: Animation.LoopMode) -> Animation:
	var anim := Animation.new()
	anim.length = duration
	anim.loop_mode = loop_mode
	return anim


func _run_play_and_wait(visuals: CharacterVisuals, state: StringName, done: Array) -> void:
	await visuals.play_and_wait(state)
	done[0] = true


func _play_and_wait_bounded(visuals: CharacterVisuals, state: StringName, max_ms: int = 3000) -> bool:
	var done := [false]
	_run_play_and_wait(visuals, state, done)
	var deadline := Time.get_ticks_msec() + max_ms
	while not done[0] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return done[0]


func _wait_for_visual_finish(visuals: CharacterVisuals, wanted: StringName, max_ms: int = 3000) -> bool:
	var matched := [false]
	var on_finished := func(anim: StringName) -> void:
		if anim == wanted:
			matched[0] = true
	visuals.animation_finished.connect(on_finished)
	var deadline := Time.get_ticks_msec() + max_ms
	while not matched[0] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if visuals.animation_finished.is_connected(on_finished):
		visuals.animation_finished.disconnect(on_finished)
	return matched[0]


func _check_use_measurable_art() -> void:
	print("-- IsoSprite3D.use_measurable_art()")
	var packed := load(BASE_VISUAL_PATH) as PackedScene
	if packed == null:
		_fail("could not load %s" % BASE_VISUAL_PATH)
		return
	var visuals := packed.instantiate() as CharacterVisuals
	add_child(visuals)
	await get_tree().process_frame

	var sprite := visuals.sprite
	sprite.body_px = Rect2i(16, 15, 32, 32)
	sprite.hframes = 7
	sprite.vframes = 4
	sprite.use_measurable_art()

	_expect(sprite.texture != null, "use_measurable_art() assigns FakeArt.character() texture")
	if sprite.texture != null:
		_expect(sprite.texture.get_size() == Vector2(32, 32), "FakeArt.character() texture is 32x32")
	_expect(sprite.hframes == 1 and sprite.vframes == 1, "use_measurable_art() resets hframes=1, vframes=1")
	_expect(sprite.body_px == Rect2i(), "use_measurable_art() clears body_px to Rect2i()")
	_expect(sprite.footprint_px() == Vector2i(32, 32), "use_measurable_art() keeps footprint_px() == (32, 32)")

	visuals.queue_free()
	await get_tree().process_frame
