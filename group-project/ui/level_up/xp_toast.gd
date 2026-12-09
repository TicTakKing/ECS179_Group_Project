class_name XpToast
extends Label
## "+24 XP each" for a moment after a won fight

const SHOW_SEC := 2.0

var _shown := 0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	EventBus.xp_awarded.connect(_show_share)


func _show_share(share: int) -> void:
	text = "+%d XP each" % share if PartyManager.members.size() > 1 else "+%d XP" % share
	visible = true
	# Counted, so an earlier toast's timer doesn't hide a newer one early
	_shown += 1
	var mine := _shown
	await get_tree().create_timer(SHOW_SEC).timeout
	if mine == _shown:
		visible = false
