class_name PartyPanel
extends Control
## The pause screen's party strip (Macie's design, ui/assets/pause_sheet.png).
## Four small boxes along the bottom, one per party slot, the main character first.
## Select a filled slot to switch the visible stat card.
## Every rect below is a pixel position on the 640x480 sheet, which matches the 640x480 view 1:1.

const SHEET := preload("res://ui/assets/pause_sheet.png")
const FONT := preload("res://ui/assets/fonts/simplified_gothic.otf")
const SLOTS := 4
const SLOT_WIDTH := 160

## The strip of four small boxes, and where it sits on screen.
const STRIP_REGION := Rect2(0, 16, 640, 33)
const STRIP_Y := 447
## A small box's name plate, inside its 160px slot. Text sits left-aligned like the mockup.
const PLATE_RECT := Rect2(13, 7, 110, 21)
## The selection hint sits above the cards.
const CAPTION_RECT := Rect2(5, 182, 300, 20)

## Big boxes: the leftmost has no left edge, the rightmost no right edge.
const BIG_LEFT := Rect2(16, 80, 161, 241)
const BIG_MIDDLE := Rect2(208, 80, 162, 241)
const BIG_RIGHT := Rect2(400, 80, 161, 241)
const BIG_X: Array[int] = [0, 159, 319, 479]
const BIG_OPEN_Y := 206
const SLIDE_SEC := 0.15

## The portrait frame with its name plate, and where it sits in a big box.
## Position is where it exists on the sprite sheet, not where it exists in the world
const FRAME_REGION := Rect2(16, 336, 138, 139)
const FRAME_OFFSET := Vector2(7, 7)
## The see-through window inside the frame, relative to the frame.
const PORTRAIT_RECT := Rect2(9, 10, 128, 128)
const NAME_RECT := Rect2(6, 1, 110, 19)
## Stat lines sit beside the icons already drawn into the big box art (heart, bolt, shield, sword, swirl).
const STAT_X := 34
const STAT_ROWS_Y: Array[int] = [154, 170, 186, 202, 218]

const TEXT_COLOR := Color.WHITE
const FONT_SIZE := 16

var _plate_labels: Array[Label] = []
var _slot_buttons: Array[Button] = []
var _boxes: Array[TextureRect] = []
var _name_labels: Array[Label] = []
var _portraits: Array[TextureRect] = []
var _stat_labels: Array = []  # one Array[Label] per slot
var _members: Array[PartyMemberData] = []
var _open_slot := -1
var _tween: Tween
var _closing_box: TextureRect


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_strip()
	for i in SLOTS:
		_build_big_box(i)
	EventBus.party_changed.connect(refresh)
	visibility_changed.connect(_on_visibility_changed)
	refresh()


## Re-reads PartyManager. Slots past the party size stay blank and disabled.
func refresh() -> void:
	_members.clear()
	for member in PartyManager.members:
		if _members.size() < SLOTS:
			_members.append(member)
	for i in SLOTS:
		var member: PartyMemberData = _members[i] if i < _members.size() else null
		_plate_labels[i].text = member.display_name if member else ""
		_slot_buttons[i].disabled = member == null
		_slot_buttons[i].tooltip_text = "Show %s's stats" % member.display_name if member else ""
		if member:
			_fill_big_box(i, member)
	if _open_slot >= _members.size():
		close()


func is_slot_filled(slot: int) -> bool:
	return slot >= 0 and slot < _members.size()


func open_slot() -> int:
	return _open_slot


func slot_buttons() -> Array[Button]:
	return _slot_buttons.slice(0, _members.size())


## Shows the chosen stat card. Does nothing for an empty slot.
func open(slot: int, animate := true) -> void:
	if not is_slot_filled(slot) or slot == _open_slot:
		return
	close(false)
	_open_slot = slot
	var box := _boxes[slot]
	box.position.y = STRIP_Y if animate else BIG_OPEN_Y
	box.visible = true
	if animate:
		_slide(box, BIG_OPEN_Y)


func close(animate := true) -> void:
	if not animate:
		_stop_slide()
	if _open_slot < 0:
		return
	var box := _boxes[_open_slot]
	_open_slot = -1
	if not animate:
		box.position.y = STRIP_Y
		box.visible = false
		return
	_slide(box, STRIP_Y).tween_callback(_finish_close)
	_closing_box = box


func _slot_rect(slot: int) -> Rect2:
	return Rect2(slot * SLOT_WIDTH, STRIP_Y, SLOT_WIDTH, STRIP_REGION.size.y)


func _slide(box: TextureRect, to_y: float) -> Tween:
	_stop_slide()
	_tween = create_tween()
	_tween.tween_property(box, "position:y", to_y, SLIDE_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return _tween


func _stop_slide() -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_finish_close()


func _finish_close() -> void:
	if _closing_box:
		_closing_box.position.y = STRIP_Y
		_closing_box.visible = false
		_closing_box = null


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		close(false)
	else:
		refresh()
		open(0, false)


func _build_strip() -> void:
	var caption := _label(HORIZONTAL_ALIGNMENT_LEFT)
	caption.text = "Party stats · Select a name below"
	caption.position = CAPTION_RECT.position
	caption.size = CAPTION_RECT.size
	add_child(caption)
	var strip := _sprite(STRIP_REGION)
	strip.position = Vector2(0, STRIP_Y)
	add_child(strip)
	for i in SLOTS:
		var label := _label(HORIZONTAL_ALIGNMENT_LEFT)
		label.position = Vector2(i * SLOT_WIDTH, STRIP_Y) + PLATE_RECT.position
		label.size = PLATE_RECT.size
		add_child(label)
		_plate_labels.append(label)
		var bounds := _slot_rect(i)
		var button := Button.new()
		button.flat = true
		button.position = bounds.position
		button.size = bounds.size
		for state in [&"normal", &"pressed", &"disabled"]:
			button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		var outline := StyleBoxFlat.new()
		outline.bg_color = Color.TRANSPARENT
		outline.set_border_width_all(1)
		outline.border_color = UiDesign.ACCENT
		for state in [&"hover", &"focus"]:
			button.add_theme_stylebox_override(state, outline)
		button.pressed.connect(open.bind(i))
		add_child(button)
		_slot_buttons.append(button)


## Layer order from Macie's notes: box < portrait < frame < text.
func _build_big_box(slot: int) -> void:
	var region := BIG_MIDDLE
	if slot == 0:
		region = BIG_LEFT
	elif slot == SLOTS - 1:
		region = BIG_RIGHT
	var box := _sprite(region)
	box.position = Vector2(BIG_X[slot], STRIP_Y)
	box.visible = false
	add_child(box)
	_boxes.append(box)

	var portrait := TextureRect.new()
	portrait.position = FRAME_OFFSET + PORTRAIT_RECT.position
	portrait.size = PORTRAIT_RECT.size
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(portrait)
	_portraits.append(portrait)

	var frame := _sprite(FRAME_REGION)
	frame.position = FRAME_OFFSET
	box.add_child(frame)

	var name_label := _label(HORIZONTAL_ALIGNMENT_LEFT)
	name_label.position = FRAME_OFFSET + NAME_RECT.position
	name_label.size = NAME_RECT.size
	box.add_child(name_label)
	_name_labels.append(name_label)

	var rows: Array[Label] = []
	for y in STAT_ROWS_Y:
		var stat := _label(HORIZONTAL_ALIGNMENT_LEFT)
		stat.position = Vector2(STAT_X, y)
		stat.size = Vector2(region.size.x - STAT_X - 4, 16)
		box.add_child(stat)
		rows.append(stat)
	_stat_labels.append(rows)


## One line per icon: heart = HP, bolt = DEX + Move, shield = Armor, sword = STR, swirl = INT.
func _fill_big_box(slot: int, member: PartyMemberData) -> void:
	var s := member.stats
	_name_labels[slot].text = member.display_name
	var next_xp: int = PartyManager.LEVEL_XP[member.level] if member.level < PartyManager.LEVEL_XP.size() else member.xp
	var picks: PackedStringArray = []
	for ability in member.learned_abilities:
		picks.append(ability.display_name)
	for feat in member.feats:
		picks.append(feat.display_name)
	var lines := [
		"HP: %d/%d" % [member.hp, member.max_hp],
		"Lv %d  XP: %d/%d" % [member.level, member.xp, next_xp],
		"STR %s DEX %s INT %s" % [_signed(s.strength), _signed(s.dexterity), _signed(s.intelligence)],
		"Armor: %d  Move: %d" % [s.armor, s.move_range],
		", ".join(picks) if not picks.is_empty() else "No picks yet",
	]
	for i in lines.size():
		_stat_labels[slot][i].text = lines[i]
	_portraits[slot].texture = member.portrait  # null until the character file has one


func _signed(value: int) -> String:
	return "+%d" % value if value > 0 else str(value)


func _sprite(region: Rect2) -> TextureRect:
	var atlas := AtlasTexture.new()
	atlas.atlas = SHEET
	atlas.region = region
	var rect := TextureRect.new()
	rect.texture = atlas
	rect.size = region.size
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _label(align: HorizontalAlignment) -> Label:
	var label := Label.new()
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override(&"font", FONT)
	label.add_theme_font_size_override(&"font_size", FONT_SIZE)
	label.add_theme_color_override(&"font_color", TEXT_COLOR)
	return label
