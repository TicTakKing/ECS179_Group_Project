## Where the exploration camera looks: a weighted middle of the party, leaning a little toward the mouse
class_name PartyCameraAnchor
extends CameraAnchor

@export var party_follow: PartyFollow
@export var leader_weight := 3.0
@export var follower_weight := 1.0
## A follower further off than this counts as being this far, so one left behind can't drag the view
@export var max_follower_pull_cells := 3.0


func party_centre() -> Vector3:
	var lead := party_follow.leader.global_position
	var pull := Vector3.ZERO
	var total := leader_weight
	for follower in party_follow.followers:
		if not is_instance_valid(follower) or not follower.is_visible_in_tree():
			continue
		var offset: Vector3 = follower.global_position - lead
		pull += offset.limit_length(max_follower_pull_cells * IsoMetrics.CELL) * follower_weight
		total += follower_weight
	return lead + pull / maxf(total, 0.001)


func _centre() -> Variant:
	if party_follow == null or not is_instance_valid(party_follow.leader):
		return null
	return party_centre()


func _lean_allowed() -> bool:
	return super() and GameManager.is_state(GameManager.State.EXPLORATION)
