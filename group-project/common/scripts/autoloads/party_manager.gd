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


## Back to the starting party (new game). Endless mode starts on its own class sheets
func reset(endless := false) -> void:
	run_seed = randi()
	members.clear()
	_snapshot.clear()
	add_member(HERO.create_member(endless))


func add_member(member: PartyMemberData) -> void:
	for existing in members:
		if existing.id == member.id:
			push_warning("PartyManager: member '%s' already in party" % String(member.id))
			return
	if GameManager.is_endless() and not members.is_empty():
		# Endless recruits join at the party's level, so a late one isn't left behind. They owe a pick for every
		# level they skip, which the level-up picker walks through one at a time
		var lowest_level := members[0].level
		for existing in members:
			lowest_level = mini(lowest_level, existing.level)
		var lag: int = GameManager.endless.config.recruit_level_lag
		member.xp = maxi(member.xp, xp_to_reach(maxi(1, lowest_level - lag)))
		_level_up(member)
	elif not members.is_empty():
		# A recruit joins with a small share of the party's XP, and owes a pick for any level that reaches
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
## bonuses maps a member's id to extra XP only they get, like a killing blow's
func award_xp(total: int, bonuses: Dictionary = {}) -> void:
	if members.is_empty() or total <= 0:
		return
	var share := ceili(float(total) / members.size())
	for member in members:
		member.xp += share + int(bonuses.get(member.id, 0))
		_level_up(member)
	EventBus.xp_awarded.emit(share)
	EventBus.party_changed.emit()


## Total XP a member needs to be this level, or -1 for a level this mode doesn't have. Story stops at 4. Endless
## has its own, quicker table and then goes on, each level costing xp_step_growth more than the one before
func xp_to_reach(level: int) -> int:
	if level <= 1:
		return 0
	if not GameManager.is_endless():
		return LEVEL_XP[level - 1] if level <= LEVEL_XP.size() else -1
	var config: EndlessConfig = GameManager.endless.config
	if level <= config.level_xp.size():
		return config.level_xp[level - 1]
	var total: int = config.level_xp[-1]
	for step in range(config.level_xp.size() + 1, level + 1):
		total += config.xp_step_start + config.xp_step_growth * (step - config.level_xp.size() - 1)
	return total


## XP a member of this level needs for the next one, -1 at the top level
func xp_for_next_level(level: int) -> int:
	return xp_to_reach(level + 1)


## Raises member through every threshold their XP has crossed, owing a pick for each
func _level_up(member: PartyMemberData) -> void:
	while true:
		var needed := xp_to_reach(member.level + 1)
		if needed < 0 or member.xp < needed:
			break
		member.level += 1
		member.picks_owed += 1
		_gain_level_hp(member)
		EventBus.level_up.emit(member, member.level)


## Endless mode: each level adds a flat amount of max HP. The new HP arrives full, as the old HP does
func _gain_level_hp(member: PartyMemberData) -> void:
	if not GameManager.is_endless():
		return
	var gained: int = GameManager.endless.config.hp_per_level
	member.bonus_hp += gained
	if member.hp > 0:
		member.hp += gained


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
