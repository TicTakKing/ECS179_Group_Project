class_name PartyMemberData
extends RefCounted
## One unit's state that outlasts a single fight, on top of the stats it shares with its archetype
## Enemies use it too, so every combatant reads HP and uses the same way

var id: StringName
var display_name: String
var stats: CharacterStats
## Face for the pause menu and dialogue box, from the CharacterDefinition. Null = no art yet.
var portrait: Texture2D
## Character visuals (ie. all animations) from character_definition.gd
var visual: PackedScene
var hp: int
var max_hp: int:
	get:
		return stats.max_hp()
## Grid steps per turn, from the archetype
var move_range: int:
	get:
		return stats.move_range
## The archetype's loadout, first entry being the basic attack. Shared with the preset, don't modify.
var abilities: Array[AbilityData]:
	get:
		return stats.abilities
## Uses left this dungeon per limited ability, abilities left out are unlimited
var uses_left: Dictionary[AbilityData, int] = {}


func _init(p_id: StringName = &"", p_name: String = "", p_stats: CharacterStats = null) -> void:
	id = p_id
	display_name = p_name
	stats = p_stats if p_stats != null else CharacterStats.new()
	hp = max_hp
	uses_left.assign(stats.uses)


func is_knocked_out() -> bool:
	return hp <= 0


func apply_damage(amount: int) -> void:
	hp = maxi(0, hp - maxi(0, amount))


func heal(amount: int) -> void:
	hp = mini(max_hp, hp + maxi(0, amount))


## Restores HP only, so limited abilities stay spent until the next dungeon
func heal_full() -> void:
	hp = max_hp


func can_use(ability: AbilityData) -> bool:
	return uses_left.get(ability, 1) > 0


func spend_use(ability: AbilityData) -> void:
	if uses_left.has(ability):
		uses_left[ability] = maxi(0, uses_left[ability] - 1)


## Swaps to another class sheet mid-fight, keeping the same share of HP, rounded up so a standing fighter stays standing
## Limited abilities the new sheet brings start with its uses, and ones already tracked keep what's left
func take_form(form: CharacterStats) -> void:
	if form == null or form == stats:
		return
	var share := float(hp) / max_hp
	var standing := hp > 0
	stats = form
	hp = clampi(ceili(share * max_hp), 1 if standing else 0, max_hp)
	for ability: AbilityData in form.uses:
		if not uses_left.has(ability):
			uses_left[ability] = form.uses[ability]


## Back to the archetype's per-dungeon uses
func refill_uses() -> void:
	uses_left.assign(stats.uses)


## Copy for battle snapshots, carrying HP and uses so a retry restores both
func duplicate_data() -> PartyMemberData:
	var copy := PartyMemberData.new(id, display_name, stats)
	copy.portrait = portrait
	copy.visual = visual
	copy.hp = hp
	copy.uses_left.assign(uses_left)
	return copy
