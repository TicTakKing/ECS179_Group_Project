## Tool to make sure that dialogue created in the editor is valid
@tool
extends RefCounted

const Runner := preload("res://common/scripts/dialogue_runner.gd")
## Must match the actions in DialogueRunner._action.
const ACTIONS := ["recruit", "fight", "leave"]
## Top-level key where the editor keeps node positions
const EDITOR_KEY := "_editor"

static func check(data: Variant, file := "") -> Array[String]:
	var problems: Array[String] = []
	var where := file + ": " if file != "" else ""
	if not data is Dictionary:
		problems.append(where + "the file must be a JSON object of sections")
		return problems
	if not data.has("start"):
		problems.append(where + "needs a \"start\" section")
	for section: String in data:
		if section == EDITOR_KEY:
			continue
		var steps: Variant = data[section]
		if not steps is Array:
			problems.append("%s\"%s\" must be a list of steps" % [where, section])
			continue
		if steps.is_empty():
			problems.append("%s\"%s\" has no steps (the talk would just end)" % [where, section])
		for i in steps.size():
			_check_step(steps[i], data, "%s%s, step %d" % [where, section, i + 1], problems)
	_check_reachable(data, where, problems)
	return problems

static func _check_step(step: Variant, data: Dictionary, at: String, problems: Array[String]) -> void:
	if not step is Dictionary:
		problems.append(at + ": not an object")
	elif step.has("say"):
		_check_text(step["say"], at, problems)
	elif step.has("ask"):
		_check_text(step["ask"], at, problems)
		var choices: Variant = step.get("choices", [])
		if not choices is Array or choices.is_empty():
			problems.append(at + ": \"ask\" needs at least one choice")
			return
		if choices.size() > Runner.MAX_CHOICES:
			problems.append("%s: %d choices, the dialogue box fits %d" % [at, choices.size(), Runner.MAX_CHOICES])
		for choice: Variant in choices:
			if not choice is Dictionary or str(choice.get("label", "")).strip_edges() == "":
				problems.append(at + ": a choice has no label")
			else:
				_check_action(choice, data, "%s, choice \"%s\"" % [at, choice["label"]], problems)
	elif step.has("do") or step.has("goto"):
		_check_action(step, data, at, problems)
	else:
		problems.append(at + ": needs \"say\", \"ask\", \"do\" or \"goto\"")


static func _check_text(text: Variant, at: String, problems: Array[String]) -> void:
	if str(text).strip_edges() == "":
		problems.append(at + ": has no text")

static func _check_action(entry: Dictionary, data: Dictionary, at: String, problems: Array[String]) -> void:
	var deed := str(entry.get("do", ""))
	if deed != "" and not ACTIONS.has(deed):
		problems.append("%s: unknown \"do\": \"%s\"" % [at, deed])
	var target := str(entry.get("goto", ""))
	if target == EDITOR_KEY or (target != "" and not data.has(target)):
		problems.append("%s: goes to \"%s\", which doesn't exist" % [at, target])

static func _check_reachable(data: Dictionary, where: String, problems: Array[String]) -> void:
	if not data.has("start"):
		return
	var reached := {"start": true}
	var todo: Array = ["start"]
	while not todo.is_empty():
		for target: String in _targets(data.get(todo.pop_back(), [])):
			if data.has(target) and not reached.has(target):
				reached[target] = true
				todo.append(target)
	for section: String in data:
		if section != EDITOR_KEY and not reached.has(section):
			problems.append("%s\"%s\" is never reached from start" % [where, section])

static func _targets(steps: Variant) -> Array:
	var out := []
	if not steps is Array:
		return out
	for step: Variant in steps:
		if not step is Dictionary:
			continue
		out.append(str(step.get("goto", "")))
		var choices: Variant = step.get("choices", [])
		if choices is Array:
			for choice: Variant in choices:
				if choice is Dictionary:
					out.append(str(choice.get("goto", "")))
	return out