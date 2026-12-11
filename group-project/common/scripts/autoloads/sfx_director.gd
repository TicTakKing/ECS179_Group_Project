extends Node
## Decides which sound effect each game event plays, and plays it through AudioManager.
## Flow events come off EventBus. Combat, dice, walking and buttons come off the nodes that
## time them on screen, which this connects to as they enter the tree, so a hit sounds on the
## frame the sword lands rather than when the rules resolve it.
## Every key is a file at res://audio/sfx/<key>.wav; credits are in res://audio/sfx/CREDITS.md.

## An ability's sounds by id: [start, impact], &"" for none. Abilities not listed fall back to
## sounds_for(), which reads what the ability does, so a new ability gets a sound without an entry.
const ABILITY_SOUNDS: Dictionary[StringName, Array] = {
	&"charge": [&"swing", &"bash"],
	&"shield_bash": [&"swing", &"bash"],
	&"slime_bash": [&"", &"bash"],
	&"fireball": [&"cast", &"explosion"],
	&"frost_nova": [&"cast", &"burst"],
	&"radiance": [&"cast", &"burst"],
	&"smite": [&"cast", &"burst"],
	&"gust_of_wind": [&"cast", &"burst"],
	&"poison_spray": [&"cast", &"poison"],
	&"spit": [&"", &"poison"],
	&"hunters_mark": [&"shoot", &"debuff"],
}

## Level of each key against the rest, in dB, set from each file's loudest 50 ms so the sounds match:
## hits and spells land together, the start of a swing or cast sits just under its hit, a knockout
## stands out, and anything heard many times a minute (steps, menus, dialogue) sits well below.
## No boost passes +5 dB, since the files peak at -6 dBFS.
const VOLUME_DB: Dictionary[StringName, float] = {
	&"swing": -2.5,
	&"shoot": -3.0,
	&"cast": -3.5,
	&"slash": 1.5,
	&"bash": 4.5,
	&"arrow_hit": 4.0,
	&"explosion": 0.5,
	&"burst": 3.5,
	&"zap": 4.5,
	&"poison": 5.0,
	&"debuff": 1.0,
	&"heal": -0.5,
	&"buff": -0.5,
	&"death_enemy": 5.0,
	&"death_ally": 5.0,
	&"stunned": -4.0,
	&"encounter": -0.5,
	&"xp": -1.5,
	&"level_up": 5.0,
	&"stairs": 3.0,
	&"pause_in": -2.0,
	&"pause_out": -2.0,
	&"turn": -6.0,
	&"dice_land": -1.0,
	&"dice_total": -4.0,
	&"ui_click": -3.0,
	&"ui_error": -4.0,
	&"ui_move": -10.0,
	&"dialogue": -10.0,
	&"step": -12.0,
}

## Keys whose pitch wanders a little on each play, so a repeated sound doesn't machine-gun
const JITTER: Dictionary[StringName, float] = {
	&"step": 0.1,
	&"swing": 0.08,
	&"slash": 0.08,
	&"bash": 0.08,
	&"shoot": 0.06,
	&"arrow_hit": 0.08,
	&"hurt": 0.08,
	&"dice_land": 0.12,
	&"ui_move": 0.04,
}

## A button with this meta set before it enters the tree makes no click, for tools like the sound board
const SILENT_META := &"sfx_silent"
## The level-up fanfare waits for the XP coins to finish, as both arrive the moment a fight is won
const LEVEL_UP_DELAY_SEC := 0.45
## Arrow keys and pad directions that move focus, so focus a script moves stays silent
const FOCUS_ACTIONS: Array[StringName] = [
	&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev",
]


## A floor has loaded this run, so the next one is a floor change
var _floor_loaded := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)
	EventBus.encounter_started.connect(func(_data: Dictionary) -> void: play(&"encounter"))
	EventBus.turn_started.connect(_on_turn_started)
	EventBus.turn_skipped.connect(func(_actor: Node) -> void: play(&"stunned"))
	EventBus.xp_awarded.connect(_on_xp_awarded)
	EventBus.level_up.connect(_on_level_up)
	EventBus.state_changed.connect(_on_state_changed)
	EventBus.dialogue_line.connect(func(_line: Dictionary) -> void: play(&"dialogue"))
	EventBus.dungeon_loaded.connect(_on_dungeon_loaded)


## Plays key at its own level and pitch spread
func play(key: StringName) -> void:
	if key.is_empty():
		return
	AudioManager.play_sfx(key, VOLUME_DB.get(key, 0.0), JITTER.get(key, 0.0))


## [start, impact] for ability: its ABILITY_SOUNDS entry, or read off what it does
static func sounds_for(ability: AbilityData) -> Array:
	if ability == null:
		return [&"", &""]
	if ABILITY_SOUNDS.has(ability.id):
		return ABILITY_SOUNDS[ability.id]
	if ability.teleports:
		return [&"teleport", &""]
	if ability.effect == AbilityData.Effect.HEAL:
		return [&"", &"heal"]
	if ability.effect == AbilityData.Effect.NONE:
		return [&"", &"buff"] if ability.target != AbilityData.Target.ENEMY else [&"cast", &"debuff"]
	if ability.is_melee() or ability.stat == CharacterStats.Stat.STRENGTH:
		return [&"swing", &"slash"]
	if ability.stat == CharacterStats.Stat.DEXTERITY:
		return [&"shoot", &"arrow_hit"]
	return [&"cast", &"zap"]


## Every key this can play, for the test that checks each one has a file
static func all_keys() -> Array[StringName]:
	var keys: Array[StringName] = [
		&"encounter", &"turn", &"stunned", &"xp", &"level_up", &"pause_in", &"pause_out",
		&"dialogue", &"stairs", &"step", &"ui_click", &"ui_move", &"ui_error",
		&"dice_land", &"dice_total", &"hurt", &"heal", &"death_enemy", &"death_ally",
		&"swing", &"slash", &"shoot", &"arrow_hit", &"cast", &"zap", &"buff", &"debuff", &"teleport",
	]
	for pair: Array in ABILITY_SOUNDS.values():
		for key: StringName in pair:
			if not key.is_empty() and key not in keys:
				keys.append(key)
	return keys


func _on_node_added(node: Node) -> void:
	if node is CombatAnimator:
		var animator := node as CombatAnimator
		animator.ability_started.connect(_on_ability_started)
		animator.ability_landed.connect(_on_ability_landed)
		animator.step_started.connect(func(_actor: Node) -> void: play(&"step"))
	elif node is HitFeedback:
		(node as HitFeedback).hit_shown.connect(_on_hit_shown)
	elif node is DiceOverlay:
		var dice := node as DiceOverlay
		dice.die_landed.connect(play.bind(&"dice_land"))
		dice.revealed.connect(func(_total: int) -> void: play(&"dice_total"))
	elif node is UnitMover:
		var mover := node as UnitMover
		mover.step_taken.connect(func(_unit: Node, _cell: Vector2i) -> void: play(&"step"))
		mover.notice_shown.connect(func(_cell: Vector2i, _message: String) -> void: play(&"ui_error"))
	elif node is BaseButton and not node.has_meta(SILENT_META):
		var button := node as BaseButton
		button.pressed.connect(play.bind(&"ui_click"))
		button.focus_entered.connect(_on_button_focused)


func _on_ability_started(_actor: Node, ability: AbilityData) -> void:
	play(sounds_for(ability)[0])


func _on_ability_landed(_actor: Node, ability: AbilityData) -> void:
	play(sounds_for(ability)[1])


## Deaths for both sides, plus the HP an ability didn't cause, like a poison or regen tick.
## An ability's own impact already sounded in _on_ability_landed
func _on_hit_shown(target: Character, _amount: int, is_heal: bool, lethal: bool, from_ability: bool) -> void:
	if lethal and not is_heal:
		play(&"death_ally" if target != null and target.is_player_side else &"death_enemy")
	elif not from_ability:
		play(&"heal" if is_heal else &"hurt")


func _on_turn_started(actor: Node) -> void:
	if actor is Character and (actor as Character).is_player_side:
		play(&"turn")


func _on_xp_awarded(share: int) -> void:
	if share > 0:
		play(&"xp")


func _on_level_up(_member: RefCounted, _level: int) -> void:
	get_tree().create_timer(LEVEL_UP_DELAY_SEC, true).timeout.connect(play.bind(&"level_up"))


func _on_state_changed(new_state: int) -> void:
	if new_state == GameManager.State.PAUSE:
		play(&"pause_in")
	elif GameManager.previous_state == GameManager.State.PAUSE:
		play(&"pause_out")


## A floor loading on top of another while exploring is the party going down the stairs.
## The first floor normally loads on the title screen, but can land after exploring starts
func _on_dungeon_loaded(_data: Resource) -> void:
	if _floor_loaded and GameManager.is_state(GameManager.State.EXPLORATION):
		play(&"stairs")
	_floor_loaded = true


func _on_button_focused() -> void:
	for action in FOCUS_ACTIONS:
		if Input.is_action_just_pressed(action):
			play(&"ui_move")
			return
