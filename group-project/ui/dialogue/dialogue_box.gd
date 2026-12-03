class_name DialogueBox
extends Control
## Macie's dialogue box (ui/assets/dialogue_sheet.png): speaker face and name on the left, up to
## three lines of text, a divider, then the choices with a sword selector on the picked one.
## Shows while the game is in DIALOGUE and draws whatever DialogueRunner sends on
## EventBus.dialogue_line (see dialogue_runner.gd for queueing lines). Every rect is a pixel position on the 640x480 sheet / screen.
##
## Controls: hover or Left/Right picks a choice, click or Enter/Space confirms. A line with no
## choices shows a single "Continue".

const SHEET := preload("res://ui/assets/dialogue_sheet.png")
const FONT := preload("res://ui/assets/fonts/simplified_gothic.otf")

## The box with its corner ornaments, and where it sits on screen (as in the mockup).
const BOX_REGION := Rect2(16, 16, 590, 158)
const BOX_AT := Vector2(22, 293)
## The portrait frame with its name plate.
const FRAME_REGION := Rect2(16, 192, 130, 139)
const FRAME_AT := Vector2(31, 293)
## The see-through window in the frame, on screen.
const PORTRAIT_RECT := Rect2(33, 316, 126, 114)
const NAME_RECT := Rect2(40, 294, 112, 19)
const TEXT_RECT := Rect2(187, 326, 400, 66)
const DIVIDER_REGION := Rect2(160, 194, 403, 6)
const DIVIDER_AT := Vector2(180, 398)
const SELECTOR_REGION := Rect2(160, 224, 43, 17)
## Choice text x positions and the row they sit on. The selector sits just left of the picked one.
const CHOICE_X: Array[int] = [230, 405]
const CHOICE_Y := 413
const CHOICE_HEIGHT := 20
const SELECTOR_GAP := 49
const SELECTOR_DY := 3

const TEXT_COLOR := Color.WHITE
const UNSELECTED_COLOR := Color8(163, 187, 236)
const FONT_SIZE := 16
const CONTINUE_LABEL := "Continue"

## Set by Main; null in tests, where the box is driven through show_line()/confirm().
var runner: Node

var _portrait: TextureRect
var _name: Label
var _text: Label
var _divider: TextureRect
var _selector: TextureRect
var _choice_labels: Array[Label] = []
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
	_select(0)


func selected() -> int:
	return _selected


## Confirms the picked choice, or continues a line with no choices.
func confirm() -> void:
	if runner == null:
		return
	if _choices.is_empty():
		runner.advance()
	else:
		runner.choose(_selected)


func _select(index: int) -> void:
	var count := maxi(_choices.size(), 1)
	_selected = clampi(index, 0, count - 1)
	for i in _choice_labels.size():
		_choice_labels[i].add_theme_color_override(&"font_color", TEXT_COLOR if i == _selected else UNSELECTED_COLOR)
	_selector.position = Vector2(CHOICE_X[_selected] - SELECTOR_GAP, CHOICE_Y + SELECTOR_DY)


func _on_state_changed(state: int) -> void:
	# Stay up under the pause menu when pausing mid-conversation.
	if state == GameManager.State.PAUSE:
		return
	visible = state == GameManager.State.DIALOGUE


func _unhandled_input(event: InputEvent) -> void:
	if not visible or GameManager.is_state(GameManager.State.PAUSE):
		return
	if event.is_action_pressed(&"ui_left"):
		_select(_selected - 1)
	elif event.is_action_pressed(&"ui_right"):
		_select(_selected + 1)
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
	_text = _label(TEXT_RECT)
	_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.max_lines_visible = 3
	_text.add_theme_constant_override(&"line_spacing", 4)

	_divider = _sprite(DIVIDER_REGION)
	_divider.position = DIVIDER_AT
	add_child(_divider)
	_selector = _sprite(SELECTOR_REGION)
	add_child(_selector)

	for i in CHOICE_X.size():
		var label := _label(Rect2(CHOICE_X[i], CHOICE_Y, 170, CHOICE_HEIGHT))
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.mouse_entered.connect(_select.bind(i))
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
	label.position = rect.position
	label.size = rect.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override(&"font", FONT)
	label.add_theme_font_size_override(&"font_size", FONT_SIZE)
	label.add_theme_color_override(&"font_color", TEXT_COLOR)
	add_child(label)
	return label
