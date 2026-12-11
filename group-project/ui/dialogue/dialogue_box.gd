class_name DialogueBox
extends Control
## Macie's dialogue box (ui/assets/dialogue_sheet.png): speaker face and name on the left, up to
## three lines of text, a divider, then the choices with a sword selector on the picked one.
## Shows while the game is in DIALOGUE and draws whatever DialogueRunner sends on
## EventBus.dialogue_line (see dialogue_runner.gd for queueing lines). Every rect is a pixel position on the 640x480 sheet / screen.
## The art sits where the sheet's mockup puts it.
## The text, divider and choices stack down one column inside the panel, spaced by GUTTER and ROW_GAP.
## Their font comes from the DialogueText variation in the project Theme.
##
## Controls: hover or Left/Right picks a choice, click or Enter/Space confirms. A line with no
## choices shows a single "Continue".

const SHEET := preload("res://ui/assets/dialogue_sheet.png")

## The box with its corner ornaments, and where it sits on screen (as in the mockup).
const BOX_REGION := Rect2(16, 16, 590, 158)
const BOX_AT := Vector2(22, 293)
## The portrait frame with its name plate.
const FRAME_REGION := Rect2(16, 192, 130, 139)
const FRAME_AT := Vector2(30, 294)
## The see-through window in the frame, on screen.
const PORTRAIT_RECT := Rect2(31, 304, 128, 128)
## The inside of the frame's name plate, on screen. The name is centred on it.
const NAME_RECT := Rect2(40, 294, 112, 19)
## The panel's inside right of the portrait frame, on screen, which the text, divider and choices are laid out in
const PANEL_INSIDE := Rect2(161, 321, 445, 126)
## Room between the text column and the frame on its left, and between it and the panel's edge on its right
const GUTTER := 24
## Room between the rows stacked down the column: the panel's top, the text, the divider and the choices
const ROW_GAP := 9
## Lines a message wraps to before the rest is cut
const TEXT_LINES := 3
const DIVIDER_REGION := Rect2(160, 194, 403, 6)
const SELECTOR_REGION := Rect2(160, 224, 43, 17)
## Room between the sword and the choice it points at
const SELECTOR_TEXT_GAP := 10
## How far the sword sits below its choice's row, so it lines up with the letters
const SELECTOR_DY := 3
## Choices side by side, each taking half the column
const CHOICE_SLOTS := 2
const CHOICE_HEIGHT := 20

const UNSELECTED_COLOR := Color8(163, 187, 236)
const CONTINUE_LABEL := "Continue"

## Set by Main; null in tests, where the box is driven through show_line()/confirm().
var runner: Node

var _portrait: TextureRect
var _name: Label
var _text: Label
var _divider: TextureRect
var _selector: TextureRect
var _choice_labels: Array[Label] = []
## Where each choice's text starts and the row they share, worked out in _build()
var _choice_x: Array[float] = []
var _choice_y := 0.0
var _choices: Array[String] = []
var _selected := 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	visible = false
	EventBus.dialogue_line.connect(show_line)
	EventBus.state_changed.connect(_on_state_changed)


## Draws one line: { speaker, text, choices: Array[String], portrait }.
func show_line(line: Dictionary) -> void:
	_name.text = String(line.get("speaker", ""))
	_text.text = String(line.get("text", ""))
	_portrait.texture = line.get("portrait")  # null until the character file has one
	_choices.assign(line.get("choices", []))
	var shown: Array[String] = []
	shown.assign(_choices if not _choices.is_empty() else [CONTINUE_LABEL])
	for i in _choice_labels.size():
		var label := _choice_labels[i]
		label.visible = i < shown.size()
		label.text = shown[i] if i < shown.size() else ""
	_select(-1)


func selected() -> int:
	return _selected


## Confirms the picked choice, or continues a line with no choices.
func confirm() -> void:
	if runner == null:
		return
	if _choices.is_empty():
		AudioManager.play_sfx(&"dialogue_click")
		runner.advance()
	elif _selected >= 0:
		AudioManager.play_sfx(&"dialogue_click")
		runner.choose(_selected)


func _select(index: int) -> void:
	if index < 0:
		_selected = -1
		_selector.visible = false
		for label in _choice_labels:
			label.add_theme_color_override(&"font_color", UNSELECTED_COLOR)
		return
	var count := maxi(_choices.size(), 1)
	var clamped = clampi(index, 0, count - 1)
	# Plays hover click effect when you hover over if it moves to the unselected option
	if clamped != _selected:
		AudioManager.play_sfx(&"dialogue_hover")
	_selected = clamped
	_selector.visible = true
	for i in _choice_labels.size():
		# The picked one keeps the Theme's white, the rest dim
		if i == _selected:
			_choice_labels[i].remove_theme_color_override(&"font_color")
		else:
			_choice_labels[i].add_theme_color_override(&"font_color", UNSELECTED_COLOR)
	var selector_x := _choice_x[_selected] - SELECTOR_TEXT_GAP - SELECTOR_REGION.size.x
	_selector.position = Vector2(selector_x, _choice_y + SELECTOR_DY)


func _on_state_changed(state: int) -> void:
	# Stay up under the pause menu when pausing mid-conversation.
	if state == GameManager.State.PAUSE:
		return
	visible = state == GameManager.State.DIALOGUE


func _unhandled_input(event: InputEvent) -> void:
	if not visible or GameManager.is_state(GameManager.State.PAUSE):
		return
	if event.is_action_pressed(&"ui_left"):
		_select(0 if _selected < 0 else _selected - 1)
	elif event.is_action_pressed(&"ui_right"):
		_select(0 if _selected < 0 else _selected + 1)
	elif event.is_action_pressed(&"ui_accept"):
		confirm()
	else:
		return
	get_viewport().set_input_as_handled()


func _on_choice_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_select(index)
		confirm()
		accept_event()


## Layer order from Macie's notes: box < portrait < frame < text.
func _build() -> void:
	var box := _sprite(BOX_REGION)
	box.position = BOX_AT
	add_child(box)

	# Clip the face to the frame's window; drawn at its own size so the pixels stay square.
	var window := Control.new()
	window.position = PORTRAIT_RECT.position
	window.size = PORTRAIT_RECT.size
	window.clip_contents = true
	window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(window)
	_portrait = TextureRect.new()
	_portrait.size = PORTRAIT_RECT.size
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	window.add_child(_portrait)

	var frame := _sprite(FRAME_REGION)
	frame.position = FRAME_AT
	add_child(frame)

	_name = _label(NAME_RECT)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var column_x := PANEL_INSIDE.position.x + GUTTER
	var column_width := PANEL_INSIDE.size.x - 2 * GUTTER
	_text = _label(Rect2(column_x, PANEL_INSIDE.position.y + ROW_GAP, column_width, 0))
	_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.max_lines_visible = TEXT_LINES
	# Sized from the font, since a box even a pixel short of every line drops the last one without a word
	var font := _text.get_theme_font(&"font")
	var line_height := font.get_height(_text.get_theme_font_size(&"font_size"))
	_text.size.y = TEXT_LINES * line_height + (TEXT_LINES - 1) * _text.get_theme_constant(&"line_spacing")

	_divider = _sprite(DIVIDER_REGION)
	# The art is a few pixels wider than the column, so it centres on it
	var divider_x := column_x + (column_width - DIVIDER_REGION.size.x) / 2.0
	_divider.position = Vector2(divider_x, _text.position.y + _text.size.y + ROW_GAP)
	add_child(_divider)
	_selector = _sprite(SELECTOR_REGION)
	add_child(_selector)

	_choice_y = _divider.position.y + DIVIDER_REGION.size.y + ROW_GAP
	var slot_width := floorf(column_width / CHOICE_SLOTS)
	var selector_room := SELECTOR_REGION.size.x + SELECTOR_TEXT_GAP
	for i in CHOICE_SLOTS:
		var x := column_x + slot_width * i + selector_room
		_choice_x.append(x)
		var label := _label(Rect2(x, _choice_y, slot_width - selector_room, CHOICE_HEIGHT))
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.mouse_entered.connect(_select.bind(i))
		label.mouse_exited.connect(_select.bind(-1))
		label.gui_input.connect(_on_choice_input.bind(i))
		_choice_labels.append(label)


func _sprite(region: Rect2) -> TextureRect:
	var atlas := AtlasTexture.new()
	atlas.atlas = SHEET
	atlas.region = region
	var rect := TextureRect.new()
	rect.texture = atlas
	rect.size = region.size
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _label(rect: Rect2) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"DialogueText"
	label.position = rect.position
	label.size = rect.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label
