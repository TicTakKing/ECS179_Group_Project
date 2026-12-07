## Holds the half of `ui/tests/state_rig.tscn` that an assertion can judge: that its
## router reaches every state, that it only ever proposes transitions
## `GameManager.TRANSITIONS` allows, and that the sheet overlay's regions come off the
## live Theme rather than a list.
##
##     godot --headless --path . ui/tests/state_rig_contract.tscn
##
## Exits non-zero on failure. What it cannot judge -- whether a tester can find their way
## around the drawer, whether a boxed region sits over the art it names -- is why the rig
## has a window.
extends Node

const StateRigScript := preload("res://ui/tests/state_rig.gd")

var _failures: PackedStringArray = []


func _ready() -> void:
	# A rig script that will not compile hands back nulls, and a run of checks that
	# compare one null to another reports OK while testing nothing. Call the router once
	# and insist on an answer before asserting anything about it.
	var probe = StateRigScript.route(
		GameManager.State.MAIN_MENU, GameManager.State.EXPLORATION
	)
	if probe == null or probe.is_empty():
		printerr("state rig contract: state_rig.gd did not compile, or its router is gone")
		get_tree().quit(1)
		return
	_check_every_state_reachable()
	_check_routes_are_legal()
	_check_no_route_to_self()
	_check_regions_come_from_the_theme()
	_check_sheets_resolve()
	_check_notes_are_current()
	if _failures.is_empty():
		print("state rig contract: OK")
		get_tree().quit(0)
		return
	for failure in _failures:
		printerr("state rig contract: %s" % failure)
	get_tree().quit(1)


func _fail(message: String) -> void:
	_failures.append(message)


## The rig claims a tester can reach every context by clicking. That is only true if the
## router finds a route from everywhere to everywhere -- which is a claim about
## `GameManager.TRANSITIONS`, not about the rig, and the place it will break is someone
## adding a state with no way out.
func _check_every_state_reachable() -> void:
	for from in GameManager.State.values():
		for to in GameManager.State.values():
			if from == to:
				continue
			if StateRigScript.route(from, to).is_empty():
				_fail(
					"no route %s -> %s; the rig cannot reach it"
					% [StateRigScript.state_name(from), StateRigScript.state_name(to)]
				)


## Every hop a route proposes has to be in the table. A route that is short because it
## skipped a step is the one bug that would make the rig lie about the state machine.
func _check_routes_are_legal() -> void:
	for from in GameManager.State.values():
		for to in GameManager.State.values():
			var hops := StateRigScript.route(from, to)
			if hops.is_empty():
				continue
			if hops[-1] != to:
				_fail(
					"route %s -> %s ends at %s"
					% [
						StateRigScript.state_name(from),
						StateRigScript.state_name(to),
						StateRigScript.state_name(hops[-1]),
					]
				)
			var at: int = from
			for hop in hops:
				var allowed: Array = GameManager.TRANSITIONS.get(at, [])
				if not hop in allowed:
					_fail(
						"route %s -> %s proposes the illegal hop %s -> %s"
						% [
							StateRigScript.state_name(from),
							StateRigScript.state_name(to),
							StateRigScript.state_name(at),
							StateRigScript.state_name(hop),
						]
					)
					break
				at = hop


## `change_state` refuses a move to the state you are in, so a self-route would be a walk
## that cannot take its first step.
func _check_no_route_to_self() -> void:
	for state in GameManager.State.values():
		if not StateRigScript.route(state, state).is_empty():
			_fail("route %s -> itself is not empty" % StateRigScript.state_name(state))


## The overlay's whole claim is that it cannot disagree with what ships, because it reads
## the Theme. Assert that it found the theme's panel and button art, and that each region
## it reports is inside the sheet it was read from.
func _check_regions_come_from_the_theme() -> void:
	var theme := ThemeDB.get_project_theme()
	if theme == null:
		_fail("no project theme; the overlay would have nothing to read")
		return
	var panel := theme.get_stylebox(&"panel", &"PanelContainer") as StyleBoxTexture
	if panel == null:
		_fail("PanelContainer/panel is not a StyleBoxTexture")
		return
	var sheet := panel.texture
	var regions: Array = StateRigScript._regions_for(sheet)
	if regions.is_empty():
		_fail("the combat sheet reports no regions; the overlay would draw nothing")
		return
	var bounds := Rect2(Vector2.ZERO, sheet.get_size())
	var labels: PackedStringArray = []
	for region in regions:
		var rect: Rect2 = region[&"rect"]
		labels.append(region[&"label"])
		if rect.size == Vector2.ZERO:
			_fail("region '%s' is empty" % region[&"label"])
		elif not bounds.encloses(rect):
			_fail(
				"region '%s' at %s falls outside the %s sheet"
				% [region[&"label"], rect, sheet.get_size()]
			)
	# The three turn markers are read off TurnOrderBar rather than the Theme, so they are
	# the ones that would silently vanish if that read broke.
	var joined := " ".join(labels)
	for marker in ["turn done", "turn current", "turn waiting"]:
		if not joined.contains(marker):
			_fail("the overlay lost '%s'; TurnOrderBar's regions are not being read" % marker)


## Each sheet resolves to a path that exists, or to "" -- never to a path that does not
## load.
func _check_sheets_resolve() -> void:
	var found := 0
	for sheet in StateRigScript.SHEETS:
		var path: String = StateRigScript._resolve_sheet(sheet)
		if path == "":
			print(
				"state rig contract: %s sheet not on this branch (%s)"
				% [sheet[&"label"], " / ".join(sheet[&"paths"])]
			)
			continue
		found += 1
		if load(path) == null:
			_fail("%s sheet at %s resolved but will not load" % [sheet[&"label"], path])
	if found == 0:
		_fail("no sheet resolved; the rig's Sheets tab would be empty")


## Every state in `GameManager.State` has a non-empty note, and neither `STATE_NOTES` nor
## `SHEETS` still claims that landed surfaces (menus, dialogue box, pause party panel,
## combat camera) are missing.
func _check_notes_are_current() -> void:
	const STALE_CLAIMS: Array[String] = [
		"pr #33",
		"no camera",
		"no panel",
		"no surface of its own",
		"nothing on this branch",
		"not built here",
		"lands with",
	]
	for state in GameManager.State.values():
		var name := StateRigScript.state_name(state)
		if not StateRigScript.STATE_NOTES.has(state):
			_fail("STATE_NOTES is missing %s" % name)
			continue
		var note := String(StateRigScript.STATE_NOTES[state]).strip_edges()
		if note.is_empty():
			_fail("STATE_NOTES[%s] is empty" % name)
			continue
		var lower := note.to_lower()
		for stale in STALE_CLAIMS:
			if lower.contains(stale):
				_fail("STATE_NOTES[%s] contains stale claim '%s'" % [name, stale])
	for sheet in StateRigScript.SHEETS:
		var label := String(sheet.get(&"label", "?"))
		var note := String(sheet.get(&"note", "")).strip_edges()
		if note.is_empty():
			_fail("SHEETS[%s] note is empty" % label)
			continue
		var lower := note.to_lower()
		for stale in STALE_CLAIMS:
			if lower.contains(stale):
				_fail("SHEETS[%s] note contains stale claim '%s'" % [label, stale])
