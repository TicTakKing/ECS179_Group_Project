extends Node
## Audio facade. State-driven BGM with crossfade + one-shot SFX.
## Drop music at res://audio/music/<key>.ogg (keys: menu, exploration, combat, game_over, victory)
## and SFX at res://audio/sfx/<key>.ogg. Missing files are skipped, so the game runs without them.

const MUSIC_PATH := "res://audio/music/%s.ogg"
const SFX_PATH := "res://audio/sfx/%s.ogg"
const FADE_SEC := 1.0
const SILENT_DB := -80.0

var _current_bgm_key: StringName = &""
var _bgm: AudioStreamPlayer
var _fade_in: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.state_changed.connect(_on_state_changed)
	_on_state_changed(GameManager.current_state)



func _on_state_changed(new_state: int) -> void:
	match new_state:
		GameManager.State.EXPLORATION, GameManager.State.DIALOGUE:
			play_bgm(&"exploration")
		GameManager.State.COMBAT:
			play_bgm(&"combat")
		GameManager.State.GAME_OVER:
			play_bgm(&"game_over")
		GameManager.State.VICTORY:
			play_bgm(&"victory")
		GameManager.State.MAIN_MENU:
			play_bgm(&"menu")
		GameManager.State.PAUSE:
			pass  # keep current bed; duck later


func play_bgm(track_key: StringName) -> void:
	if track_key == _current_bgm_key:
		return
	_current_bgm_key = track_key
	print("[AudioManager] BGM -> ", String(track_key))
	var stream := _load(MUSIC_PATH % track_key)
	var next: AudioStreamPlayer = null
	if stream:
		if "loop" in stream:
			stream.loop = true
		next = _make_player(stream)
		next.volume_db = SILENT_DB
		next.play()
	_crossfade_to(next)


func play_sfx(sfx_key: StringName) -> void:
	var stream := _load(SFX_PATH % sfx_key)
	if stream == null:
		return
	var player := _make_player(stream)
	player.finished.connect(player.queue_free)
	player.play()


func stop_bgm() -> void:
	_current_bgm_key = &""
	_crossfade_to(null)


## Fades the current track out (then frees it) while `next` fades in. null = fade to silence.
func _crossfade_to(next: AudioStreamPlayer) -> void:
	if _fade_in:
		_fade_in.kill()
	if _bgm:
		var fade_out := _bgm.create_tween()
		fade_out.tween_property(_bgm, "volume_db", SILENT_DB, FADE_SEC)
		fade_out.tween_callback(_bgm.queue_free)
	_bgm = next
	if next:
		_fade_in = next.create_tween()
		_fade_in.tween_property(next, "volume_db", 0.0, FADE_SEC)


func _make_player(stream: AudioStream) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	add_child(player)
	return player


func _load(path: String) -> AudioStream:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as AudioStream
