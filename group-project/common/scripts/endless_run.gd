class_name EndlessRun
extends RefCounted
## What one endless run remembers: how deep it is, which floor each recruit first turns up on, and who the
## party has already beaten. GameManager.endless holds it, and it is null in story mode

var config: EndlessConfig
var depth := 1
## The first floor each recruit can be found on, rolled once per run
var recruit_floors: Dictionary[StringName, int] = {}
## Recruits who turned hostile and lost. They don't come back, so a fight can't be farmed for XP
var defeated: Dictionary[StringName, bool] = {}


func _init(run_seed: int, p_config: EndlessConfig = null) -> void:
	config = p_config if p_config != null else EndlessConfig.default()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run_seed, &"recruit_floors"])
	for id in config.recruit_ids:
		recruit_floors[id] = rng.randi_range(config.earliest_recruit_floor, config.latest_recruit_floor)


## Who a floor may hold: recruits whose floor has come, who aren't in the party and haven't been beaten
func recruitable_at(floor_depth: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in config.recruit_ids:
		if recruit_floors.get(id, 1 << 20) > floor_depth or defeated.has(id):
			continue
		if PartyManager.members.any(func(member: PartyMemberData) -> bool: return member.id == id):
			continue
		out.append(id)
	return out
