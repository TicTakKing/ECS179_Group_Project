extends Node
## Runs dialogue from a FIFO queue. Outcomes: recruit or fight.
## UI should call request_talk / choose_recruit / choose_fight (no debug keys here).

const OUTCOME_RECRUIT := &"recruit"
const OUTCOME_COMBAT := &"combat"
const DialogueQueueScript := preload("res://common/scripts/dialogue_queue.gd")
const ARCHER := preload("res://entities/stats/archer.tres")
const MAGE := preload("res://entities/stats/mage.tres")

var _queue = DialogueQueueScript.new()
var _active_npc_id: StringName = &""
var _pending_member: PartyMemberData = null


func _ready() -> void:
	EventBus.dialogue_started.connect(_on_dialogue_started)
	EventBus.dialogue_finished.connect(_on_dialogue_finished)


## Public API — exploration NPC triggers call this (or emit dialogue_started).
func request_talk(npc_id: StringName) -> void:
	_queue.enqueue(npc_id)
	_pump()


func choose_recruit() -> void:
	if GameManager.is_state(GameManager.State.DIALOGUE):
		EventBus.dialogue_finished.emit(OUTCOME_RECRUIT)


func choose_fight() -> void:
	if GameManager.is_state(GameManager.State.DIALOGUE):
		EventBus.dialogue_finished.emit(OUTCOME_COMBAT)


func _pump() -> void:
	if _queue.busy or not _queue.has_pending():
		return
	if not GameManager.is_state(GameManager.State.EXPLORATION):
		return
	var npc_id: StringName = _queue.pop_next()
	EventBus.dialogue_started.emit(npc_id)


func _on_dialogue_started(npc_id: StringName) -> void:
	if not GameManager.change_state(GameManager.State.DIALOGUE):
		return
	_queue.busy = true
	_active_npc_id = npc_id
	_pending_member = _member_for_npc(npc_id)
	print("[Dialogue] talking to %s" % String(npc_id))


func _on_dialogue_finished(outcome: StringName) -> void:
	if not GameManager.is_state(GameManager.State.DIALOGUE):
		return

	match outcome:
		OUTCOME_RECRUIT:
			if _pending_member != null:
				PartyManager.add_member(_pending_member)
				print(
					"[Dialogue] recruited %s | party size=%d"
					% [_pending_member.display_name, PartyManager.members.size()]
				)
			GameManager.change_state(GameManager.State.EXPLORATION)
		OUTCOME_COMBAT:
			print("[Dialogue] %s turns hostile" % String(_active_npc_id))
			# A hostile NPC fights with the same archetype it would have joined as
			EventBus.encounter_started.emit({
				"enemies": [{
					"id": _active_npc_id,
					"name": _pending_member.display_name if _pending_member else "NPC",
					"stats": _pending_member.stats if _pending_member else ARCHER,
				}]
			})
		_:
			push_error("DialogueRunner: unknown outcome '%s'" % String(outcome))
			GameManager.change_state(GameManager.State.EXPLORATION)

	_active_npc_id = &""
	_pending_member = null
	_queue.busy = false
	_pump()


func _member_for_npc(npc_id: StringName) -> PartyMemberData:
	match npc_id:
		&"rook":
			return PartyMemberData.new(&"rook", "Rook", ARCHER)
		_:
			return PartyMemberData.new(npc_id, String(npc_id).capitalize(), MAGE)
