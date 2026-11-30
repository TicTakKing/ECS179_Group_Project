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

const ARCHER := preload("res://entities/stats/archer.tres")
const MAGE := preload("res://entities/stats/mage.tres")
const OUTCOME_RECRUIT := &"recruit"
const OUTCOME_COMBAT := &"combat"
const OUTCOME_LEAVE := &"leave"

var _queue: Array[Dictionary] = []
var _current: Dictionary = {}
## Who the talk is with: the NPC that recruit() adds and fight() fights.
var _npc_id: StringName = &""
var _npc: PartyMemberData = null
var _outcome: StringName = OUTCOME_LEAVE


# -- queueing ----------------------------------------------------------------------------

## Queues a line with no choices (the box shows "Continue").
func say(speaker: String, text: String) -> void:
	_queue.append({"speaker": speaker, "text": text, "options": []})


## Queues a line with choices: options is [[label, function or null], ...].
func ask(speaker: String, text: String, options: Array) -> void:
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
	EventBus.dialogue_started.emit(_npc_id)
	_next()
	return true


## Talk to an NPC from entities/characters/<npc_id>.tres: queues the default join-or-fight
## conversation and plays it. Queue your own lines first and call play() instead to customize.
func request_talk(npc_id: StringName) -> void:
	if not GameManager.is_state(GameManager.State.EXPLORATION):
		return
	talk_to(npc_id)
	var npc_name := _npc.display_name
	say(npc_name, "Another one lost down here? I could watch your back... if you're worth following.")
	ask(npc_name, "So, what'll it be?", [["Yeah, join me", recruit], ["I don't need you", fight]])
	play()


## Sets who recruit() and fight() act on, without queueing anything.
func talk_to(npc_id: StringName) -> void:
	_npc_id = npc_id
	var character := CharacterDefinition.find(npc_id)
	if character:
		_npc = character.create_member()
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
	var enemy := _npc
	var enemy_id := _npc_id
	_outcome = OUTCOME_COMBAT
	_end()
	print("[Dialogue] %s turns hostile" % String(enemy_id))
	EventBus.encounter_started.emit({
		"enemies": [{
			"id": enemy_id,
			"name": enemy.display_name if enemy else "NPC",
			"stats": enemy.stats if enemy else ARCHER,
		}]
	})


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


## Clears the talk. Leaves the state to the caller (exploring after a talk, combat after fight()).
func _end() -> void:
	_queue.clear()
	_current = {}
	_npc = null
	_npc_id = &""
	EventBus.dialogue_finished.emit(_outcome)


## The speaker's face: the NPC being talked to, or a party member with that name.
func _portrait_for(speaker: String) -> Texture2D:
	if _npc and _npc.display_name == speaker:
		return _npc.portrait
	for member in PartyManager.members:
		if member.display_name == speaker:
			return member.portrait
	return null
