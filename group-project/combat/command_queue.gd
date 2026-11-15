extends RefCounted
## FIFO of CombatCommands for a single turn (e.g. Move then Attack).

const CombatCommandScript := preload("res://combat/commands/combat_command.gd")

var _commands: Array = []


func push(command) -> void:
	_commands.append(command)


func clear() -> void:
	_commands.clear()


func is_empty() -> bool:
	return _commands.is_empty()


func size() -> int:
	return _commands.size()


func execute_all() -> void:
	for command in _commands:
		if command != null and command.can_execute():
			command.execute()
	_commands.clear()
