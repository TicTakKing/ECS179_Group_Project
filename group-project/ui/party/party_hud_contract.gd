## Checks the out-of-combat party HUD contract without loading `main.tscn`:
## instantiates `party_hud.tscn` directly, verifies initial roster rendering,
## live updates on `EventBus.party_changed` (recruit, damage, heal, reset),
## visibility per `GameManager.State`, zero `theme_override_*` usage, and
## bounds inside the 640x480 design viewport.
##
## Run from the project root:
##     godot --headless --path . ui/party/party_hud_contract.tscn
extends Node

const PARTY_HUD_SCENE := preload("res://ui/party/party_hud.tscn")
const MAIN := preload("res://common/scenes/main.tscn")
const MIRA_DEF := preload("res://entities/characters/mira.tres")
const ROOK_DEF := preload("res://entities/characters/rook.tres")

var _failures: int = 0


func _ready() -> void:
	PartyManager.reset()
	var hud := PARTY_HUD_SCENE.instantiate() as PartyHud
	if hud == null:
		printerr("party hud contract: party_hud.tscn did not instantiate as PartyHud")
		get_tree().quit(1)
		return
	add_child(hud)
	await get_tree().process_frame

	_check_no_theme_overrides(hud)
	_check_initial_roster(hud)
	await _check_party_updates(hud)
	_check_state_visibility(hud)
	await _check_viewport_bounds(hud)
	_check_exploration_panel_placement(hud)
	hud.hide()
	await _check_live_exploration_panels()
	await _check_narrow_guidance()

	PartyManager.reset()
	if _failures == 0:
		print("party hud contract: all checks passed")
	else:
		printerr("party hud contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _fail(message: String) -> void:
	_failures += 1
	printerr("  FAIL: %s" % message)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: %s" % message)
	else:
		_fail(message)


func _rows(hud: PartyHud) -> Array[Node]:
	return hud.get_node(^"Rows/Members").get_children()


func _check_no_theme_overrides(hud: PartyHud) -> void:
	print("-- theme inheritance")
	var tscn_text := FileAccess.get_file_as_string("res://ui/party/party_hud.tscn")
	_expect(
		not tscn_text.contains("theme_override_"),
		"party_hud.tscn contains zero theme_override_* properties"
	)
	_expect(
		hud.theme == null,
		"PartyHud sets no per-control Theme; it inherits gui/theme/custom"
	)
	var override_found := false
	var stack: Array[Node] = [hud]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Control:
			var ctrl := node as Control
			for prop in ctrl.get_property_list():
				var prop_name: String = prop["name"]
				if prop_name.begins_with("theme_override_"):
					if ctrl.get(prop_name) != null:
						override_found = true
		for child in node.get_children():
			stack.append(child)
	_expect(not override_found, "no runtime Control in PartyHud carries a theme override")


func _check_initial_roster(hud: PartyHud) -> void:
	print("-- initial party roster")
	var rows := _rows(hud)
	_expect(
		rows.size() == PartyManager.members.size(),
		"row count matches PartyManager.members (%d)" % PartyManager.members.size()
	)
	if rows.is_empty() or PartyManager.members.is_empty():
		return
	var first := PartyManager.members[0]
	var row := rows[0]
	var name_label := row.get_node(^"Name") as Label
	var hp_label := row.get_node(^"Hp") as Label
	_expect(
		name_label.text == "%s (%s)" % [first.display_name, first.stats.display_name],
		"first row shows '%s'" % name_label.text
	)
	_expect(
		hp_label.text == "HP %d/%d" % [first.hp, first.max_hp],
		"first row HP shows '%s'" % hp_label.text
	)


func _check_party_updates(hud: PartyHud) -> void:
	print("-- dynamic party_changed updates")
	PartyManager.add_member(MIRA_DEF.create_member())
	await get_tree().process_frame
	var rows := _rows(hud)
	_expect(rows.size() == 2, "recruiting Mira updates displayed rows to 2")
	if rows.size() >= 2:
		var mira_name := (rows[1].get_node(^"Name") as Label).text
		var expected_mira := "%s (%s)" % [MIRA_DEF.display_name, MIRA_DEF.stats.display_name]
		_expect(
			mira_name == expected_mira,
			"second row shows recruited member '%s'" % mira_name
		)

	if PartyManager.members.is_empty():
		_fail("expected at least 1 party member before damage check")
		return
	var hero := PartyManager.members[0]
	hero.apply_damage(hero.max_hp - 1)
	EventBus.party_changed.emit()
	await get_tree().process_frame
	rows = _rows(hud)
	if rows.is_empty():
		_fail("expected at least 1 row after damage update")
	else:
		var hero_hp := rows[0].get_node(^"Hp") as Label
		_expect(
			hero_hp.text == "HP 1/%d" % hero.max_hp,
			"HP label updates on EventBus.party_changed (%s)" % hero_hp.text
		)
		_expect(
			hero_hp.theme_type_variation == &"Unavailable",
			"critically low HP uses Unavailable theme variation"
		)

	hero.apply_damage(1)
	EventBus.party_changed.emit()
	await get_tree().process_frame
	rows = _rows(hud)
	if rows.is_empty():
		_fail("expected at least 1 row after 0 HP damage update")
	else:
		var hero_hp_zero := rows[0].get_node(^"Hp") as Label
		_expect(
			hero_hp_zero.text == "HP 0/%d" % hero.max_hp,
			"0 HP label updates on EventBus.party_changed (%s)" % hero_hp_zero.text
		)
		_expect(
			hero_hp_zero.theme_type_variation == &"Unavailable",
			"0 HP uses Unavailable theme variation"
		)

	PartyManager.heal_party_after_combat()
	await get_tree().process_frame
	rows = _rows(hud)
	if rows.is_empty():
		_fail("expected at least 1 row after healing")
	else:
		var hero_hp := rows[0].get_node(^"Hp") as Label
		_expect(
			hero_hp.text == "HP %d/%d" % [hero.max_hp, hero.max_hp],
			"healing restores full HP on HUD (%s)" % hero_hp.text
		)
		_expect(
			hero_hp.theme_type_variation == &"Figures",
			"full HP uses Figures theme variation"
		)

	PartyManager.members.clear()
	EventBus.party_changed.emit()
	await get_tree().process_frame
	rows = _rows(hud)
	_expect(rows.size() == 1, "empty party shows single placeholder row")
	if rows.size() == 1:
		var empty_label := rows[0] as Label
		_expect(
			empty_label != null and empty_label.text == "No party",
			"empty party placeholder shows 'No party'"
		)
		_expect(
			empty_label != null and empty_label.theme_type_variation == &"Figures",
			"empty party placeholder uses Figures theme variation"
		)

	PartyManager.reset()
	await get_tree().process_frame
	_expect(_rows(hud).size() == 1, "PartyManager.reset() shrinks HUD back to starting party")


func _check_state_visibility(hud: PartyHud) -> void:
	print("-- state visibility")
	_expect(
		GameManager.change_state(GameManager.State.EXPLORATION) and hud.visible,
		"visible in EXPLORATION"
	)
	_expect(
		GameManager.change_state(GameManager.State.COMBAT) and not hud.visible,
		"hidden in COMBAT"
	)
	_expect(
		GameManager.change_state(GameManager.State.EXPLORATION) and hud.visible,
		"visible again when returning to EXPLORATION"
	)
	_expect(
		GameManager.request_pause() and not hud.visible,
		"hidden in PAUSE"
	)
	_expect(
		GameManager.resume_from_pause() and hud.visible,
		"visible again after resume_from_pause"
	)
	_expect(
		GameManager.change_state(GameManager.State.MAIN_MENU) and not hud.visible,
		"hidden in MAIN_MENU"
	)
	_expect(
		GameManager.change_state(GameManager.State.EXPLORATION) and hud.visible,
		"visible in EXPLORATION after MAIN_MENU"
	)
	_expect(
		GameManager.change_state(GameManager.State.DIALOGUE) and not hud.visible,
		"hidden in DIALOGUE"
	)
	_expect(
		GameManager.change_state(GameManager.State.EXPLORATION) and hud.visible,
		"visible in EXPLORATION after DIALOGUE"
	)
	_expect(
		GameManager.change_state(GameManager.State.VICTORY) and not hud.visible,
		"hidden in VICTORY"
	)
	GameManager.change_state(GameManager.State.MAIN_MENU)
	GameManager.change_state(GameManager.State.EXPLORATION)


func _check_viewport_bounds(hud: PartyHud) -> void:
	print("-- viewport layout bounds")
	PartyManager.add_member(MIRA_DEF.create_member())
	PartyManager.add_member(ROOK_DEF.create_member())
	await get_tree().process_frame
	var rect := hud.get_rect()
	_expect(
		rect.size.x > 0.0 and rect.size.y > 0.0,
		"panel has positive measured size %s" % rect.size
	)
	_expect(Rect2(Vector2.ZERO, Vector2(UiDesign.DESIGN_SIZE)).encloses(rect),
		"panel rect %s fits inside the design viewport" % rect)


func _check_exploration_panel_placement(hud: PartyHud) -> void:
	var viewport := Rect2(Vector2.ZERO, Vector2(UiDesign.DESIGN_SIZE))
	var top_left := Vector2.ONE * ExplorationHudLayout.MARGIN
	var recruits := Rect2(top_left, hud.size + Vector2(12, 18))
	var obstacles: Array[Rect2] = [recruits]
	var party_bounds := Rect2(
		ExplorationHudLayout.place(viewport, hud.size, top_left, top_left, obstacles), hud.size)
	_expect(viewport.encloses(party_bounds) and not party_bounds.intersects(recruits),
		"party panel moves clear of the starting recruits without leaving the viewport")
	obstacles.append(party_bounds.grow(ExplorationHudLayout.MARGIN))
	var guidance_size := Vector2(294, 110)
	var top_right := Vector2(viewport.size.x - guidance_size.x - top_left.x, top_left.y)
	var guidance_bounds := Rect2(
		ExplorationHudLayout.place(viewport, guidance_size, top_right, top_right, obstacles),
		guidance_size)
	_expect(viewport.encloses(guidance_bounds) and not guidance_bounds.intersects(party_bounds)
		and not guidance_bounds.intersects(recruits),
		"guidance panel avoids the roster and starting recruits")


func _check_live_exploration_panels() -> void:
	GameManager.change_state(GameManager.State.MAIN_MENU)
	var main := MAIN.instantiate()
	# Use the authored map so this HUD check does not depend on dungeon generation.
	main.get_node(^"World/DungeonLoader").free()
	add_child(main)
	GameManager.change_state(GameManager.State.EXPLORATION)
	await get_tree().process_frame
	await get_tree().process_frame
	var guidance := main.get_node(^"World/WorldEntities/EncounterGuidance")
	var live_hud := main.get_node(^"UI/PartyHud") as PartyHud
	var art := main.get_node(^"World/Characters/Hero/Artwork") as AnimatedSprite2D
	art.position = Vector2(40, 40)
	guidance._place_panels()
	_expect(guidance._party_hud == live_hud and guidance._characters == art.get_parent().get_parent(),
		"the live guidance locates the exploration actors and roster panel")
	_expect(not live_hud.get_global_rect().has_point(Vector2(40, 30))
		and not guidance._panel.get_global_rect().has_point(Vector2(40, 30)),
		"neither live panel covers the player sprite when it crosses the roster's corner")
	main.queue_free()
	await get_tree().process_frame


func _check_narrow_guidance() -> void:
	GameManager.change_state(GameManager.State.MAIN_MENU)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 240)
	viewport.own_world_3d = true
	add_child(viewport)
	var main := MAIN.instantiate()
	main.get_node(^"World/DungeonLoader").free()
	viewport.add_child(main)
	GameManager.change_state(GameManager.State.EXPLORATION)
	for frame in 3:
		await get_tree().process_frame
	var guidance := main.get_node(^"World/WorldEntities/EncounterGuidance")
	var label: Label = guidance._instructions
	var panel: Panel = guidance._panel
	var client := Rect2(Vector2.ZERO, Vector2(viewport.size))
	var visible_rows := 0
	var all_rows_fit := true
	for row: Label in guidance._check_labels:
		if row.is_visible_in_tree():
			visible_rows += 1
			all_rows_fit = (all_rows_fit and row.get_visible_line_count() == row.get_line_count()
				and panel.get_global_rect().encloses(row.get_global_rect()))
	_expect(visible_rows == 3 and all_rows_fit and client.encloses(panel.get_global_rect()),
		"narrow startup keeps all tutorial checklist rows inside the panel and viewport")
	var starting_height := panel.size.y
	var route: Array[Vector2i] = [Vector2i.ZERO, Vector2i.RIGHT]
	guidance.update_route(route, "Fight")
	for frame in 3:
		await get_tree().process_frame
	_expect(panel.size.y < starting_height and label.get_visible_line_count() == label.get_line_count()
		and client.encloses(panel.get_global_rect()),
		"the tutorial panel shrinks to fit shorter route text")
	viewport.queue_free()
	await get_tree().process_frame
