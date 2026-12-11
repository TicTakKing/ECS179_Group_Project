## Checks that SfxDirector hooks the nodes a scene starts with when that scene is the one the game
## boots into. At boot the main scene enters the tree before any autoload's _ready runs, so a
## director that only listens from _ready leaves main.tscn's buttons, walker, animator and dice
## silent. Scripts that load a scene after boot (tests, recordings) never see that.
##
## Run it from the project root, as the scene the game boots into:
##     godot --headless --path . common/tests/sfx_boot_contract.tscn
extends Node

var _failures: int = 0


func _ready() -> void:
	var director := get_node("/root/SfxDirector")
	_expect(_hooked($Button.pressed, director), "a button the boot scene starts with clicks")
	_expect(_hooked($CombatAnimator.ability_landed, director), "a CombatAnimator the boot scene starts with sounds its hits")
	_expect(_hooked($CombatAnimator.ability_started, director), "a CombatAnimator the boot scene starts with sounds its swings")
	if _failures == 0:
		print("sfx boot contract: all checks passed")
	else:
		printerr("sfx boot contract: %d check(s) FAILED" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _hooked(sig: Signal, director: Node) -> bool:
	for connection in sig.get_connections():
		if (connection["callable"] as Callable).get_object() == director:
			return true
	return false


func _expect(ok: bool, what: String) -> void:
	if ok:
		print(what)
	else:
		printerr("FAILED: " + what)
		_failures += 1
