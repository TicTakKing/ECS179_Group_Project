extends Control
## Main menu / Pause / Game Over / Victory menus. Shows the panel for the current state.
## Styled from Macie's combat UI sheet (buttons, panels) and the Craftpix Gothic font.

const COMBAT_SHEET := preload("res://ui/assets/combat_sheet.png")
const FONT := preload("res://ui/assets/fonts/glyphstate_micro.tres")
## 48x48 button states and the dark box on ui/assets/combat_sheet.png.
const BUTTON_NORMAL := Rect2(144, 48, 48, 48)
const BUTTON_HOVER := Rect2(208, 48, 48, 48)
const BUTTON_PRESSED := Rect2(272, 48, 48, 48)
const PANEL_BOX := Rect2(32, 48, 48, 48)
## Rounded corners stay intact; only the middle stretches.
const NINE_MARGIN := 8
const MAIN_MENU_SCRIM_ALPHA := 0.24
## The least room kept between the pause title and whatever sits above or below it
const TITLE_GAP := 8.0

@onready var _main_menu: Control = $MainMenu
@onready var _sky_viewport: SubViewport = $MainMenu/Sky/SkyViewport
@onready var _sky_camera: Camera3D = $MainMenu/Sky/SkyViewport/SkyCamera
@onready var _pause: Control = $PauseMenu
@onready var _pause_party: PartyPanel = $PauseMenu/PartyPanel
@onready var _pause_title: Label = $PauseMenu/Title
@onready var _pause_buttons: Control = $PauseMenu/Buttons
@onready var _game_over: Control = $GameOverMenu
@onready var _victory: Control = $VictoryMenu
@onready var _start_button: Button = $MainMenu/Box/VBox/Start
@onready var _endless_button: Button = $MainMenu/Box/VBox/Endless
@onready var _depth_label: Label = $GameOverMenu/VBox/Depth
@onready var _settings_button: Button = $MainMenu/Box/VBox/Settings
@onready var _title_box: Control = $MainMenu/Box
@onready var _settings_box: Control = $MainMenu/SettingsBox
@onready var _master_slider: HSlider = $MainMenu/SettingsBox/VBox/Volumes/Master
@onready var _music_slider: HSlider = $MainMenu/SettingsBox/VBox/Volumes/Music
@onready var _sfx_slider: HSlider = $MainMenu/SettingsBox/VBox/Volumes/Sfx
@onready var _fullscreen_button: Button = $MainMenu/SettingsBox/VBox/Fullscreen

var _input: InputController = null
var _dungeon_loader: DungeonLoader
var _start_pending := false
## The title's place in menus.tscn. It only ever moves up from here
var _title_home_top := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = _build_theme()
	_dress_main_menu()
	_link_focus_rings()
	_title_home_top = _pause_title.offset_top
	_pause_party.card_top_changed.connect(_on_party_card_top_changed)
	EventBus.state_changed.connect(_show_for)
	_start_button.pressed.connect(_start_game)
	_endless_button.pressed.connect(_start_endless)
	_settings_button.pressed.connect(_open_settings)
	$MainMenu/SettingsBox/VBox/Back.pressed.connect(_close_settings)
	_master_slider.value_changed.connect(func(value: float) -> void: AudioManager.set_volume(&"Master", value))
	_music_slider.value_changed.connect(
		func(value: float) -> void: AudioManager.set_volume(AudioManager.MUSIC_BUS, value))
	_sfx_slider.value_changed.connect(_set_sfx_volume)
	_fullscreen_button.toggled.connect(_set_fullscreen)
	$PauseMenu/Buttons/Resume.pressed.connect(GameManager.resume_from_pause)
	$PauseMenu/Buttons/Restart.pressed.connect(GameManager.restart_game)
	$GameOverMenu/VBox/Retry.pressed.connect(func(): get_tree().current_scene.request_retry())
	$GameOverMenu/VBox/Restart.pressed.connect(GameManager.restart_game)
	$VictoryMenu/VBox/PlayAgain.pressed.connect(GameManager.restart_game)
	_show_for(GameManager.current_state)


func _show_for(state: int) -> void:
	_main_menu.visible = state == GameManager.State.MAIN_MENU
	if not _main_menu.visible:
		_close_settings()
	_pause.visible = state == GameManager.State.PAUSE
	_game_over.visible = state == GameManager.State.GAME_OVER
	_victory.visible = state == GameManager.State.VICTORY
	# An endless run only ends in a loss, and what it has to show for it is how far it got
	_depth_label.visible = GameManager.is_endless()
	_depth_label.text = "Reached floor %d" % GameManager.endless_depth()
	if _sky_viewport != null:
		_sky_viewport.render_target_update_mode = (
			SubViewport.UPDATE_ALWAYS if _main_menu.visible else SubViewport.UPDATE_DISABLED
		)
	if _pause.visible:
		_link_ring(_panel_buttons(_pause), false)
	_sync_focus()


## The animated sky viewport renders behind the main menu, so its backdrop is a subtle
## translucent scrim instead of an opaque fill. The title is read off the project name
## rather than typed into the scene, because the game has no agreed title yet and this way
## there is only one place to change it when it gets one.
func _dress_main_menu() -> void:
	($MainMenu/Backdrop as ColorRect).color = Color(UiDesign.INK, MAIN_MENU_SCRIM_ALPHA)
	if _sky_camera != null:
		var pitch := deg_to_rad(IsoMetrics.PITCH_DEG)
		_sky_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		_sky_camera.keep_aspect = Camera3D.KEEP_WIDTH
		_sky_camera.size = IsoMetrics.ORTHO_WIDTH
		_sky_camera.near = 0.05
		_sky_camera.far = CameraRig.BOOM_LENGTH * 4.0
		_sky_camera.rotation = Vector3(-pitch, 0.0, 0.0)
		_sky_camera.position = Vector3(0.0, sin(pitch), cos(pitch)) * CameraRig.BOOM_LENGTH
	var title := String(ProjectSettings.get_setting("application/config/name", ""))
	if not title.is_empty():
		($MainMenu/Box/VBox/Title as Label).text = title


## The one transition MAIN_MENU allows.
func _start_game() -> void:
	# Enter with nothing focused still reaches here, so an open settings box has to refuse it
	if _start_pending or _settings_box.visible or not GameManager.is_state(GameManager.State.MAIN_MENU):
		return
	if _dungeon_loader != null and _dungeon_loader.is_generating:
		_start_pending = true
		_start_button.text = "Loading..."
		_set_title_buttons_disabled(true)
		await _dungeon_loader.generation_finished
		_start_button.text = "Start"
		_set_title_buttons_disabled(false)
		_start_pending = false
		if not GameManager.is_state(GameManager.State.MAIN_MENU):
			return
	GameManager.change_state(GameManager.State.EXPLORATION)


## Starts an endless run. The title floor is a full-size story floor, so this waits for it to finish, starts the
## run (the party on the endless sheets) and has the loader build a small first floor in its place
func _start_endless() -> void:
	if _start_pending or _settings_box.visible or not GameManager.is_state(GameManager.State.MAIN_MENU):
		return
	_start_pending = true
	_endless_button.text = "Loading..."
	_set_title_buttons_disabled(true)
	if _dungeon_loader != null and _dungeon_loader.is_generating:
		await _dungeon_loader.generation_finished
	GameManager.start_endless_run()
	if _dungeon_loader != null and _dungeon_loader.generate_endless_floor(1):
		await _dungeon_loader.generation_finished
	_endless_button.text = "Endless"
	_set_title_buttons_disabled(false)
	_start_pending = false
	if not GameManager.is_state(GameManager.State.MAIN_MENU):
		return
	GameManager.change_state(GameManager.State.EXPLORATION)


func _set_title_buttons_disabled(disabled: bool) -> void:
	_start_button.disabled = disabled
	_endless_button.disabled = disabled


## Sets the effects volume and plays a click at it, so the slider can be set by ear
func _set_sfx_volume(value: float) -> void:
	AudioManager.set_volume(AudioManager.SFX_BUS, value)
	SfxDirector.play(&"ui_move")


## Swaps the title box for the settings box, read from the live buses and window
func _open_settings() -> void:
	_master_slider.set_value_no_signal(AudioManager.volume(&"Master"))
	_music_slider.set_value_no_signal(AudioManager.volume(AudioManager.MUSIC_BUS))
	_sfx_slider.set_value_no_signal(AudioManager.volume(AudioManager.SFX_BUS))
	_show_fullscreen(DisplayServer.window_get_mode() in [
		DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,
	])
	_title_box.visible = false
	_settings_box.visible = true
	_sync_focus()


## Saves the volumes and brings the title box back
func _close_settings() -> void:
	if not _settings_box.visible:
		return
	AudioManager.save_settings()
	_settings_box.visible = false
	_title_box.visible = true
	if _pad_driving() and _main_menu.visible:
		_settings_button.grab_focus()
	else:
		_release_keyboard()


func _set_fullscreen(on: bool) -> void:
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	_show_fullscreen(on)


func _show_fullscreen(on: bool) -> void:
	_fullscreen_button.set_pressed_no_signal(on)
	_fullscreen_button.text = "Fullscreen: %s" % ("On" if on else "Off")


func bind_dungeon_loader(loader: DungeonLoader) -> void:
	_dungeon_loader = loader


## Esc toggles pause where the state machine allows it, and the pad's B button closes an
## open menu. Both arrive as intents from `InputController`, which is the only thing in the
## project that reads raw input: the same press has to be refusable by a lock and by the
## state machine wherever it comes from, and a second reader here would ignore both.
##
## Called by `Main`, which owns the controller.
func bind_input(input: InputController) -> void:
	if _input != null and _input != input:
		if _input.pause_pressed.is_connected(_on_pause_pressed):
			_input.pause_pressed.disconnect(_on_pause_pressed)
		if _input.cancel_pressed.is_connected(_on_cancel_pressed):
			_input.cancel_pressed.disconnect(_on_cancel_pressed)
		if _input.confirm_pressed.is_connected(_start_game):
			_input.confirm_pressed.disconnect(_start_game)
		if _input.navigate_requested.is_connected(_on_navigate_requested):
			_input.navigate_requested.disconnect(_on_navigate_requested)
		if _input.input_device_changed.is_connected(_on_input_device_changed):
			_input.input_device_changed.disconnect(_on_input_device_changed)
	_input = input
	if input == null:
		return
	if not input.pause_pressed.is_connected(_on_pause_pressed):
		input.pause_pressed.connect(_on_pause_pressed)
	if not input.cancel_pressed.is_connected(_on_cancel_pressed):
		input.cancel_pressed.connect(_on_cancel_pressed)
	# A focused button handles its own press. Unhandled confirm starts without focus.
	if not input.confirm_pressed.is_connected(_start_game):
		input.confirm_pressed.connect(_start_game)
	if not input.navigate_requested.is_connected(_on_navigate_requested):
		input.navigate_requested.connect(_on_navigate_requested)
	if not input.input_device_changed.is_connected(_on_input_device_changed):
		input.input_device_changed.connect(_on_input_device_changed)
	_sync_focus()


## Whether PAUSE is reachable at all has already been asked of `GameManager` before this
## fires, so there is nothing left to check on the way in but which way the toggle goes.
func _on_pause_pressed() -> void:
	if GameManager.is_state(GameManager.State.PAUSE):
		GameManager.resume_from_pause()
	elif GameManager.can_change_to(GameManager.State.PAUSE):
		GameManager.request_pause()


## Lifts "Game Paused" when a tall party card rises under it, so they never overlap.
## It never goes below its place in the scene, or up into the button row
func _on_party_card_top_changed(card_top: float) -> void:
	var height := _pause_title.offset_bottom - _pause_title.offset_top
	var lowest_bottom := card_top - TITLE_GAP
	var top := minf(_title_home_top, lowest_bottom - height)
	top = maxf(top, _pause_buttons.get_rect().end.y + TITLE_GAP)
	_pause_title.offset_top = top
	_pause_title.offset_bottom = top + height


## Cancel backs out of the settings box or the pause screen. Escape never reaches it -- the
## controller reads Escape as `pause` first -- so this is Backspace, the pad and the right mouse
## button, and the other three menus are states with no way back.
func _on_cancel_pressed() -> void:
	if _settings_box.visible:
		_close_settings()
	elif GameManager.is_state(GameManager.State.PAUSE):
		GameManager.resume_from_pause()


func _on_input_device_changed(using_pad: bool) -> void:
	if not using_pad:
		_release_keyboard()


func _on_navigate_requested(step: Vector2i) -> void:
	var panel := _active_panel()
	if panel == null:
		return
	var buttons := _panel_buttons(panel)
	if buttons.is_empty():
		return
	var holder := _keyboard_holder()
	if holder == null or not buttons.has(holder):
		_focus_primary()
		return
	var delta := step.x if step.x != 0 else step.y
	if delta == 0:
		return
	var current := buttons.find(holder)
	var next := (current + delta + buttons.size()) % buttons.size()
	buttons[next].grab_focus()


func _active_panel() -> Control:
	if _main_menu.visible:
		return _main_menu
	if _pause.visible:
		return _pause
	if _game_over.visible:
		return _game_over
	if _victory.visible:
		return _victory
	return null


## The focusable controls of a panel in ring order, sliders included
func _panel_buttons(panel: Control) -> Array[Control]:
	if panel == _main_menu:
		if _settings_box.visible:
			return _settings_controls()
		return [_start_button, _endless_button, _settings_button]
	if panel == _pause:
		var buttons: Array[Control] = [
			$PauseMenu/Buttons/Resume as Button, $PauseMenu/Buttons/Restart as Button,
		]
		buttons.append_array(_pause_party.slot_buttons())
		return buttons
	if panel == _game_over:
		return [$GameOverMenu/VBox/Retry as Button, $GameOverMenu/VBox/Restart as Button]
	if panel == _victory:
		return [$VictoryMenu/VBox/PlayAgain as Button]
	return []


func _sync_focus() -> void:
	if _active_panel() != null and _pad_driving():
		_focus_primary()
	else:
		_release_keyboard()


func _focus_primary() -> void:
	if not is_inside_tree():
		return
	var panel := _active_panel()
	if panel == null or not panel.is_visible_in_tree():
		return
	var buttons := _panel_buttons(panel)
	for button in buttons:
		var base := button as BaseButton
		if base == null or not base.disabled:
			button.grab_focus()
			return


func _release_keyboard() -> void:
	var holder := _keyboard_holder()
	if holder != null:
		holder.release_focus()


func _keyboard_holder() -> Control:
	if not is_inside_tree():
		return null
	var holder := get_viewport().gui_get_focus_owner()
	return holder if holder != null and is_ancestor_of(holder) else null


func _pad_driving() -> bool:
	return _input != null and _input.is_pad_driving()


func _settings_controls() -> Array[Control]:
	return [_master_slider, _music_slider, _sfx_slider, _fullscreen_button, $MainMenu/SettingsBox/VBox/Back as Button]


func _link_focus_rings() -> void:
	_link_ring([_start_button, _endless_button, _settings_button], true)
	# Vertical, so the pad's left and right stay with a focused slider
	_link_ring(_settings_controls(), true)
	_link_ring([$PauseMenu/Buttons/Resume as Button, $PauseMenu/Buttons/Restart as Button], false)
	_link_ring([$GameOverMenu/VBox/Retry as Button, $GameOverMenu/VBox/Restart as Button], true)
	_link_ring([$VictoryMenu/VBox/PlayAgain as Button], true)


func _link_ring(buttons: Array[Control], vertical: bool) -> void:
	for i in buttons.size():
		var previous := buttons[(i - 1 + buttons.size()) % buttons.size()]
		var next := buttons[(i + 1) % buttons.size()]
		buttons[i].focus_mode = Control.FOCUS_ALL
		buttons[i].focus_previous = buttons[i].get_path_to(previous)
		buttons[i].focus_next = buttons[i].get_path_to(next)
		if vertical:
			buttons[i].focus_neighbor_top = buttons[i].get_path_to(previous)
			buttons[i].focus_neighbor_bottom = buttons[i].get_path_to(next)
		else:
			buttons[i].focus_neighbor_left = buttons[i].get_path_to(previous)
			buttons[i].focus_neighbor_right = buttons[i].get_path_to(next)


func _build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = FONT
	t.default_font_size = UiDesign.FONT_SIZE
	t.set_color(&"font_color", &"Label", Color.WHITE)
	for state in [&"font_color", &"font_hover_color", &"font_pressed_color"]:
		t.set_color(state, &"Button", Color.WHITE)
	t.set_color(&"font_focus_color", &"Button", UiDesign.ACCENT)
	t.set_stylebox(&"normal", &"Button", _box(BUTTON_NORMAL, 10))
	t.set_stylebox(&"hover", &"Button", _box(BUTTON_HOVER, 10))
	t.set_stylebox(&"pressed", &"Button", _box(BUTTON_PRESSED, 10))
	t.set_stylebox(&"focus", &"Button", StyleBoxEmpty.new())
	t.set_stylebox(&"panel", &"PanelContainer", _box(PANEL_BOX, 16))
	# So a new panel spaces its rows from the theme instead of from a per-control
	# override. The older panels still carry their own separation, which wins where set.
	t.set_constant(&"separation", &"VBoxContainer", UiDesign.PAD * 2)
	t.set_type_variation(&"TitleLabel", &"Label")
	t.set_font_size(&"font_size", &"TitleLabel", UiDesign.FONT_SIZE * 3 / 2)
	# Volume sliders: a dark track that fills with the accent, outlined in it while focused
	var track := StyleBoxFlat.new()
	track.bg_color = UiDesign.INK
	track.border_color = UiDesign.BORDER
	track.set_border_width_all(1)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = UiDesign.ACCENT
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = UiDesign.ACCENT
	ring.set_border_width_all(1)
	t.set_stylebox(&"slider", &"HSlider", track)
	t.set_stylebox(&"grabber_area", &"HSlider", fill)
	t.set_stylebox(&"grabber_area_highlight", &"HSlider", fill)
	t.set_stylebox(&"focus", &"HSlider", ring)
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
