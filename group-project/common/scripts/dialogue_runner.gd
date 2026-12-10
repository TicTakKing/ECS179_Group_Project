extends Node
## Dialogue queue (same idea as the ElkSong cutscene queue / aegis StoryDirector):
## queue lines, questions and code to run, then play() them in order. The dialogue box shows each
## step and calls advance() / choose(). When the queue runs out the talk ends and the game goes
## back to exploring.
##
##   runner.say("Rook", "Another one lost down here?")
##   runner.ask("Rook", "Want me to tag along?", [
##       ["Yeah, join me", runner.recruit],
##       ["Tell me more", func(): runner.say("Rook", "I know these halls.")],
##       ["No", runner.fight],
##   ])
##   runner.play()
##
## A choice's function runs when it's picked, and can queue more lines (they play next).
##
## NPC conversations live in dialogue/<npc_id>.json instead of code; request_talk loads them into
## this same queue. See dialogue/README.md for the format.

const ARCHER := preload("res://entities/stats/archer.tres")
const MAGE := preload("res://entities/stats/mage.tres")
const OUTCOME_RECRUIT := &"recruit"
const OUTCOME_COMBAT := &"combat"
const OUTCOME_LEAVE := &"leave"
## One file per NPC, same id as their character file. NPCs without one use DEFAULT_DIALOGUE.
const DIALOGUE_FILE := "res://dialogue/%s.json"
const DEFAULT_DIALOGUE := "res://dialogue/default.json"
## The dialogue box has room for two choices on its row.
const MAX_CHOICES := 2

var _queue: Array[Dictionary] = []
var _current: Dictionary = {}
## Who the talk is with: the NPC that recruit() adds and fight() fights.
var _npc_id: StringName = &""
var _npc: PartyMemberData = null
var _outcome: StringName = OUTCOME_LEAVE
## The loaded dialogue file's sections, for "goto".
var _sections: Dictionary = {}
var _file := ""
## True from play() until the talk ends, so ending twice is harmless.
var _active := false
var _allow_combat := true
## Turns fight()'s payload into one placed on the dungeon. WorldEntities sets it; with none
## (tests, debug keys) the fight plays in the arena.
var encounter_placer: Callable


# -- queueing ----------------------------------------------------------------------------

## Queues a line with no choices (the box shows "Continue").
func say(speaker: String, text: String) -> void:
	_queue.append({"speaker": speaker, "text": text, "options": []})


## Queues a line with choices: options is [[label, function or null], ...].
func ask(speaker: String, text: String, options: Array) -> void:
	if options.size() > MAX_CHOICES:
		push_error("DialogueRunner: \"%s\" has %d choices, the box fits %d" % [text, options.size(), MAX_CHOICES])
		options = options.slice(0, MAX_CHOICES)
	_queue.append({"speaker": speaker, "text": text, "options": options})


## Queues code to run at this point in the conversation (between lines).
func run(function: Callable) -> void:
	_queue.append({"run": function})


## Starts showing the queue. Only from exploring, so a talk can't start mid-fight.
func play() -> bool:
	if _queue.is_empty() or not GameManager.change_state(GameManager.State.DIALOGUE):
		_queue.clear()
		return false
	_outcome = OUTCOME_LEAVE
	_active = true
	EventBus.dialogue_started.emit(_npc_id)
	_next()
	return true


## Talk to an NPC: loads dialogue/<npc_id>.json (or dialogue/default.json) into the queue and plays it.
## The NPC comes from entities/characters/<npc_id>.tres.
func request_talk(npc_id: StringName, allow_combat := true) -> void:
	if not GameManager.is_state(GameManager.State.EXPLORATION):
		return
	_allow_combat = allow_combat
	talk_to(npc_id)
	if queue_file(DIALOGUE_FILE % String(npc_id)) or queue_file(DEFAULT_DIALOGUE):
		play()


## Queues a dialogue file's "start" section. False if the file is missing or broken.
## Format: see dialogue/README.md.
func queue_file(path: String) -> bool:
	if not ResourceLoader.exists(path):
		return false
	var file := load(path) as JSON
	if file == null or not file.data is Dictionary or not file.data.has("start"):
		push_error("DialogueRunner: %s needs a \"start\" section" % path)
		return false
	_sections = file.data
	_file = path
	_queue_section("start")
	return true


## Sets who recruit() and fight() act on, without queueing anything.
func talk_to(npc_id: StringName) -> void:
	_npc_id = npc_id
	var character := CharacterDefinition.find(npc_id)
	if character:
		_npc = character.create_member(GameManager.is_endless())
	else:
		push_warning("DialogueRunner: no entities/characters/%s.tres, using a stand-in Mage" % String(npc_id))
		_npc = PartyMemberData.new(npc_id, String(npc_id).capitalize(), MAGE)


# -- playing -------------------------------------------------------------------------------

func is_talking() -> bool:
	return not _current.is_empty()


## The step on screen: { speaker, text, choices: Array[String], portrait }.
func current_line() -> Dictionary:
	if not is_talking():
		return {}
	var labels: Array[String] = []
	for option in _current["options"]:
		labels.append(String(option[0]))
	var speaker: String = _current["speaker"]
	return {"speaker": speaker, "text": _current["text"], "choices": labels, "portrait": _portrait_for(speaker)}


## Moves past a line with no choices.
func advance() -> void:
	if is_talking() and _current["options"].is_empty():
		_next()


## Picks a choice: runs its function, then plays whatever is queued next.
func choose(index: int) -> void:
	if not is_talking():
		return
	var options: Array = _current["options"]
	if index < 0 or index >= options.size():
		return
	var function = options[index][1] if options[index].size() > 1 else null
	if function is Callable:
		function.call()
	if is_talking():  # fight() ends the talk itself
		_next()


## The NPC joins the party. Use as a choice: ["Yeah, join me", runner.recruit].
func recruit() -> void:
	if _npc == null:
		return
	PartyManager.add_member(_npc)
	print("[Dialogue] recruited %s | party size=%d" % [_npc.display_name, PartyManager.members.size()])
	_outcome = OUTCOME_RECRUIT
	_npc = null


## The NPC attacks: ends the talk and starts a fight against them.
func fight() -> void:
	if not _allow_combat:
		_end()
		GameManager.change_state(GameManager.State.EXPLORATION)
		return
	var enemy := _npc
	var enemy_id := _npc_id
	var spec := {
		"id": enemy_id,
		"name": enemy.display_name if enemy else "NPC",
		"stats": enemy.stats if enemy else ARCHER,
		# Someone the party could have recruited, so defeating them is worth far more than a monster
		"xp": PartyManager.NPC_FIGHT_XP,
	}
	if enemy != null:
		var character := CharacterDefinition.find(enemy_id)
		if character != null:
			spec["character"] = character
	var payload := {"enemies": [spec]}
	if encounter_placer.is_valid():
		payload = encounter_placer.call(payload)
	_outcome = OUTCOME_COMBAT
	_end()
	print("[Dialogue] %s turns hostile" % String(enemy_id))
	EventBus.encounter_started.emit(payload)


## Ends the talk after the current line, back to exploring. Use as a choice: ["Bye", runner.leave].
func leave() -> void:
	_queue.clear()


## Shortcuts that skip the rest of the conversation (tests, debug keys).
func choose_recruit() -> void:
	if is_talking():
		recruit()
		_end()
		GameManager.change_state(GameManager.State.EXPLORATION)


func choose_fight() -> void:
	if is_talking():
		fight()


func _next() -> void:
	while not _queue.is_empty() and _queue[0].has("run"):
		_queue.pop_front()["run"].call()
		if not GameManager.is_state(GameManager.State.DIALOGUE):
			_end()
			return
	if _queue.is_empty():
		_end()
		GameManager.change_state(GameManager.State.EXPLORATION)
		return
	_current = _queue.pop_front()
	EventBus.dialogue_line.emit(current_line())


# -- dialogue files ------------------------------------------------------------------------

## Replaces whatever is still queued with a section of the loaded file.
func _goto(section: String) -> void:
	_queue.clear()
	_queue_section(section)


func _queue_section(section: String) -> void:
	if not _sections.has(section):
		push_error("DialogueRunner: %s has no section \"%s\"" % [_file, section])
		return
	for step in _sections[section]:
		if not step is Dictionary:
			continue
		var speaker := String(step.get("speaker", _npc.display_name if _npc else ""))
		if step.has("say"):
			say(speaker, String(step["say"]))
		elif step.has("ask"):
			var options: Array = []
			for choice in step.get("choices", []):
				options.append([String(choice.get("label", "...")), _action(choice)])
			ask(speaker, String(step["ask"]), options)
		elif step.has("do") or step.has("goto"):
			run(_action(step))


## What a choice or step does: "do" (recruit / fight / leave), then "goto" another section.
func _action(entry: Dictionary) -> Callable:
	var actions: Dictionary = {"recruit": recruit, "fight": fight, "leave": leave}
	var deed := String(entry.get("do", ""))
	var target := String(entry.get("goto", ""))
	if deed != "" and not actions.has(deed):
		push_error("DialogueRunner: %s uses unknown \"do\": \"%s\"" % [_file, deed])
	return func() -> void:
		if actions.has(deed):
			actions[deed].call()
		if target != "" and GameManager.is_state(GameManager.State.DIALOGUE):
			_goto(target)


## Clears the talk. Leaves the state to the caller (exploring after a talk, combat after fight()).
func _end() -> void:
	if not _active:
		_queue.clear()
		return
	_active = false
	_queue.clear()
	_current = {}
	_npc = null
	_npc_id = &""
	_sections = {}
	_allow_combat = true
	EventBus.dialogue_finished.emit(_outcome)


## The speaker's face: the NPC being talked to, or a party member with that name.
func _portrait_for(speaker: String) -> Texture2D:
	if _npc and _npc.display_name == speaker:
		return _npc.portrait
	for member in PartyManager.members:
		if member.display_name == speaker:
			return member.portrait
	return null
