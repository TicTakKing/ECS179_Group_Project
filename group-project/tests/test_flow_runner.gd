extends RefCounted
## Game-flow checks loaded by test_flow.gd after the project autoloads enter the tree.

const CHARACTER_SCENE := preload("res://entities/Character.tscn")
const TurnQueueScript := preload("res://combat/turn_queue.gd")
const SWORD := preload("res://combat/abilities/sword.tres")
const POTION := preload("res://combat/abilities/health_potion.tres")

var _tree: SceneTree
var _failures := 0
var MoveCommandScript: GDScript
var AbilityCommandScript: GDScript
var AIPortScript: GDScript
var gm: Node
var pathfinder: Node
var bus: Node
var party: Node


func run(tree: SceneTree) -> int:
	_tree = tree
	seed(179)
	_tree.change_scene_to_file("res://common/scenes/main.tscn")
	await _tree.process_frame
	await _tree.process_frame
	gm = _tree.root.get_node("GameManager")
	bus = _tree.root.get_node("EventBus")
	party = _tree.root.get_node("PartyManager")
	pathfinder = _tree.root.get_node("Pathfinder")
	MoveCommandScript = load("res://combat/commands/move_command.gd")
	AbilityCommandScript = load("res://combat/commands/ability_command.gd")
	AIPortScript = load("res://combat/ai_port.gd")
	await _check_main_menu_and_start()
	_let_the_ai_play_the_party()

	_test_ability_rules()
	_test_turn_resources()
	_test_ai_paths_around_walls()
	_test_moves_blocked_by_fighters()
	_test_initiative_order()
	_test_status_ticks_and_expires()
	_test_xp_and_level_ups()
	_test_level_up_offers()
	_test_area_blocked_by_walls()
	_test_shatter()
	_test_feat_hooks()
	_test_snapshot_keeps_uses()
	_test_dungeon_refills_uses()
	_test_talk_ignored_outside_exploration()
	_test_pause_party_panel()
	_test_dialogue_queue()
	_test_dialogue_files()
	_test_character_definitions()
	_test_music_follows_state()
	await _test_pause_mid_fight_resumes()
	await _test_retry_refights_same_enemy()
	await _test_menus_follow_state()
	await _test_restart_game()
	await _test_player_turn_api()
	await _test_walk_into_melee_range()

	print("Flow tests: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	return 1 if _failures > 0 else 0


## Most of the fight tests below wait for a battle to resolve itself, and there is nobody
## here to take a player's turn. A shipped run hands those turns to the player -- `main.tscn`
## sets `CombatHud.drive_player_turns` and `combat.tscn` sets `auto_play_party = false` --
## so the suite has to ask for an auto-playing party rather than inherit one. Without this,
## every `_wait_until_not_combat()` spins out its 200 tries while the manager waits on input
## that never comes.
##
## The HUD is the half that has to be turned off, and it has to go first: `CombatHud`
## re-asserts `auto_play_party = false` on the manager whenever it is driving turns, so
## setting the manager's flag alone is overwritten the moment the next fight starts.
##
## Call this again after anything that reloads `main.tscn`, which rebuilds both nodes on
## the scene's own defaults. `_test_player_turn_api` is the exception and drives a player
## turn deliberately, so it sets the flags the other way itself.
func _let_the_ai_play_the_party() -> void:
	var hud := _tree.current_scene.get_node_or_null("UI/CombatHud")
	var combat := _tree.current_scene.get_node_or_null("Combat")
	if hud == null or combat == null:
		push_error("FAIL: no CombatHud or Combat node to configure")
		_failures += 1
		return
	hud.drive_player_turns = false
	combat.auto_play_party = true


func _check(passed: bool, label: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + label)


## Test archetype: hp max HP, +2 STR, no armor, move 4, Sword plus 2 potions
func _stats(hp := 20) -> CharacterStats:
	var stats := CharacterStats.new()
	stats.base_hp = hp - 2 * CharacterStats.HP_PER_STRENGTH
	stats.strength = 2
	stats.move_range = 4
	stats.abilities = [SWORD, POTION]
	stats.uses[POTION] = 2
	return stats


## Hits far harder than the starting Fighter and can't be killed in time, so a fight against it is always lost
func _ogre() -> Dictionary:
	var stats := _stats(400)
	stats.strength = 10
	return {"enemies": [{"id": &"ogre", "name": "Ogre", "stats": stats}]}


func _fighter(display_name: String, cell: Vector2i, hp := 20) -> Character:
	var actor := CHARACTER_SCENE.instantiate() as Character
	_tree.root.add_child(actor)
	actor.setup(PartyMemberData.new(StringName(display_name), display_name, _stats(hp)), cell)
	return actor


func _test_ability_rules() -> void:
	var a := _fighter("A", Vector2i(0, 0))
	var b := _fighter("B", Vector2i(0, 2))
	var rng := RandomNumberGenerator.new()

	var far = AbilityCommandScript.new(a, b, SWORD)
	_check(not far.can_execute(), "sword can't hit 2 tiles away")
	b.cell = Vector2i(0, 1)
	for i in 50:
		var roll: int = SWORD.roll(a.data.stats, rng).total
		_check(roll >= 4 and roll <= 14, "2d6+2 rolls 4..14, got %d" % roll)
	var used := []
	var on_used := func(actor: Node, target: Node, ability: Resource, amount: int) -> void:
		used.append([actor, target, ability, amount])
	bus.ability_used.connect(on_used)
	a.start_turn()
	far.execute()
	bus.ability_used.disconnect(on_used)
	_check(b.data.hp < 20, "adjacent sword hit deals damage")
	_check(used.size() == 1 and used[0][0] == a and used[0][1] == b and used[0][2] == SWORD and used[0][3] == 20 - b.data.hp,
			"a hit reports who swung, at whom, with what and for how much")

	a.data.hp = 5
	var potion = AbilityCommandScript.new(a, a, POTION)
	potion.execute()
	a.start_turn()
	potion.execute()
	_check(a.data.hp > 5 and a.data.hp <= 20, "potions heal, capped at max HP")
	_check(not a.data.can_use(POTION), "2 potions used up")
	var hp_before := a.data.hp
	a.start_turn()
	potion.execute()
	_check(a.data.hp == hp_before, "third potion does nothing")
	_check(not AbilityCommandScript.new(a, b, POTION).can_execute(), "potion is self-only (range 0)")

	a.start_turn()
	b.data.hp = 0
	_check(not AbilityCommandScript.new(a, b, SWORD).can_execute(), "can't attack a knocked out fighter")
	b.data.hp = 20
	a.data.hp = 0
	_check(not AbilityCommandScript.new(a, b, SWORD).can_execute(), "a knocked out fighter can't act")
	a.free()
	b.free()


func _test_turn_resources() -> void:
	var a := _fighter("A", Vector2i(0, 0))
	var b := _fighter("B", Vector2i(0, 1), 100)
	_check(not AbilityCommandScript.new(a, b, SWORD).can_execute(), "no actions before turn starts")
	a.start_turn()
	var sword = AbilityCommandScript.new(a, b, SWORD)
	sword.execute()
	_check(not sword.can_execute(), "only one action per turn")
	_check(AbilityCommandScript.new(a, a, POTION).can_execute(), "bonus action still free after attacking")

	var world_grid: GridModel = pathfinder.get_grid()
	pathfinder.set_grid(GridModel.new(Rect2i(0, 9, 7, 5)))
	a.cell = Vector2i(0, 9)
	_check(not MoveCommandScript.new(a, Vector2i(5, 9)).can_execute(), "can't move 5 with move range 4")
	var walked := []
	var on_moved := func(_actor: Node, path: Array[Vector2i]) -> void: walked.append(path)
	bus.fighter_moved.connect(on_moved)
	MoveCommandScript.new(a, Vector2i(2, 9)).execute()
	MoveCommandScript.new(a, Vector2i(2, 11)).execute()
	bus.fighter_moved.disconnect(on_moved)
	_check(a.cell == Vector2i(2, 11) and a.moves_left == 0, "move, then move again, within budget")
	_check(walked.size() == 2 and walked[0].size() == 3 and walked[0][0] == Vector2i(0, 9) and walked[1][-1] == Vector2i(2, 11),
			"each move reports the route it walked, starting where it left")
	_check(not MoveCommandScript.new(a, Vector2i(2, 12)).can_execute(), "no moves left")
	pathfinder.set_grid(world_grid)
	a.free()
	b.free()


## A wall down column 3 with one gap at the bottom, the enemy on the left, the hero on the
## right. A straight-line walk would hit the wall; the AI has to take the detour.
func _test_ai_paths_around_walls() -> void:
	var world_grid: GridModel = pathfinder.get_grid()
	var grid := GridModel.new(Rect2i(0, 0, 7, 5))
	grid.fill_rect(Rect2i(3, 0, 1, 4), TileType.Id.WALL)
	pathfinder.set_grid(grid)

	var enemy := _fighter("Enemy", Vector2i(1, 1))
	var hero := _fighter("Hero", Vector2i(5, 1))
	var foes: Array[Character] = [hero]
	enemy.start_turn()
	AIPortScript.build_turn(enemy, foes).execute_all()
	_check(enemy.cell == Vector2i(2, 4) and enemy.moves_left == 0,
			"AI spends its 4 moves on the detour through the gap, got %s" % enemy.cell)
	_check(grid.is_walkable(enemy.cell), "AI never ends on a wall")

	# Another fighter standing in the only gap closes the route: no move, nothing spent.
	var blocker := _fighter("Blocker", Vector2i(3, 4))
	var allies: Array[Character] = [blocker]
	enemy.cell = Vector2i(1, 1)
	enemy.start_turn()
	AIPortScript.build_turn(enemy, foes, allies).execute_all()
	_check(enemy.cell == Vector2i(1, 1) and enemy.moves_left == 4, "a fighter in the gap blocks the AI's route")

	pathfinder.set_grid(world_grid)
	enemy.free()
	hero.free()
	blocker.free()


## A player move can't end on another fighter, and routes around one standing in the way.
func _test_moves_blocked_by_fighters() -> void:
	var world_grid: GridModel = pathfinder.get_grid()
	pathfinder.set_grid(GridModel.new(Rect2i(0, 0, 7, 5)))

	var hero := _fighter("Hero", Vector2i(0, 2))
	var blocked: Dictionary[Vector2i, bool] = {Vector2i(1, 2): true}
	hero.start_turn()
	_check(not MoveCommandScript.new(hero, Vector2i(1, 2), blocked).can_execute(), "can't end a move on another fighter")
	var around = MoveCommandScript.new(hero, Vector2i(2, 2), blocked)
	_check(around.can_execute(), "can walk around a fighter in the way")
	around.execute()
	_check(hero.cell == Vector2i(2, 2) and hero.moves_left == 0, "the detour costs 4 moves, got %d left" % hero.moves_left)

	pathfinder.set_grid(world_grid)
	hero.free()


func _test_initiative_order() -> void:
	var slow := _fighter("Slow", Vector2i.ZERO)
	var fast := _fighter("Fast", Vector2i.ZERO)
	var down := _fighter("Down", Vector2i.ZERO)
	slow.initiative = 3
	fast.initiative = 18
	down.initiative = 25
	down.data.hp = 0
	var queue = TurnQueueScript.new([slow, fast, down] as Array[Character])
	_check(queue.next_actor() == fast and queue.next_actor() == slow, "higher initiative goes first")
	_check(queue.next_actor() == fast, "a knocked out fighter's turn is skipped, even at the top of the order")
	slow.free()
	fast.free()
	down.free()


func _test_status_ticks_and_expires() -> void:
	var a := _fighter("A", Vector2i.ZERO)
	var poison := StatusEffectData.new()
	poison.hp_per_turn = -3
	poison.duration_turns = 2
	a.apply_status(poison)
	a.tick_status_effects()
	a.tick_status_effects()
	a.tick_status_effects()
	_check(a.data.hp == 14, "poison 3/turn for 2 turns = 6 damage, got %d" % (20 - a.data.hp))
	_check(a.status_effects.is_empty(), "expired status is removed")
	_check(poison.duration_turns == 2, "shared status resource untouched")
	a.free()


func _test_snapshot_keeps_uses() -> void:
	var hero: PartyMemberData = party.members[0]
	hero.spend_use(POTION)
	party.take_snapshot()
	hero.spend_use(POTION)
	party.restore_snapshot()
	_check(party.members[0].uses_left[POTION] == 1, "retry restores potion count")
	party.members[0].refill_uses()


func _test_dungeon_refills_uses() -> void:
	var hero: PartyMemberData = party.members[0]
	hero.spend_use(POTION)
	gm.load_dungeon(DungeonData.new())
	_check(hero.uses_left[POTION] == 2, "new dungeon refills ability uses")


## Pause screen party strip: one plate per member in join order, empty slots stay blank and won't open.
func _test_pause_party_panel() -> void:
	party.reset()
	var panel: Control = load("res://ui/pause/party_panel.gd").new()
	_tree.root.add_child(panel)
	panel.set_process(false)  # hover follows the real mouse; drive open() directly instead
	party.add_member(PartyMemberData.new(&"rook", "Rook", _stats()))
	_check(panel._plate_labels[0].text == "Estragon" and panel._plate_labels[1].text == "Rook", "slots fill in join order")
	_check(panel._plate_labels[2].text == "" and not panel.is_slot_filled(2), "empty slot has no name")
	panel.open(2)
	_check(panel.open_slot() == -1, "an empty slot doesn't open")
	panel.open(1)
	_check(panel.open_slot() == 1 and panel._boxes[1].visible, "hovering a member opens their box")
	_check(panel._stat_labels[1][0].text == "HP: 20/20", "box shows the member's HP, got %s" % panel._stat_labels[1][0].text)
	_check(panel._portraits[1].texture == null, "no portrait yet = empty frame, nothing made up")
	var face := ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8))
	party.members[1].portrait = face
	panel.refresh()
	_check(panel._portraits[1].texture == face, "a member's portrait shows in their box")
	panel.close(false)
	_check(panel.open_slot() == -1 and not panel._boxes[1].visible, "closing hides the box")
	panel.free()
	party.reset()


func _test_talk_ignored_outside_exploration() -> void:
	var runner := _tree.current_scene.get_node("DialogueRunner")
	gm.change_state(gm.State.COMBAT)
	runner.request_talk(&"rook")
	_check(gm.current_state == gm.State.COMBAT, "talk request ignored mid-fight")
	gm.change_state(gm.State.EXPLORATION)


## Queued lines play in order through the dialogue box: continue, a choice that queues more, then recruit.
func _test_dialogue_queue() -> void:
	party.reset()
	var runner := _tree.current_scene.get_node("DialogueRunner")
	var box: Control = _tree.current_scene.get_node("UI/DialogueBox")
	var lines: Array = []
	var on_line := func(line: Dictionary) -> void: lines.append(line)
	bus.dialogue_line.connect(on_line)
	var ran := []
	runner.talk_to(&"rook")
	runner.say("Rook", "Hi.")
	runner.run(func() -> void: ran.append(true))
	runner.ask("Rook", "Join?", [
		["Yes", runner.recruit],
		["Say that again", func() -> void: runner.say("Rook", "I said: join?")],
	])
	_check(runner.play(), "play starts a queued conversation")
	_check(gm.current_state == gm.State.DIALOGUE and box.visible, "playing opens the dialogue box")
	_check(lines.size() == 1 and lines[0]["text"] == "Hi." and lines[0]["choices"].is_empty(), "first line has no choices")
	_check(box._choice_labels[0].text == "Continue" and not box._choice_labels[1].visible, "a line with no choices shows Continue")
	box.confirm()
	_check(ran.size() == 1, "queued code runs between lines")
	var line: Dictionary = runner.current_line()
	_check(line["text"] == "Join?" and line["choices"].size() == 2, "Continue moves to the next queued line")
	_check(box._name.text == "Rook" and box._choice_labels[1].text == "Say that again", "the box shows the speaker and choices")
	box._select(1)
	box.confirm()
	_check(runner.current_line()["text"] == "I said: join?", "a choice can queue more lines")
	box.confirm()
	_check(gm.current_state == gm.State.EXPLORATION and not box.visible, "the talk ends when the queue runs out")
	_check(party.members.size() == 1, "nobody joins unless you pick recruit")

	bus.dialogue_line.disconnect(on_line)
	party.reset()


## NPC conversations come from dialogue/<id>.json, with goto between sections and do-actions.
func _test_dialogue_files() -> void:
	party.reset()
	var runner := _tree.current_scene.get_node("DialogueRunner")
	runner.request_talk(&"rook")
	_check(runner.current_line()["speaker"] == "Rook" and runner.current_line()["text"].begins_with("Easy."),
			"request_talk plays dialogue/rook.json from its start section")
	runner.advance()
	_check(runner.current_line()["choices"] == ["Yeah, join me", "Who are you?"], "choices come from the file")
	runner.choose(1)
	_check(runner.current_line()["text"].begins_with("Name's Rook"), "goto jumps to another section")
	runner.advance()
	runner.choose(0)
	_check(runner.current_line()["text"] == "Good. Stay out of my line of fire.", "a choice can goto a section that keeps talking")
	runner.advance()
	_check(gm.current_state == gm.State.EXPLORATION and party.members.size() == 2, "do: recruit adds them, then the talk ends")

	runner.request_talk(&"mira")
	runner.advance()
	runner.choose(1)
	_check(gm.current_state == gm.State.EXPLORATION and party.members.size() == 2, "do: leave ends the talk without recruiting")

	runner.request_talk(&"vella")
	_check(runner.current_line()["text"].begins_with("Another one lost"), "an NPC without a file uses dialogue/default.json")
	runner.choose_recruit()
	party.reset()


## Every character is one file in entities/characters/: name, portrait, class sheet.
func _test_character_definitions() -> void:
	for id in [&"hero", &"rook", &"mira", &"slime", &"boss"]:
		var character := CharacterDefinition.find(id)
		_check(character != null and character.id == id and character.stats != null and character.display_name != "",
				"entities/characters/%s.tres loads with a name and a class" % id)
	_check(CharacterDefinition.find(&"nobody") == null, "an unknown id has no definition")
	var rook := CharacterDefinition.find(&"rook").create_member()
	_check(rook.display_name == "Rook" and rook.hp == rook.max_hp and rook.portrait == CharacterDefinition.find(&"rook").portrait,
			"create_member builds a fresh unit with the character's portrait")
	party.reset()
	_check(party.members[0].id == &"hero" and party.members[0].stats == CharacterDefinition.find(&"hero").stats,
			"the starting party comes from hero.tres")


## Each state picks its track, a boss encounter gets the boss track, and pause / dialogue duck it.
func _test_music_follows_state() -> void:
	var audio := _tree.root.get_node("AudioManager")
	var states := {
		gm.State.MAIN_MENU: &"menu", gm.State.EXPLORATION: &"exploration", gm.State.DIALOGUE: &"exploration",
		gm.State.COMBAT: &"combat", gm.State.VICTORY: &"victory", gm.State.GAME_OVER: &"game_over",
	}
	audio._on_encounter_started({})
	for state in states:
		_check(audio.track_for_state(state) == states[state], "%s plays %s" % [gm.State.keys()[state], states[state]])
	for key in [&"menu", &"exploration", &"combat", &"boss", &"victory", &"game_over"]:
		_check(ResourceLoader.exists("res://audio/music/%s.ogg" % key), "audio/music/%s.ogg is in the project" % key)
	audio._on_encounter_started({"is_boss": true})
	_check(audio.track_for_state(gm.State.COMBAT) == &"boss", "a boss encounter plays the boss track")
	audio._on_encounter_started({"is_boss": false})
	_check(audio.track_for_state(gm.State.COMBAT) == &"combat", "a regular encounter plays the combat track")
	audio._on_state_changed(gm.State.PAUSE)
	_check(audio.current_level_db() < 0.0, "pause ducks the music")
	audio._on_state_changed(gm.State.DIALOGUE)
	_check(audio.current_level_db() < 0.0 and audio.current_track() == &"exploration", "dialogue keeps exploration, ducked")
	audio._on_state_changed(gm.State.EXPLORATION)
	_check(is_zero_approx(audio.current_level_db()), "exploring brings the music back up")
	audio._on_state_changed(gm.current_state)


func _test_pause_mid_fight_resumes() -> void:
	bus.encounter_started.emit({})
	await _tree.create_timer(0.3).timeout
	gm.request_pause()
	var combat := _tree.current_scene.get_node("Combat")
	var fighters := combat.get_child_count()
	var hp_paused: int = party.members[0].hp
	await _tree.create_timer(0.6).timeout
	_check(fighters > 0 and combat.get_child_count() == fighters, "fighters survive pause")
	_check(party.members[0].hp == hp_paused, "no turns run while paused")
	gm.resume_from_pause()
	_check(gm.current_state == gm.State.COMBAT, "resume returns to combat")
	_check(await _wait_until_not_combat(), "fight finishes after resume (no soft-lock)")
	if gm.current_state == gm.State.GAME_OVER:
		_tree.current_scene.request_retry()
		await _wait_until_not_combat()
	party.heal_party_after_combat()


func _test_retry_refights_same_enemy() -> void:
	var hp_before: int = party.members[0].hp
	var dungeon: DungeonData = gm.current_dungeon
	bus.encounter_started.emit(_ogre())
	await _wait_until_not_combat()
	_check(gm.current_state == gm.State.GAME_OVER, "hero loses to ogre")
	_check(party.members[0].hp == 0 and party._snapshot[0].hp == hp_before, "the fight snapshots HP as it started, for retry")
	_tree.current_scene.request_retry()
	await _tree.process_frame
	var enemies: Array = _tree.current_scene.get_node("Combat")._enemies
	_check(enemies.size() == 1 and enemies[0].data.display_name == "Ogre", "retry re-fights the ogre")
	_check(gm.current_dungeon == dungeon, "retry keeps the current dungeon")


func _wait_until_not_combat() -> bool:
	for i in 200:
		if gm.current_state != gm.State.COMBAT:
			return true
		await _tree.create_timer(0.05).timeout
	return false


func _test_menus_follow_state() -> void:
	await _wait_until_not_combat()  # the retried ogre fight ends in GAME_OVER
	var menus := _tree.current_scene.get_node("UI/Menus")
	_check(menus.get_node("GameOverMenu").visible, "game over menu shows on GAME_OVER")
	_check(not menus.get_node("PauseMenu").visible, "pause menu hidden on GAME_OVER")
	var esc := InputEventAction.new()
	esc.action = &"pause"
	esc.pressed = true
	_tree.current_scene.get_node("InputController")._unhandled_input(esc)
	_check(gm.current_state == gm.State.GAME_OVER, "Esc does nothing on game over")


func _test_restart_game() -> void:
	party.members[0].hp = 3
	var old_dungeon: DungeonData = gm.current_dungeon
	var old_main := _tree.current_scene
	var restart := old_main.get_node("UI/Menus/GameOverMenu/VBox/Restart") as Button
	restart.pressed.emit()
	_check(gm.current_dungeon == null, "restart clears the old dungeon immediately")
	await _tree.process_frame
	await _tree.process_frame
	_check(_tree.current_scene != old_main and _tree.current_scene.name == "Main", "restart reloads main scene")
	_check(party.members.size() == 1 and party.members[0].hp == party.members[0].max_hp, "restart resets the party")
	var menus := _tree.current_scene.get_node("UI/Menus")
	_check(not menus.get_node("GameOverMenu").visible, "game over menu hidden after restart")
	await _check_main_menu_and_start()
	_check(old_dungeon != null and gm.current_dungeon != null and gm.current_dungeon != old_dungeon
		and gm.current_dungeon.seed_value != old_dungeon.seed_value,
		"restart loads a fresh dungeon with a different seed")
	# The reload built a fresh `Combat` on the scene's own defaults.
	_let_the_ai_play_the_party()


func _check_main_menu_and_start() -> void:
	var main := _tree.current_scene
	var panel := main.get_node("UI/Menus/MainMenu") as Control
	_check(gm.current_state == gm.State.MAIN_MENU and panel.visible, "main menu is active")
	_check(not main.get_node("World").visible and not main.get_node("Combat").visible,
		"world and combat are hidden at the main menu")
	var start := panel.get_node("Box/VBox/Start") as Button
	start.pressed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while gm.current_state == gm.State.MAIN_MENU and Time.get_ticks_msec() < deadline:
		await _tree.process_frame
	_check(gm.current_state == gm.State.EXPLORATION and not panel.visible,
		"Start hides the main menu and enters exploration")
	_check(main.get_node("World").visible, "world is visible after Start")


func _test_player_turn_api() -> void:
	var combat := _tree.current_scene.get_node("Combat")
	combat.auto_play_party = false
	bus.encounter_started.emit({"enemies": [{"id": &"dummy", "name": "Dummy", "stats": _stats(999)}]})
	for i in 100:
		if combat.current_actor != null and combat.current_actor.is_player_side:
			break
		await _tree.create_timer(0.05).timeout
	var hero: Character = combat.current_actor
	_check(hero != null and hero.is_player_side, "combat waits on the player's turn")
	if hero == null:
		return
	var dummy: Character = combat._enemies[0]
	var start := hero.cell
	# Use a two-step approach along the party's row, clear of the cover pillar.
	var attack_cell := start + Vector2i(2, 0)
	dummy.cell = attack_cell + Vector2i.RIGHT
	_check(not combat.use_ability(SWORD, dummy), "out-of-range attack refused")
	_check(combat.turn_status(hero) == combat.TurnStatus.IN_PROGRESS, "the acting fighter shows in progress")
	_check(combat.turn_order().has(hero) and combat.turn_order().has(dummy), "turn order lists both fighters")
	var walkable_targets: Array[Character] = combat.approach_targets_for(SWORD)
	_check(combat.why_not(SWORD) == "" and combat.targets_for(SWORD).is_empty()
			and walkable_targets.size() == 1 and walkable_targets[0] == dummy,
			"sword stays usable while the enemy is a walk away, got '%s'" % combat.why_not(SWORD))
	var reach: Dictionary = combat.reachable_cells()
	_check(reach.has(attack_cell) and not reach.has(start) and not reach.has(dummy.cell),
			"move range covers open cells but not your own or the enemy's")
	_check(combat.move_current(start + Vector2i(1, 0)) and combat.can_undo_move(), "a move can be undone")
	_check(combat.undo_move() and hero.cell == start and hero.moves_left == hero.data.move_range,
			"undo puts you back and refunds the steps")
	_check(combat.move_current(attack_cell) and hero.moves_left == hero.data.move_range - 2,
			"spend two steps to move next to the enemy")
	_check(combat.targets_for(SWORD).size() == 1 and combat.targets_for(SWORD)[0] == dummy, "sword targets the adjacent enemy")
	var hp_before := dummy.data.hp
	_check(combat.use_ability(SWORD, dummy) and dummy.data.hp < hp_before, "attack after moving")
	_check(not combat.use_ability(SWORD, dummy), "second attack refused")
	_check(not combat.can_undo_move(), "moves before an attack are locked in")
	_check(combat.why_not(SWORD) == "No action left", "sword greyed out after attacking")
	var potion_targets: Array = combat.targets_for(POTION)
	_check(combat.why_not(POTION) == "" and potion_targets.size() == 1 and potion_targets[0] == hero,
			"potion still usable on yourself as the bonus action")
	await _tree.create_timer(0.5).timeout
	_check(combat.current_actor == hero, "turn holds until end_turn")
	combat.end_turn()
	await _tree.create_timer(0.1).timeout
	_check(combat.current_actor != hero, "end_turn passes the turn")
	_check(combat.turn_status(hero) != combat.TurnStatus.IN_PROGRESS, "a finished turn no longer shows in progress")
	gm.change_state(gm.State.EXPLORATION)
	await _tree.process_frame
	var left := combat.get_children().filter(func(child: Node) -> bool: return child is Character)
	_check(not combat._running and left.is_empty(), "leaving combat mid-fight stops the battle and frees its fighters")
	combat.auto_play_party = true


## An armed melee attack on an enemy a walk away walks up and swings, in one call
func _test_walk_into_melee_range() -> void:
	var combat := _tree.current_scene.get_node("Combat")
	combat.auto_play_party = false
	bus.encounter_started.emit({"enemies": [{"id": &"dummy", "name": "Dummy", "stats": _stats(999)}]})
	for i in 100:
		if combat.current_actor != null and combat.current_actor.is_player_side:
			break
		await _tree.create_timer(0.05).timeout
	var hero: Character = combat.current_actor
	_check(hero != null and hero.is_player_side, "walk-in: combat waits on the player's turn")
	if hero == null:
		return
	var dummy: Character = combat._enemies[0]
	var start := hero.cell
	# Along the party's row, clear of the cover pillar, as in _test_player_turn_api
	var attack_cell := start + Vector2i(2, 0)
	dummy.cell = attack_cell + Vector2i.RIGHT
	var hp_before := dummy.data.hp
	var short_shot := AbilityData.new()
	short_shot.max_range = 2
	_check(not combat.walk_and_use(short_shot, dummy) and hero.cell == start and hero.has_action,
			"walk-in: a ranged ability out of range still refuses, with nothing moved or spent")
	var moves := hero.moves_left
	hero.moves_left = 1
	_check(combat.approach_cell(SWORD, dummy) == null and not combat.walk_and_use(SWORD, dummy)
			and hero.cell == start and hero.has_action and hero.moves_left == 1,
			"walk-in: an enemy beyond walking range refuses, with nothing moved or spent")
	hero.moves_left = moves
	_check(combat.approach_cell(SWORD, dummy) == attack_cell,
			"walk-in: the attack is made from the cell with the fewest steps")
	_check(combat.walk_and_use(SWORD, dummy) and hero.cell == attack_cell
			and hero.moves_left == moves - 2 and not hero.has_action and dummy.data.hp < hp_before,
			"walk-in: a melee attack a walk away moves next to the enemy and lands")
	combat.end_turn()
	gm.change_state(gm.State.EXPLORATION)
	await _tree.process_frame
	combat.auto_play_party = true


## A share of XP levels a member up and owes a pick, a late recruit catches up, and a retry's snapshot carries all of it
## Synchronous and reset at the end, so the level-up picker's deferred check finds nothing owed
func _test_xp_and_level_ups() -> void:
	party.reset()
	party.add_member(PartyMemberData.new(&"rook", "Rook", _stats()))
	var hero: PartyMemberData = party.members[0]
	party.award_xp(2 * party.LEVEL_XP[1])
	_check(hero.xp == party.LEVEL_XP[1] and hero.level == 2 and hero.picks_owed == 1,
			"XP is split between members, and reaching the threshold levels up and owes a pick")
	party.add_member(PartyMemberData.new(&"late", "Late", _stats()))
	var late: PartyMemberData = party.members[2]
	_check(late.xp == floori(party.LEVEL_XP[1] * party.RECRUIT_XP_SHARE) and late.level == 1 and late.picks_owed == 0,
			"a recruit joins with only a quarter of the party's lowest XP")
	for member in party.members:
		member.xp = 4 * party.LEVEL_XP[1]
	party.add_member(PartyMemberData.new(&"later", "Later", _stats()))
	var later: PartyMemberData = party.members[3]
	_check(later.xp == party.LEVEL_XP[1] and later.level == 2 and later.picks_owed == 1,
			"and owes a pick for any level that quarter reaches")
	party.members.resize(2)
	party.take_snapshot()
	hero.xp += 100
	hero.level = 4
	party.restore_snapshot()
	_check(party.members[0].level == 2 and party.members[0].picks_owed == 1,
			"a retry restores the level and the owed pick")
	party.reset()


## The same run, member and pick offer the same cards, a taken ability joins the loadout with its uses,
## and a feat pick in a pool with no feats offers abilities instead of nothing
func _test_level_up_offers() -> void:
	var stats := _stats()
	for i in 5:
		var unlock := Unlockable.new()
		unlock.ability = AbilityData.new()
		unlock.ability.id = StringName("skill_%d" % i)
		unlock.uses = 2
		stats.pool.append(unlock)
	var member := PartyMemberData.new(&"probe", "Probe", stats)
	member.level = 3
	member.picks_owed = 2
	var first := LevelUpDraft.offers(member, LevelUpDraft.rng_for(member))
	var again := LevelUpDraft.offers(member, LevelUpDraft.rng_for(member))
	_check(first.size() == 3 and first == again, "the same run, member and pick offer the same three cards")
	var learned := first[0].ability
	LevelUpDraft.take(member, first[0])
	_check(member.abilities.has(learned) and member.picks_owed == 1, "a taken ability joins the loadout")
	_check(member.max_uses(learned) == 2 and member.uses_left[learned] == 2, "and brings its uses per dungeon")
	member.spend_use(learned)
	member.refill_uses()
	_check(member.uses_left[learned] == 2, "which a new dungeon refills")
	var feat_pick := LevelUpDraft.offers(member, LevelUpDraft.rng_for(member))
	_check(feat_pick.size() == 3 and not feat_pick.any(func(u: Unlockable) -> bool: return u.ability == learned),
			"the level-3 pick offers abilities while the pool has no feats, never one already taken")
	_check(stats.abilities.size() == 2, "learning never changes the shared class sheet")


## A wall stops an area's spread: a cross aimed beside a wall doesn't reach the fighter behind it
func _test_area_blocked_by_walls() -> void:
	var world_grid: GridModel = pathfinder.get_grid()
	var grid := GridModel.new(Rect2i(0, 0, 7, 3))
	grid.set_terrain(Vector2i(3, 1), TileType.Id.WALL)
	pathfinder.set_grid(grid)
	var mage := _fighter("Mage", Vector2i(0, 1))
	var beside := _fighter("Beside", Vector2i(2, 0))
	var behind := _fighter("Behind", Vector2i(4, 1))
	var near := _fighter("Near", Vector2i(1, 1))
	for foe in [beside, behind, near]:
		foe.is_player_side = false
	var lance: AbilityData = load("res://combat/abilities/lightning_lance.tres")
	_check(lance.area_covers(Vector2i(2, 1), Vector2i(4, 1)), "the cross's footprint alone reaches past the wall")
	_check(not lance.area_reaches(Vector2i(2, 1), Vector2i(4, 1), pathfinder), "but the wall stops the spread")
	var everyone: Array[Character] = [mage, beside, behind, near]
	mage.start_turn()
	var command = AbilityCommandScript.new(mage, null, lance, Vector2i(2, 1), everyone)
	var caught: Array[Character] = command._area_targets(Vector2i(2, 1))
	_check(caught.has(beside) and caught.has(near) and not caught.has(behind),
			"Lightning Lance beside a wall hits the enemies on its side, not the one behind it")
	pathfinder.set_grid(world_grid)
	for fighter in everyone:
		fighter.free()


## Ray of Frost slows. A second one on the Slowed target shatters it: stunned, and the Slow gone
func _test_shatter() -> void:
	var mage := _fighter("Mage", Vector2i(0, 0))
	var dummy := _fighter("Dummy", Vector2i(0, 1), 100)
	dummy.is_player_side = false
	mage.data.feats.append(load("res://combat/feats/shatter.tres"))
	var frost: AbilityData = load("res://combat/abilities/ray_of_frost.tres")
	mage.start_turn()
	AbilityCommandScript.new(mage, dummy, frost).execute()
	_check(dummy.has_status(&"slow") and not dummy.is_stunned(), "Ray of Frost slows, and Shatter waits for a Slowed target")
	mage.start_turn()
	AbilityCommandScript.new(mage, dummy, frost).execute()
	_check(dummy.is_stunned() and not dummy.has_status(&"slow"), "a second Ray of Frost shatters it: stunned, no longer Slowed")
	mage.free()
	dummy.free()


## Momentum refunds the bonus action once a turn, Juggernaut adds the walk, Splinter splashes with the
## hit, and Riposte strikes back at a melee attacker
func _test_feat_hooks() -> void:
	var hero := _fighter("Hero", Vector2i(0, 0))
	var foe := _fighter("Foe", Vector2i(0, 1), 100)
	var other := _fighter("Other", Vector2i(1, 1), 100)
	for f in [foe, other]:
		f.is_player_side = false
	var everyone: Array[Character] = [hero, foe, other]

	hero.data.feats.append(load("res://combat/feats/momentum.tres"))
	hero.start_turn()
	hero.has_bonus_action = false
	foe.data.hp = 1
	AbilityCommandScript.new(hero, foe, SWORD, null, everyone).execute()
	_check(foe.is_knocked_out() and hero.has_bonus_action, "Momentum: a knockout gives back the bonus action")
	hero.has_bonus_action = false
	other.data.hp = 1
	hero.has_action = true
	other.cell = Vector2i(1, 0)
	AbilityCommandScript.new(hero, other, SWORD, null, everyone).execute()
	_check(other.is_knocked_out() and not hero.has_bonus_action, "but only once a turn")
	hero.data.feats.clear()

	foe.data.hp = 100
	other.data.hp = 100
	other.cell = Vector2i(1, 1)
	hero.data.feats.append(load("res://combat/feats/juggernaut.tres"))
	hero.start_turn()
	hero.moves_left -= 4
	var before := foe.data.hp
	var swing = AbilityCommandScript.new(hero, foe, SWORD, null, everyone)
	swing.execute()
	_check(before - foe.data.hp == foe.damage_from(swing.roll.total + 2), "Juggernaut: 4 cells walked add 2 to a melee hit")
	hero.data.feats.clear()

	var bow: AbilityData = load("res://combat/abilities/bow.tres")
	hero.data.feats.append(load("res://combat/feats/splinter.tres"))
	hero.cell = Vector2i(0, -3)
	hero.start_turn()
	# Open floor, since the Bow needs a clear line and the world grid has walls here
	var world_grid: GridModel = pathfinder.get_grid()
	pathfinder.set_grid(GridModel.new(Rect2i(-2, -4, 5, 7)))
	var side := []
	var on_side := func(_actor: Node, impacts: Array) -> void: side.append_array(impacts)
	bus.ability_side_impacts.connect(on_side)
	var other_before := other.data.hp
	AbilityCommandScript.new(hero, foe, bow, null, everyone).execute()
	bus.ability_side_impacts.disconnect(on_side)
	pathfinder.set_grid(world_grid)
	_check(other.data.hp < other_before, "Splinter: a Bow hit splashes onto the enemy beside the target")
	_check(side.size() == 1 and side[0]["target"] == other and side[0]["amount"] == other_before - other.data.hp,
			"and hands the splash to the animator as a side impact of that shot")
	hero.data.feats.clear()

	hero.cell = Vector2i(0, 0)
	hero.data.feats.append(load("res://combat/feats/riposte.tres"))
	foe.start_turn()
	var foe_before := foe.data.hp
	AbilityCommandScript.new(foe, hero, SWORD, null, everyone).execute()
	_check(foe.data.hp < foe_before, "Riposte: a melee hit on the owner is struck back")
	foe_before = foe.data.hp
	foe.start_turn()
	AbilityCommandScript.new(foe, hero, SWORD, null, everyone).execute()
	_check(foe.data.hp == foe_before, "but only once between the owner's turns")
	for f in everyone:
		f.free()
