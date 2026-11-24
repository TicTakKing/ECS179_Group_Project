extends RefCounted
## FIFO of CombatCommands for a single turn (e.g. Move then Ability).

var _commands: Array = []


func push(command) -> void:
	_commands.append(command)


func execute_all() -> void:
	for command in _commands:
		if command != null and command.can_execute():
			command.execute()
	_commands.clear()
