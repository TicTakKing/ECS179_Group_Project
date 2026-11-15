extends Node
## Mirrors PartyManager into the scene tree for UI. No visuals yet.

func _ready() -> void:
	EventBus.party_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	print("[PartyList] size=%d" % PartyManager.members.size())
	for member in PartyManager.members:
		print(
			"  - %s hp=%d/%d spd=%d"
			% [member.display_name, member.hp, member.max_hp, member.speed]
		)
