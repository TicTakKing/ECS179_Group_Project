extends Node
## Audio facade. State-driven BGM + SFX API. Real streams/buses = issue #15.

var _current_bgm_key: StringName = &""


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
		_:
			play_bgm(&"exploration")


func play_bgm(track_key: StringName) -> void:
	if track_key == _current_bgm_key:
		return
	_current_bgm_key = track_key
	print("[AudioManager] BGM -> ", String(track_key))
	# TODO: AudioStreamPlayer + loop; crossfade on bus "Music"


func play_sfx(sfx_key: StringName) -> void:
	print("[AudioManager] SFX -> ", String(sfx_key))
	# TODO: pool one-shots on bus "SFX"


func stop_bgm() -> void:
	_current_bgm_key = &""
	print("[AudioManager] BGM stopped")
