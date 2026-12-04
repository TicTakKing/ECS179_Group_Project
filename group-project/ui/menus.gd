extends Control
## Main menu / Pause / Game Over / Victory menus. Shows the panel for the current state.
## Styled from Macie's combat UI sheet (buttons, panels) and the Craftpix Gothic font.

const COMBAT_SHEET := preload("res://ui/assets/combat_sheet.png")
const FONT := preload("res://ui/assets/fonts/simplified_gothic.otf")
## 48x48 button states and the dark box on ui/assets/combat_sheet.png.
const BUTTON_NORMAL := Rect2(144, 48, 48, 48)
const BUTTON_HOVER := Rect2(208, 48, 48, 48)
const BUTTON_PRESSED := Rect2(272, 48, 48, 48)
const PANEL_BOX := Rect2(32, 48, 48, 48)
## Rounded corners stay intact; only the middle stretches.
const NINE_MARGIN := 8

@onready var _main_menu: Control = $MainMenu
@onready var _pause: Control = $PauseMenu
@onready var _game_over: Control = $GameOverMenu
@onready var _victory: Control = $VictoryMenu


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = _build_theme()
	_dress_main_menu()
	EventBus.state_changed.connect(_show_for)
	$MainMenu/Box/VBox/Start.pressed.connect(_start_game)
	$PauseMenu/Buttons/Resume.pressed.connect(GameManager.resume_from_pause)
	$PauseMenu/Buttons/Restart.pressed.connect(GameManager.restart_game)
	$GameOverMenu/VBox/Retry.pressed.connect(func(): get_tree().current_scene.request_retry())
	$GameOverMenu/VBox/Restart.pressed.connect(GameManager.restart_game)
	$VictoryMenu/VBox/PlayAgain.pressed.connect(GameManager.restart_game)
	_show_for(GameManager.current_state)


func _show_for(state: int) -> void:
	_main_menu.visible = state == GameManager.State.MAIN_MENU
	_pause.visible = state == GameManager.State.PAUSE
	_game_over.visible = state == GameManager.State.GAME_OVER
	_victory.visible = state == GameManager.State.VICTORY


## Nothing is drawn behind the main menu, so its backdrop is opaque where the pause
## screen's is a half-transparent dim. The title is read off the project name rather than
## typed into the scene, because the game has no agreed title yet and this way there is
## only one place to change it when it gets one.
func _dress_main_menu() -> void:
	($MainMenu/Backdrop as ColorRect).color = UiDesign.INK
	var title := String(ProjectSettings.get_setting("application/config/name", ""))
	if not title.is_empty():
		($MainMenu/Box/VBox/Title as Label).text = title


## The one transition MAIN_MENU allows.
func _start_game() -> void:
	GameManager.change_state(GameManager.State.EXPLORATION)


## Esc toggles pause where the state machine allows it.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if GameManager.is_state(GameManager.State.PAUSE):
		GameManager.resume_from_pause()
	elif GameManager.can_change_to(GameManager.State.PAUSE):
		GameManager.request_pause()
	else:
		return
	get_viewport().set_input_as_handled()


func _build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = FONT
	t.default_font_size = 16
	t.set_color(&"font_color", &"Label", Color.WHITE)
	for state in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		t.set_color(state, &"Button", Color.WHITE)
	t.set_stylebox(&"normal", &"Button", _box(BUTTON_NORMAL, 10))
	t.set_stylebox(&"hover", &"Button", _box(BUTTON_HOVER, 10))
	t.set_stylebox(&"pressed", &"Button", _box(BUTTON_PRESSED, 10))
	t.set_stylebox(&"focus", &"Button", StyleBoxEmpty.new())
	t.set_stylebox(&"panel", &"PanelContainer", _box(PANEL_BOX, 16))
	# So a new panel spaces its rows from the theme instead of from a per-control
	# override. The older panels still carry their own separation, which wins where set.
	t.set_constant(&"separation", &"VBoxContainer", UiDesign.PAD * 2)
	t.set_type_variation(&"TitleLabel", &"Label")
	t.set_font_size(&"font_size", &"TitleLabel", 24)
	return t


func _box(region: Rect2, padding: int) -> StyleBoxTexture:
	var atlas := AtlasTexture.new()
	atlas.atlas = COMBAT_SHEET
	atlas.region = region
	var box := StyleBoxTexture.new()
	box.texture = atlas
	box.set_texture_margin_all(NINE_MARGIN)
	box.set_content_margin_all(padding)
	box.content_margin_top = padding / 2.0
	box.content_margin_bottom = padding / 2.0
	return box
