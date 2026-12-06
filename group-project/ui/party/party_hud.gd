class_name PartyHud
extends PanelContainer
## Out-of-combat party roster shown in the top-left corner during EXPLORATION.
##
## Reads directly from `PartyManager.members` on `EventBus.party_changed` and
## `EventBus.state_changed`, inheriting all styling from the project `Theme`.

@onready var _members_box: VBoxContainer = $Rows/Members


func _ready() -> void:
	EventBus.party_changed.connect(refresh)
	EventBus.state_changed.connect(_on_state_changed)
	_sync_visibility(GameManager.current_state)
	if not visible:
		refresh()


## Rebuilds the displayed roster from `PartyManager.members`.
func refresh() -> void:
	if _members_box == null:
		return
	for child in _members_box.get_children():
		_members_box.remove_child(child)
		child.queue_free()
	if PartyManager.members.is_empty():
		var empty := Label.new()
		empty.text = "No party"
		empty.theme_type_variation = &"Figures"
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_members_box.add_child(empty)
	else:
		for member in PartyManager.members:
			if member == null:
				continue
			_members_box.add_child(_build_row(member))
	reset_size()


func _build_row(member: PartyMemberData) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var name_label := Label.new()
	name_label.name = "Name"
	name_label.text = _member_title(member)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)

	var hp_label := Label.new()
	hp_label.name = "Hp"
	hp_label.text = "HP %d/%d" % [member.hp, member.max_hp]
	hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hp_label.theme_type_variation = &"Unavailable" if _is_hurt_badly(member) else &"Figures"
	hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(hp_label)

	return row


static func _member_title(member: PartyMemberData) -> String:
	var member_name: String = member.display_name if member.display_name != "" else String(member.id)
	var role_name: String = member.stats.display_name if member.stats != null else ""
	return "%s (%s)" % [member_name, role_name] if role_name != "" else member_name


static func _is_hurt_badly(member: PartyMemberData) -> bool:
	return member.hp * 4 <= member.max_hp


func _on_state_changed(new_state: int) -> void:
	_sync_visibility(new_state)


func _sync_visibility(state: int) -> void:
	visible = state == GameManager.State.EXPLORATION
	if visible:
		refresh()
