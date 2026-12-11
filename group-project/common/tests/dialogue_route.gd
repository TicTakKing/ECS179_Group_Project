class_name DialogueRoute
extends RefCounted
## Finds and plays the choices that take a dialogue file to a fight, a recruit or a goodbye
## Tests use it so they don't hard-code which option is which as the lines get rewritten
## Mirrors DialogueRunner: a choice or step does its "do" before its "goto", and a fight ends the talk at once
## A recruit keeps talking until the queue runs out, and a leave clears what's still queued


## The choice indices, in order, that reach `goal` from the file's start section, or null when none does
## `goal` is "fight", "recruit", or "leave" for any ending with neither
static func find(path: String, goal: String) -> Variant:
	var file := load(path) as JSON
	if file == null or not file.data is Dictionary:
		return null
	var sections: Dictionary = file.data
	# Breadth-first over where the talk stands: the section, the line it's on, and whether a recruit happened
	var queue: Array = [["start", 0, false, []]]
	var seen := {}
	while not queue.is_empty():
		var state: Array = queue.pop_front()
		var section: String = state[0]
		var index: int = state[1]
		var recruited: bool = state[2]
		var picks: Array = state[3]
		var key := "%s:%d:%s" % [section, index, recruited]
		if seen.has(key):
			continue
		seen[key] = true
		var steps: Array = sections.get(section, [])
		if index >= steps.size():
			if goal == ("recruit" if recruited else "leave"):
				return picks
			continue
		var step: Dictionary = steps[index]
		if step.has("ask"):
			var choices: Array = step.get("choices", [])
			for i in choices.size():
				var after: Variant = _after(choices[i], section, index, recruited, goal, picks + [i])
				if after is Array and after.size() == 1:
					return after[0]
				if after is Array:
					queue.append(after)
		elif step.has("do") or step.has("goto"):
			var after: Variant = _after(step, section, index, recruited, goal, picks)
			if after is Array and after.size() == 1:
				return after[0]
			if after is Array:
				queue.append(after)
		else:
			queue.append([section, index + 1, recruited, picks])
	return null


## Talks through `runner` along `picks`: Continue past a line with no choices, the next pick at one with choices
## Stops once the talk ends or the picks run out
static func drive(runner: Node, picks: Array) -> void:
	var next := 0
	for _step in 400:
		if not runner.is_talking():
			return
		if (runner.current_line()["choices"] as Array).is_empty():
			runner.advance()
		elif next < picks.size():
			runner.choose(picks[next])
			next += 1
		else:
			return


## Where an entry's "do" and "goto" leave the talk
## Returns [picks] when that reaches the goal, a state to search from when the talk goes on, or null for another ending
static func _after(entry: Dictionary, section: String, index: int, recruited: bool, goal: String,
		picks: Array) -> Variant:
	var deed := String(entry.get("do", ""))
	var target := String(entry.get("goto", ""))
	if deed == "fight":
		return [picks] if goal == "fight" else null
	var now_recruited := recruited or deed == "recruit"
	if target != "":
		return [target, 0, now_recruited, picks]
	if deed == "leave":
		return [picks] if goal == ("recruit" if now_recruited else "leave") else null
	return [section, index + 1, now_recruited, picks]
