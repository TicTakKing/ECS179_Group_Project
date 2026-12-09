extends Node
## Singleton party roster.

## The main character, first in the party. Edit entities/characters/hero.tres to change them.
const HERO := preload("res://entities/characters/hero.tres")

var members: Array[PartyMemberData] = []
var _snapshot: Array[PartyMemberData] = []
## XP needed for levels 1..4. A tuning constant: aim for level 2 after about 2 fights,
## 3 around the middle of floor 1 and 4 near its end, since floor 2 has only 2 fights
const LEVEL_XP: Array[int] = [0, 25, 65, 130]
## Share of the lowest member's XP a recruit joins with, so joining late stays a step behind
const RECRUIT_XP_SHARE := 0.25
## XP for defeating someone you could have recruited, instead of their class sheet's xp_value
## Worth more than a level on its own: the trade for turning down the ally
const NPC_FIGHT_XP := 75
## Seeds the level-up offers, so a run always offers the same choices. New each run
var run_seed := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.dungeon_loaded.connect(_on_dungeon_loaded)
	reset()


## Back to the starting party (new game).
func reset() -> void:
	run_seed = randi()
	members.clear()
	_snapshot.clear()
	add_member(HERO.create_member())


func add_member(member: PartyMemberData) -> void:
	for existing in members:
		if existing.id == member.id:
			push_warning("PartyManager: member '%s' already in party" % String(member.id))
			return
	# A recruit joins with a small share of the party's XP, and owes a pick for any level that reaches
	if not members.is_empty():
		var lowest := members[0].xp
		for existing in members:
			lowest = mini(lowest, existing.xp)
		member.xp = maxi(member.xp, floori(lowest * RECRUIT_XP_SHARE))
		_level_up(member)
	members.append(member)
	EventBus.party_changed.emit()


func heal_party_after_combat() -> void:
	for member in members:
		member.heal_full()
	EventBus.party_changed.emit()


## Splits total between the members, levelling up anyone who crosses a threshold
## Split, so recruiting slows everyone a little: a trade-off against the extra fighter
func award_xp(total: int) -> void:
	if members.is_empty() or total <= 0:
		return
	var share := ceili(float(total) / members.size())
	for member in members:
		member.xp += share
		_level_up(member)
	EventBus.xp_awarded.emit(share)
	EventBus.party_changed.emit()


## Raises member through every threshold their XP has crossed, owing a pick for each
func _level_up(member: PartyMemberData) -> void:
	while member.level < LEVEL_XP.size() and member.xp >= LEVEL_XP[member.level]:
		member.level += 1
		member.picks_owed += 1
		EventBus.level_up.emit(member, member.level)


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
