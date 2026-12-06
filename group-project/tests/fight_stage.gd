extends RefCounted
## Stages the fights fight_viewer.tscn and watch_fight.gd show, and turns combat's events into readable steps
## A step is a Dictionary whose "kind" is start, join, form, round, turn, move, ability or end, emitted on stepped
## Takes the EventBus and Main as arguments, so watch_fight.gd can load it in --script mode

signal stepped(step: Dictionary)

const MATCHUPS: Array[String] = ["Hero v monsters", "Party v monsters", "Party v boss", "Hero v boss"]

## Every fighter in the current fight by instance id: name, player, cell, hp, max_hp
var fighters: Dictionary[int, Dictionary] = {}
var _combat: Node
var _round := 0


## paced plays each turn out before the next, for watching, and off resolves at once for a printed log
func _init(bus: Node, main: Node, paced := true) -> void:
	_combat = main.get_node("Combat")
	_combat.pace_to_animations = paced
	# Run both sides through the AI regardless of the shipped scene settings.
	var hud := main.get_node_or_null(^"UI/CombatHud")
	if hud != null:
		hud.drive_player_turns = false
	_combat.auto_play_party = true
	bus.turn_started.connect(_on_turn_started)
	bus.fighter_moved.connect(_on_fighter_moved)
	bus.ability_used.connect(_on_ability_used)
	bus.ability_area_used.connect(_on_ability_area_used)
	bus.fighters_joined.connect(_on_fighters_joined)
	bus.form_changed.connect(_on_form_changed)
	bus.combat_ended.connect(func(won: bool) -> void: stepped.emit({"kind": "end", "won": won}))


## Forgets the last fight, so the next turn started records a fresh roster
func reset() -> void:
	fighters.clear()
	_round = 0


## Resets party to the Hero, adding Rook, Mira and Vella for the party matchups, index into MATCHUPS
static func set_party(index: int, party: Node) -> void:
	party.reset()
	if index == 1 or index == 2:
		party.add_member(CharacterDefinition.find(&"rook").create_member())
		party.add_member(CharacterDefinition.find(&"mira").create_member())
		party.add_member(CharacterDefinition.find(&"vella").create_member())


## The encounter_started payload for a matchup, index into MATCHUPS
static func encounter(index: int) -> Dictionary:
	if index >= 2:
		# The real boss fight, adds and all, but won as an ordinary fight so a run doesn't end on the victory screen
		var boss := EncounterData.boss_stub().to_dict()
		boss["is_boss"] = false
		return boss
	return {"enemies": [
		{"id": &"slime_1", "character": EncounterData.SLIME_CHARACTER},
		{"id": &"slime_2", "character": EncounterData.SLIME_CHARACTER},
	]}


## One log line for step
static func describe(step: Dictionary) -> String:
	match step.kind:
		"start":
			return "%s vs %s" % [", ".join(step.party), ", ".join(step.foes)]
		"join":
			return "== %s join the fight" % ", ".join(step.names)
		"form":
			return "== %s takes %s, hp %d/%d" % [step.name, step.form, step.hp, step.max_hp]
		"round":
			return "== Round %d" % step.round
		"turn":
			return "-- %s's turn, hp %d/%d" % [step.name, step.hp, step.max_hp]
		"move":
			return "%s walks %d to %s" % [step.name, step.path.size() - 1, step.path[-1]]
		"ability":
			var on: String = "" if step.target == step.who else " on %s" % step.target_name
			var effect: String = ", heals %d" if step.heal else " for %d"
			return ("%s uses %s%s" + effect + " (hp %d→%d)") % [
				step.name, step.ability, on, step.amount, step.hp_before, step.hp_after,
			]
		"end":
			return "== Party %s" % ("won" if step.won else "lost")
	return ""


func _on_turn_started(actor: Node) -> void:
	if fighters.is_empty():
		_record_roster()
	var id := actor.get_instance_id()
	if not fighters.has(id):
		return
	# Read HP here rather than trusting the last ability, since status effects tick just before the turn
	fighters[id].hp = actor.data.hp
	if _combat.round_number != _round:
		_round = _combat.round_number
		stepped.emit({"kind": "round", "round": _round})
	stepped.emit({"kind": "turn", "who": id, "name": fighters[id].name, "hp": actor.data.hp, "max_hp": actor.data.max_hp})


func _record_roster() -> void:
	var party: Array[String] = []
	var foes: Array[String] = []
	for child in _combat.get_children():
		if not child is Character or child.is_queued_for_deletion():
			continue
		var fighter: Character = child
		fighters[fighter.get_instance_id()] = _describe_fighter(fighter)
		(party if fighter.is_player_side else foes).append(String(fighter.name))
	stepped.emit({"kind": "start", "fighters": fighters.duplicate(true), "party": party, "foes": foes})


func _on_fighters_joined(joined: Array) -> void:
	if fighters.is_empty():
		return
	var added: Dictionary[int, Dictionary] = {}
	var names: Array[String] = []
	for raw: Variant in joined:
		var fighter: Character = raw as Character if is_instance_valid(raw) else null
		if fighter == null:
			continue
		added[fighter.get_instance_id()] = _describe_fighter(fighter)
		names.append(String(fighter.name))
	fighters.merge(added)
	stepped.emit({"kind": "join", "fighters": added.duplicate(true), "names": names})


func _on_form_changed(actor: Node, form: Resource) -> void:
	var id := actor.get_instance_id()
	if not fighters.has(id):
		return
	fighters[id].hp = actor.data.hp
	fighters[id].max_hp = actor.data.max_hp
	stepped.emit({
		"kind": "form",
		"who": id,
		"name": fighters[id].name,
		"form": form.display_name,
		"hp": actor.data.hp,
		"max_hp": actor.data.max_hp,
	})


func _describe_fighter(fighter: Character) -> Dictionary:
	return {
		"name": String(fighter.name),
		"player": fighter.is_player_side,
		"cell": fighter.cell,
		"hp": fighter.data.hp,
		"max_hp": fighter.data.max_hp,
	}


func _on_fighter_moved(actor: Node, path: Array[Vector2i]) -> void:
	var id := actor.get_instance_id()
	if not fighters.has(id):
		return
	fighters[id].cell = path[-1]
	stepped.emit({"kind": "move", "who": id, "name": fighters[id].name, "path": path.duplicate()})


func _on_ability_used(actor: Node, target: Node, ability: Resource, amount: int) -> void:
	var id := actor.get_instance_id()
	var target_id := target.get_instance_id()
	if not fighters.has(id) or not fighters.has(target_id):
		return
	var hp_before: int = fighters[target_id].hp
	fighters[target_id].hp = target.data.hp
	stepped.emit({
		"kind": "ability",
		"who": id,
		"name": fighters[id].name,
		"target": target_id,
		"target_name": fighters[target_id].name,
		"ability": ability.display_name,
		"heal": ability.effect == AbilityData.Effect.HEAL,
		"amount": amount,
		"hp_before": hp_before,
		"hp_after": target.data.hp,
	})


func _on_ability_area_used(actor: Node, _cell: Vector2i, ability: Resource, impacts: Array) -> void:
	for impact in impacts:
		_on_ability_used(actor, impact["target"], ability, impact["amount"])
