extends RefCounted
## FIFO of NPC talks so overlapping triggers don't stomp the active dialogue.

var _pending: Array[StringName] = []
var busy: bool = false


func enqueue(npc_id: StringName) -> void:
	_pending.append(npc_id)


func has_pending() -> bool:
	return not _pending.is_empty()


func pop_next() -> StringName:
	if _pending.is_empty():
		return &""
	return _pending.pop_front()


func clear() -> void:
	_pending.clear()
	busy = false
