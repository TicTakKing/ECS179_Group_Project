extends Node
## Singleton party roster.

## The main character, first in the party. Edit entities/characters/hero.tres to change them.
const HERO := preload("res://entities/characters/hero.tres")

var members: Array[PartyMemberData] = []
var _snapshot: Array[PartyMemberData] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.dungeon_loaded.connect(_on_dungeon_loaded)
	reset()


## Back to the starting party (new game).
func reset() -> void:
	members.clear()
	_snapshot.clear()
	add_member(HERO.create_member())


func add_member(member: PartyMemberData) -> void:
	for existing in members:
		if existing.id == member.id:
			push_warning("PartyManager: member '%s' already in party" % String(member.id))
			return
	members.append(member)
	EventBus.party_changed.emit()


func heal_party_after_combat() -> void:
	for member in members:
		member.heal_full()
	EventBus.party_changed.emit()


func take_snapshot() -> void:
	_snapshot.clear()
	for member in members:
		_snapshot.append(member.duplicate_data())


func restore_snapshot() -> void:
	if _snapshot.is_empty():
		push_error("PartyManager: no snapshot to restore")
		return
	members.clear()
	for member in _snapshot:
		members.append(member.duplicate_data())
	EventBus.party_changed.emit()


func has_snapshot() -> bool:
	return not _snapshot.is_empty()


## A fresh dungeon, from the start or down the stairs, restocks every limited ability
func _on_dungeon_loaded(_dungeon_data: Resource) -> void:
	for member in members:
		member.refill_uses()
	EventBus.party_changed.emit()
