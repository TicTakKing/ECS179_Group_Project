extends Node
## Audio facade. State-driven BGM with crossfade + one-shot SFX.
## Music lives at res://audio/music/<key>.ogg, one file per slot:
##   menu (title), exploration (also plays under dialogue), combat, boss (boss fights),
##   victory, game_over (a short sting that plays once).
## Credits and where each track came from: res://audio/music/CREDITS.md.
## SFX are short WAVs at res://audio/sfx/<key>.wav, played on the Sfx bus. SfxDirector decides
## which one each game event plays; credits are in res://audio/sfx/CREDITS.md.
## Missing files are skipped, so the game runs without them.

const MUSIC_PATH := "res://audio/music/%s.ogg"
const SFX_PATH := "res://audio/sfx/%s.wav"
const FADE_SEC := 1.0
## Leaving the title screen is a scene change, not a quick cut, so it gets a slower crossfade.
const FROM_MENU_FADE_SEC := 3.0
const SILENT_DB := -80.0
## Tracks that play once instead of looping.
const ONE_SHOT: Array[StringName] = [&"game_over"]
## How far the music drops while the game is paused, and under a conversation so the text has focus.
const PAUSE_DUCK_DB := -10.0
const DIALOGUE_DUCK_DB := -5.0
const DUCK_SEC := 0.3
## Bus the music plays on, from default_bus_layout.tres, so its volume sets apart from Master
const MUSIC_BUS := &"Music"
## Bus every sound effect plays on, so effects have their own volume too
const SFX_BUS := &"Sfx"
const VOLUME_BUSES: Array[StringName] = [&"Master", MUSIC_BUS, SFX_BUS]
## The same effect asked for again this soon is dropped, so an area hit on five fighters is one sound
const SFX_REPEAT_MSEC := 40
## Quietest level a volume goes to before it mutes, so 0 never asks for -inf dB
const MIN_VOLUME := 0.001

var _current_bgm_key: StringName = &""
var _bgm: AudioStreamPlayer
var _fade_in: Tween
var _duck: Tween
## Volume the current track sits at: 0 dB, or lower while ducked.
var _level_db := 0.0
## Set by the encounter that started the fight, so a boss fight gets the boss track.
var _boss_fight := false
## Last time each effect started, in msec, for SFX_REPEAT_MSEC
var _sfx_started: Dictionary[StringName, int] = {}
## Where the volumes persist, a var so tests can write somewhere else
var settings_path := "user://settings.cfg"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()
	EventBus.encounter_started.connect(_on_encounter_started)
	EventBus.state_changed.connect(_on_state_changed)
	_on_state_changed(GameManager.current_state)
	# Wait 1 frame so the main scene is 100% built, then scan everything
	_connect_buttons_recursive.call_deferred(get_tree().root)
	get_tree().node_added.connect(_on_node_added)

## Adds sounds to all buttons recursively by default
func _connect_buttons_recursive(root: Node) -> void:
	for child in root.get_children():
		_on_node_added(child)
		_connect_buttons_recursive(child)

func _on_node_added(node: Node):
	if node is BaseButton:
		node.mouse_entered.connect(func() -> void:
			if not node.disabled:
				play_sfx(&"hover")
		)
		node.pressed.connect(func() -> void:
			if not node.disabled:
				play_sfx(&"click")
		)

## Which track the current state wants. Public so tests and debug tools can ask.
func track_for_state(state: int) -> StringName:
	match state:
		GameManager.State.EXPLORATION, GameManager.State.DIALOGUE:
			return &"exploration"
		GameManager.State.COMBAT:
			return &"boss" if _boss_fight and _exists(&"boss") else &"combat"
		GameManager.State.GAME_OVER:
			return &"game_over"
		GameManager.State.VICTORY:
			return &"victory"
		GameManager.State.MAIN_MENU:
			return &"menu"
	return _current_bgm_key  # PAUSE keeps whatever was playing


func current_track() -> StringName:
	return _current_bgm_key


func current_level_db() -> float:
	return _level_db


func _on_encounter_started(encounter_data: Dictionary) -> void:
	_boss_fight = bool(encounter_data.get("is_boss", false))
	if GameManager.is_state(GameManager.State.COMBAT):
		play_bgm(track_for_state(GameManager.State.COMBAT))


func _on_state_changed(new_state: int) -> void:
	if new_state not in [GameManager.State.COMBAT, GameManager.State.PAUSE, GameManager.State.GAME_OVER]:
		_boss_fight = false  # a retry from GAME_OVER re-sends the encounter, which sets it again
	play_bgm(track_for_state(new_state))
	match new_state:
		GameManager.State.PAUSE:
			_set_level(PAUSE_DUCK_DB)
		GameManager.State.DIALOGUE:
			_set_level(DIALOGUE_DUCK_DB)
		_:
			_set_level(0.0)


func play_bgm(track_key: StringName) -> void:
	if track_key == _current_bgm_key:
		return
	var fade := FROM_MENU_FADE_SEC if _current_bgm_key == &"menu" else FADE_SEC
	_current_bgm_key = track_key
	print("[AudioManager] BGM -> ", String(track_key))
	var stream := _load(MUSIC_PATH % track_key)
	var next: AudioStreamPlayer = null
	if stream:
		if "loop" in stream:
			stream.loop = track_key not in ONE_SHOT
		next = _make_player(stream)
		next.bus = MUSIC_BUS
		next.volume_db = SILENT_DB
		next.play()
	_crossfade_to(next, fade)


## Plays one effect on the Sfx bus. pitch_jitter picks a random pitch up to that fraction either way,
## so a sound heard over and over, like a footstep, doesn't sound the same each time
func play_sfx(sfx_key: StringName, volume_db: float = 0.0, pitch_jitter: float = 0.0) -> void:
	var now := Time.get_ticks_msec()
	if _sfx_started.has(sfx_key) and now - _sfx_started[sfx_key] < SFX_REPEAT_MSEC:
		return
	var stream := _load(SFX_PATH % sfx_key)
	if stream == null:
		return
	_sfx_started[sfx_key] = now
	var player := _make_player(stream)
	player.bus = SFX_BUS
	player.volume_db = volume_db
	if pitch_jitter > 0.0:
		player.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
	player.finished.connect(player.queue_free)
	player.play()


func has_sfx(sfx_key: StringName) -> bool:
	return ResourceLoader.exists(SFX_PATH % sfx_key)


## Linear volume of `bus` from 0 to 1, where 0 is muted
func volume(bus: StringName) -> float:
	var index := AudioServer.get_bus_index(bus)
	if index < 0 or AudioServer.is_bus_mute(index):
		return 0.0
	return db_to_linear(AudioServer.get_bus_volume_db(index))


## Sets `bus` to a linear volume from 0 to 1, muting it at 0
func set_volume(bus: StringName, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return
	var level := clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_mute(index, level <= 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(level, MIN_VOLUME)))


## Writes every VOLUME_BUSES level to settings_path
func save_settings() -> void:
	var config := ConfigFile.new()
	for bus in VOLUME_BUSES:
		config.set_value("volume", String(bus), volume(bus))
	config.save(settings_path)


## Restores the saved volumes, leaving a bus with no saved level as it is
func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return
	for bus in VOLUME_BUSES:
		var saved: Variant = config.get_value("volume", String(bus), null)
		if saved is float or saved is int:
			set_volume(bus, float(saved))


func stop_bgm() -> void:
	_current_bgm_key = &""
	_crossfade_to(null)


## Fades the current track out (then frees it) while `next` fades in. null = fade to silence.
func _crossfade_to(next: AudioStreamPlayer, fade: float = FADE_SEC) -> void:
	if _fade_in:
		_fade_in.kill()
	if _duck:
		_duck.kill()
	if _bgm:
		var fade_out := _bgm.create_tween()
		fade_out.tween_property(_bgm, "volume_db", SILENT_DB, fade)
		fade_out.tween_callback(_bgm.queue_free)
	_bgm = next
	if next:
		_fade_in = next.create_tween()
		_fade_in.tween_property(next, "volume_db", _level_db, fade)


## Moves the playing track to level_db (ducking for pause / dialogue, back to 0 dB after).
func _set_level(level_db: float) -> void:
	if is_equal_approx(level_db, _level_db):
		return
	_level_db = level_db
	if _bgm == null or (_fade_in and _fade_in.is_running()):
		if _fade_in and _fade_in.is_running() and _bgm:
			_fade_in.kill()
			_fade_in = _bgm.create_tween()
			_fade_in.tween_property(_bgm, "volume_db", _level_db, FADE_SEC)
		return
	if _duck:
		_duck.kill()
	_duck = _bgm.create_tween()
	_duck.tween_property(_bgm, "volume_db", _level_db, DUCK_SEC)


func _make_player(stream: AudioStream) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	add_child(player)
	return player


func _exists(track_key: StringName) -> bool:
	return ResourceLoader.exists(MUSIC_PATH % track_key)


func _load(path: String) -> AudioStream:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as AudioStream
