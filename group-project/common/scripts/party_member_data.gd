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
## The sheet's max HP, plus 2 per point of STR a feat has added, plus what endless level-ups added
var max_hp: int:
	get:
		return stats.max_hp() + feat_bonus(CharacterStats.Stat.STRENGTH) * CharacterStats.HP_PER_STRENGTH + bonus_hp
## STR, DEX and INT with this member's stat feats added, which is what rolls and initiative use
var strength: int:
	get:
		return modifier(CharacterStats.Stat.STRENGTH)
var dexterity: int:
	get:
		return modifier(CharacterStats.Stat.DEXTERITY)
var intelligence: int:
	get:
		return modifier(CharacterStats.Stat.INTELLIGENCE)
## The sheet's armor plus what DEX adds in endless mode
var armor: int:
	get:
		return stats.armor + passive_armor()
## Grid steps per turn, from the archetype
var move_range: int:
	get:
		return stats.move_range
## The archetype's loadout, then anything learned, first entry still being the basic attack. A copy, so changing it changes nothing.
var abilities: Array[AbilityData]:
	get:
		var out: Array[AbilityData] = stats.abilities.duplicate()
		out.append_array(learned_abilities)
		return out
## Uses left this dungeon per limited ability, abilities left out are unlimited
var uses_left: Dictionary[AbilityData, int] = {}
## What max_uses() answers for an ability with no limit, the same value TooltipText uses
const UNLIMITED := -1
var xp := 0
var level := 1
## Max HP gained from hit dice at level-ups (endless mode). Kept apart from the sheet, which the class shares
var bonus_hp := 0
## Level-ups not yet spent on a pick. The level-up picker opens while any member has one
var picks_owed := 0
var learned_abilities: Array[AbilityData] = []
## Uses per dungeon for learned abilities that are limited, from their Unlockable
var learned_uses: Dictionary[AbilityData, int] = {}
var feats: Array[Feat] = []


func _init(p_id: StringName = &"", p_name: String = "", p_stats: CharacterStats = null) -> void:
	id = p_id
	display_name = p_name
	stats = p_stats if p_stats != null else CharacterStats.new()
	hp = max_hp
	uses_left.assign(stats.uses)


func is_knocked_out() -> bool:
	return hp <= 0


## What a stat adds to this member's rolls: the class sheet's number plus every stat feat they took
func modifier(stat: CharacterStats.Stat) -> int:
	return stats.modifier(stat) + feat_bonus(stat)


## Just the feats' share of modifier()
func feat_bonus(stat: CharacterStats.Stat) -> int:
	var total := 0
	for feat in feats:
		total += feat.stat_bonus(stat)
	return total


## The endless run's config, or null in story mode. Looks the GameManager autoload up by name at run time: naming
## it in this script would make it a compile-time dependency, and a loop through party_manager.gd's HERO preload
func _endless_config() -> EndlessConfig:
	var manager: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("GameManager")
	if manager == null or not manager.is_endless():
		return null
	return manager.endless.config


## Endless mode: 1 armor for every armor_per_dexterity points of DEX, sheet and feats alike. 0 in story mode
func passive_armor() -> int:
	var config := _endless_config()
	if config == null:
		return 0
	@warning_ignore("integer_division")
	return dexterity / maxi(config.armor_per_dexterity, 1)


## Endless mode: extra damage on every damaging ability, +1 per intelligence_per_damage points of INT.
## Truncates toward zero, so only -3 INT or lower costs damage. 0 in story mode
func damage_bonus() -> int:
	var config := _endless_config()
	if config == null:
		return 0
	@warning_ignore("integer_division")
	return intelligence / maxi(config.intelligence_per_damage, 1)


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
	for ability: AbilityData in learned_uses:
		uses_left[ability] = learned_uses[ability]


## Per-dungeon uses of a limited ability, UNLIMITED when it has no limit
func max_uses(ability: AbilityData) -> int:
	return stats.uses.get(ability, learned_uses.get(ability, UNLIMITED))


## Copy for battle snapshots, carrying HP and uses so a retry restores both
func duplicate_data() -> PartyMemberData:
	var copy := PartyMemberData.new(id, display_name, stats)
	copy.portrait = portrait
	copy.visual = visual
	copy.hp = hp
	copy.uses_left.assign(uses_left)
	copy.xp = xp
	copy.level = level
	copy.bonus_hp = bonus_hp
	copy.picks_owed = picks_owed
	copy.learned_abilities = learned_abilities.duplicate()
	copy.learned_uses = learned_uses.duplicate()
	copy.feats = feats.duplicate()
	return copy
