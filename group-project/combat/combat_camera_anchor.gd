## Where the combat camera looks: mostly at whoever is acting, partly at the rest of the party,
## a little at the enemies, and a little toward the mouse on the player's own turn
class_name CombatCameraAnchor
extends CameraAnchor

## The CombatManager, which the fighters are children of
@export var fighters: Node
@export var actor_weight := 6.0
## Shared by the rest of the party, however many there are
@export var party_weight := 2.0
## Shared by every enemy still standing, however many there are
@export var enemy_weight := 1.0
## A fighter further off than this counts as being this far, so a straggler can't drag the view
@export var max_pull_cells := 6.0

## Whoever's turn it is. CombatView sets it when a turn starts
var actor: Character = null


func fight_centre() -> Vector3:
	var lead := actor.global_position
	var party := Vector3.ZERO
	var enemies := Vector3.ZERO
	var party_count := 0
	var enemy_count := 0
	for child in fighters.get_children():
		var fighter := child as Character
		if fighter == null or fighter == actor or fighter.is_queued_for_deletion() \
				or fighter.is_knocked_out():
			continue
		var offset := (fighter.global_position - lead).limit_length(max_pull_cells * IsoMetrics.CELL)
		if fighter.is_player_side:
			party += offset
			party_count += 1
		else:
			enemies += offset
			enemy_count += 1
	var pull := Vector3.ZERO
	var total := actor_weight
	if party_count > 0:
		pull += party / party_count * party_weight
		total += party_weight
	if enemy_count > 0:
		pull += enemies / enemy_count * enemy_weight
		total += enemy_weight
	return lead + pull / maxf(total, 0.001)


func _centre() -> Variant:
	if fighters == null or actor == null or not is_instance_valid(actor) \
			or actor.is_queued_for_deletion():
		return null
	return fight_centre()


## Only while the player is choosing what to do, so the view doesn't drift during enemy turns
func _lean_allowed() -> bool:
	return (super() and GameManager.is_state(GameManager.State.COMBAT)
			and fighters != null and fighters.has_method(&"has_manual_turn")
			and fighters.has_manual_turn())
