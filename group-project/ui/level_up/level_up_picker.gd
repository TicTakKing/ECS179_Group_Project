class_name LevelUpPicker
extends Control
## Holds exploration until every member who levelled has taken a pick, one member's cards at a time
## Builds its own layout, so the scene needs only this node. It stays until every owed pick is made,
## so choices can't be banked and forgotten

const CARD_SIZE := Vector2(190, 120)

var _heading: Label
var _cards: HBoxContainer
var _input: InputController


func _ready() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", UiDesign.PANEL_MARGIN)
	panel.add_child(rows)
	_heading = Label.new()
	_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(_heading)
	_cards = HBoxContainer.new()
	_cards.add_theme_constant_override(&"separation", UiDesign.PAD)
	rows.add_child(_cards)
	# Deferred, so a fight's XP (awarded just after the state change) is in before checking
	EventBus.state_changed.connect(func(_state: int) -> void: _open_if_owed.call_deferred())
	EventBus.party_changed.connect(func() -> void: _open_if_owed.call_deferred())


## Takes the controller the menus take, so the keyboard and pad can step between the cards. Like the
## menus, a card only shows the focus ring while one of them is driving: a mouse player gets the hover
## highlight alone, with no first card left lit
func bind_input(input: InputController) -> void:
	if _input != null and _input != input:
		if _input.navigate_requested.is_connected(_on_navigate_requested):
			_input.navigate_requested.disconnect(_on_navigate_requested)
		if _input.input_device_changed.is_connected(_on_input_device_changed):
			_input.input_device_changed.disconnect(_on_input_device_changed)
	_input = input
	if _input != null:
		if not _input.navigate_requested.is_connected(_on_navigate_requested):
			_input.navigate_requested.connect(_on_navigate_requested)
		if not _input.input_device_changed.is_connected(_on_input_device_changed):
			_input.input_device_changed.connect(_on_input_device_changed)


func _pad_driving() -> bool:
	return _input != null and _input.is_pad_driving()


## The card holding the keyboard focus, null when none does
func _focused_card() -> Button:
	var holder := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return holder as Button if holder != null and _cards.is_ancestor_of(holder) else null


func _on_navigate_requested(step: Vector2i) -> void:
	if not visible:
		return
	var cards := _cards.get_children()
	if cards.is_empty():
		return
	var holder := _focused_card()
	if holder == null:
		(cards[0] as Button).grab_focus()
		return
	var delta := step.x if step.x != 0 else step.y
	if delta != 0:
		(cards[(cards.find(holder) + delta + cards.size()) % cards.size()] as Button).grab_focus()


func _on_input_device_changed(using_pad: bool) -> void:
	var holder := _focused_card()
	if not using_pad and holder != null:
		holder.release_focus()
	elif using_pad and visible and holder == null and _cards.get_child_count() > 0:
		(_cards.get_child(0) as Button).grab_focus()


func _owed() -> bool:
	return PartyManager.members.any(func(m: PartyMemberData) -> bool: return m.picks_owed > 0)


func _open_if_owed() -> void:
	if GameManager.is_state(GameManager.State.EXPLORATION) and _owed():
		GameManager.change_state(GameManager.State.LEVEL_UP)
		_build()


func _build() -> void:
	for child in _cards.get_children():
		_cards.remove_child(child)
		child.queue_free()
	var first: Button = null
	for member in PartyManager.members:
		if member.picks_owed <= 0:
			continue
		var offers := LevelUpDraft.offers(member, LevelUpDraft.rng_for(member))
		if offers.is_empty():
			member.picks_owed = 0  # nothing left to learn
			continue
		_heading.text = "%s reached level %d. Choose one" % [member.display_name, LevelUpDraft.pick_level(member)]
		for offer in offers:
			var card := Button.new()
			card.text = _card_text(offer, member.stats)
			if offer.ability != null:
				var lines := TooltipText.for_ability(offer.ability, null)
				card.tooltip_text = "%s\n%s" % [lines.figures_text(), lines.description]
			else:
				card.tooltip_text = offer.feat.description
			card.custom_minimum_size = CARD_SIZE
			card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			card.focus_mode = Control.FOCUS_ALL
			card.pressed.connect(_take.bind(member, offer))
			_cards.add_child(card)
			if first == null:
				first = card
		break  # one member at a time keeps it inside 640x480
	if first == null:
		_close()
		return
	_link_cards()
	visible = true
	# Only a pad starts out on the first card. A mouse or keyboard player steps onto one themselves
	if _pad_driving():
		first.grab_focus()
	elif _focused_card() != null:
		_focused_card().release_focus()


## The cards in a ring left and right, so the pad can't step off them onto something behind the picker
func _link_cards() -> void:
	var cards := _cards.get_children()
	for i in cards.size():
		var card := cards[i] as Button
		var previous := cards[(i - 1 + cards.size()) % cards.size()] as Button
		var next := cards[(i + 1) % cards.size()] as Button
		card.focus_neighbor_left = card.get_path_to(previous)
		card.focus_neighbor_right = card.get_path_to(next)
		card.focus_previous = card.get_path_to(previous)
		card.focus_next = card.get_path_to(next)
		card.focus_neighbor_top = card.get_path_to(card)
		card.focus_neighbor_bottom = card.get_path_to(card)


## Short enough for a card: the name, what it rolls and reaches, its status, then cost and uses
## The full tooltip figures go on the card's hover text
func _card_text(offer: Unlockable, stats: CharacterStats) -> String:
	if offer.ability == null:
		return "%s\n%s" % [offer.feat.display_name, offer.feat.description]
	var ability := offer.ability
	var lines: PackedStringArray = [ability.display_name]
	var reach: PackedStringArray = []
	if ability.effect != AbilityData.Effect.NONE:
		var modifier := stats.modifier(ability.stat)
		var low := maxi(0, ability.dice_count + modifier)
		var high := maxi(0, ability.dice_count * ability.dice_sides + modifier)
		reach.append("%d-%d %s" % [low, high, "heal" if ability.effect == AbilityData.Effect.HEAL else "dmg"])
	if ability.max_range == 0:
		reach.append("self")
	elif ability.max_range <= 1:
		reach.append("melee")
	else:
		reach.append("range %d" % ability.max_range)
	if ability.area_radius > 0:
		reach.append("%s %d" % [String(GridModel.AreaShape.keys()[ability.area_shape]).to_lower(), ability.area_radius])
		if ability.affects == AbilityData.Affects.ALLIES:
			reach.append("allies")
	lines.append(", ".join(reach))
	if ability.status != null:
		var chance := "" if ability.status_chance >= 100 else " (%d%%)" % ability.status_chance
		lines.append(ability.status.summary() + chance)
	if ability.cleanses:
		lines.append("Removes harmful effects")
	var cost: PackedStringArray = []
	if ability.cost == AbilityData.Cost.BONUS_ACTION:
		cost.append("Bonus action")
	elif ability.cost == AbilityData.Cost.ACTION_AND_BONUS:
		cost.append("Whole turn")
	if offer.uses > 0:
		cost.append("%d/dungeon" % offer.uses)
	if not cost.is_empty():
		lines.append(", ".join(cost))
	return "\n".join(lines)


func _take(member: PartyMemberData, offer: Unlockable) -> void:
	LevelUpDraft.take(member, offer)
	if _owed():
		_build.call_deferred()
	else:
		_close()


func _close() -> void:
	visible = false
	if GameManager.is_state(GameManager.State.LEVEL_UP):
		GameManager.change_state(GameManager.State.EXPLORATION)
