class_name DialogueBox
extends Control
## The dialogue box: a view on a conversation `DialogueRunner` already owns.
##
## It opens on `EventBus.dialogue_started` and closes on `EventBus.dialogue_finished`, and
## it decides neither. What it does own is the presentation: the line revealed a character
## at a time, a press skipping to the end of it, the choice list held back until the line
## has finished, and the cursor the player moves through that list.
##
## Committing a row calls the runner's public API rather than emitting the outcome itself,
## so the rules about what a choice means stay in one place.
##
## The runner exposes exactly two outcomes -- recruit and fight -- and `DialogueTree`'s
## `outcome_for_choice()` is still a stub that ignores which row was picked, so a tree with
## more than those two branches has nowhere to send rows three and up. Such a row is still
## drawn, and committing it warns rather than silently doing nothing; see SPEC.md.

## Where narrative trees are looked up, by `npc_id`. Nothing is there yet, which is why
## there is a fallback line below.
const TREE_DIR := "res://common/data/dialogue"

## Outcomes the runner can actually deliver. These mirror `DialogueRunner`'s own constants,
## which are not reachable by name because that script declares no `class_name`.
const OUTCOME_RECRUIT := &"recruit"
const OUTCOME_COMBAT := &"combat"

## Reveal speed, characters per second. Slow enough to read as typing, fast enough that
## nobody reaches for the skip on every line.
@export var chars_per_second: float = 45.0

## The `DialogueRunner` whose `choose_*` methods a committed row calls. Left unset the box
## still runs -- it just cannot deliver an outcome, and says so once.
@export var runner_path: NodePath = ^"../../DialogueRunner"

## The `InputController` whose intents drive the box. Nothing here reads `Input` directly,
## which is what keeps rebinding a key a project-settings change (#14).
@export var input_path: NodePath = ^"../../InputController"

@onready var _speaker_tab: PanelContainer = $Fill/Columns/Left/SpeakerTab
@onready var _speaker_name: Label = $Fill/Columns/Left/SpeakerTab/Name
@onready var _portrait: TextureRect = $Fill/Columns/Left/PortraitFrame/Portrait
@onready var _line: Label = $Fill/Columns/Right/Line
@onready var _rule: TextureRect = $Fill/Columns/Right/Rule
@onready var _choices: ChoiceList = $Fill/Columns/Right/Choices

var _runner: Node = null
## The NPC the last `dialogue_started` named, held until the state machine agrees the
## conversation is actually open.
var _pending_npc: StringName = &""
## Characters of the current line revealed so far. Fractional so the reveal does not step
## in whole frames at low speeds.
var _revealed: float = 0.0
var _line_length: int = 0


func _ready() -> void:
	visible = false
	# Nothing here is interactive except the choice rows, which take their own clicks.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_runner = get_node_or_null(runner_path)
	if _runner == null:
		push_warning("DialogueBox: no DialogueRunner at '%s'; choices cannot be delivered" % runner_path)
	EventBus.dialogue_started.connect(_on_dialogue_started)
	EventBus.dialogue_finished.connect(_on_dialogue_finished)
	# The box follows the state machine, not the announcement. `dialogue_started` is only a
	# request: `DialogueRunner` refuses it from anywhere but exploration, and anything may
	# emit it. Opening on the state instead means the box cannot appear over a fight, and
	# it does not depend on this node connecting after the runner does.
	EventBus.state_changed.connect(_on_state_changed)
	_choices.chosen.connect(_on_chosen)
	var input := get_node_or_null(input_path) as InputController
	if input != null:
		input.confirm_pressed.connect(advance)
		input.navigate_requested.connect(_on_navigate)
	else:
		push_warning("DialogueBox: no InputController found; the box cannot be driven")


func _process(delta: float) -> void:
	if not is_revealing():
		set_process(false)
		_on_line_finished()
		return
	_revealed += chars_per_second * delta
	_line.visible_characters = mini(int(_revealed), _line_length)


## True while the line is still appearing. The choice list stays hidden until it is false,
## so nobody answers a question they have not read.
func is_revealing() -> bool:
	return _revealed < float(_line_length)


## Shows `text` as `speaker`, with one row per entry in `labels`. `outcomes` is parallel to
## `labels`. Public so a test, or narrative tooling, can drive the box without a runner.
func show_conversation(
	speaker: String,
	text: String,
	labels: PackedStringArray = PackedStringArray(),
	outcomes: Array[StringName] = [],
	portrait: Texture2D = null
) -> void:
	_set_speaker(speaker)
	_portrait.texture = portrait
	_line.text = text
	_line_length = text.length()
	_revealed = 0.0
	_line.visible_characters = 0
	_choices.set_choices(labels, outcomes)
	_choices.visible = false
	_rule.visible = false
	visible = true
	set_process(_line_length > 0)
	if _line_length == 0:
		_on_line_finished()


## An empty name empties the tab rather than hiding it: an empty framed box reads as a
## graphical glitch, but a hidden one leaves the layout, and the portrait under it would
## jump up by the tab's height on a narration line and back down on the next named one.
## Faded out keeps the slot.
func _set_speaker(speaker: String) -> void:
	_speaker_name.text = speaker
	_speaker_tab.modulate.a = 1.0 if speaker != "" else 0.0
	# Invisible, but still in the layout and still a Control: it must not quietly eat a
	# click meant for whatever is behind it.
	_speaker_tab.mouse_filter = (
		Control.MOUSE_FILTER_IGNORE if speaker == "" else Control.MOUSE_FILTER_STOP
	)


## One press: finish the line if it is still appearing, otherwise commit the current row.
## Skipping first and committing second is what stops a fast double press from answering a
## question the player never saw.
func advance() -> void:
	if not visible:
		return
	if is_revealing():
		skip_reveal()
		return
	_choices.commit()


## Jumps to the end of the current line.
func skip_reveal() -> void:
	_revealed = float(_line_length)
	_line.visible_characters = -1
	set_process(false)
	_on_line_finished()


func _on_navigate(step: Vector2i) -> void:
	# The choices run across the box, so left and right walk them. Up and down are mapped
	# onto the same walk -- up and left both mean the previous choice, down and right the
	# next -- because a player reaching for a d-pad should not have to know which axis the
	# list happens to run along. A diagonal counts as its horizontal half.
	var walk := step.x if step.x != 0 else step.y
	if not visible or walk == 0 or not _choices.visible:
		return
	_choices.navigate(walk)


func _on_line_finished() -> void:
	_line.visible_characters = -1
	var has_choices := not _choices.is_empty()
	_choices.visible = has_choices
	_rule.visible = has_choices


func _on_chosen(index: int, outcome: StringName) -> void:
	match outcome:
		OUTCOME_RECRUIT:
			_call_runner(&"choose_recruit", outcome)
		OUTCOME_COMBAT:
			_call_runner(&"choose_fight", outcome)
		_:
			# The gap recorded in SPEC: the runner has no `choose(index)`, so this row
			# cannot be delivered. Say which row, rather than appearing to hang.
			push_warning(
				"DialogueBox: choice %d carries outcome '%s', which DialogueRunner cannot deliver"
				% [index, outcome]
			)


func _call_runner(method: StringName, outcome: StringName) -> void:
	if _runner == null or not _runner.has_method(method):
		push_warning("DialogueBox: cannot deliver outcome '%s'" % outcome)
		return
	_runner.call(method)


func _on_dialogue_started(npc_id: StringName) -> void:
	_pending_npc = npc_id
	# Already in DIALOGUE means the runner let this one through before the box heard about
	# it, so there is no state change left to wait for.
	if GameManager.is_state(GameManager.State.DIALOGUE):
		_open(npc_id)


func _on_state_changed(new_state: int) -> void:
	if new_state == GameManager.State.DIALOGUE:
		if _pending_npc != &"":
			_open(_pending_npc)
		return
	# Any other state ends the conversation, however it ended: an outcome, a refused
	# transition, a restart. The box never stays up over a view it does not belong to.
	_close()


func _open(npc_id: StringName) -> void:
	_pending_npc = &""
	var tree := _load_tree(npc_id)
	if tree != null and show_tree_node(npc_id, tree, 0):
		return
	# No narrative tree for this NPC yet. Offer the two outcomes the runner does have,
	# rather than an empty box, and keep the speaker name derivation the same as the
	# runner's own so the two cannot disagree about who is talking.
	show_conversation(
		_display_name(npc_id),
		"%s sizes you up." % _display_name(npc_id),
		PackedStringArray(["Ask them to join you", "Draw your sword"]),
		[OUTCOME_RECRUIT, OUTCOME_COMBAT]
	)


## Shows node `index` of `tree`, or returns false and leaves the box alone if that node
## cannot be shown. Public so the fallback path can be tested without writing a resource
## into the project. A node the player could not get out of is worse than no tree at all:
## the runner has already moved the game into DIALOGUE by this point, and only an outcome
## moves it back out, so a node with no choices would strand the game there.
func show_tree_node(npc_id: StringName, tree: DialogueTree, index: int) -> bool:
	if index < 0 or index >= tree.nodes.size():
		push_warning("DialogueBox: %s has no node %d" % [tree.resource_path, index])
		return false
	var node: Dictionary = tree.nodes[index]
	var raw_choices: Variant = node.get("choices", [])
	if not (raw_choices is Array) or (raw_choices as Array).is_empty():
		push_warning(
			"DialogueBox: node %d of %s offers no choices, so nothing could end the "
			% [index, tree.resource_path]
			+ "conversation; falling back"
		)
		return false
	var labels: PackedStringArray = []
	var outcomes: Array[StringName] = []
	for choice: Variant in raw_choices as Array:
		if not (choice is Dictionary):
			push_warning("DialogueBox: a choice in node %d of %s is not a Dictionary"
				% [index, tree.resource_path])
			return false
		var entry := choice as Dictionary
		labels.append(String(entry.get("label", "...")))
		outcomes.append(_outcome_of(entry))
	# DialogueTree carries no portrait or display name, only `npc_id` (SPEC, open
	# questions), so both still come from the id.
	show_conversation(_display_name(npc_id), String(node.get("text", "")), labels, outcomes)
	return true


## A choice's own outcome, or nothing. `DialogueTree.outcome_for_choice()` is deliberately
## not consulted: it is a stub that hands back `default_outcome` -- `recruit` -- for every
## row, so asking it would quietly recruit the NPC off a row meant to say "tell me more".
## An undeliverable row is drawn and warned about instead; that is the gap, visible.
static func _outcome_of(choice: Dictionary) -> StringName:
	var raw: Variant = choice.get("outcome", &"")
	if raw is StringName:
		return raw
	if raw is String:
		return StringName(raw)
	return &""


func _load_tree(npc_id: StringName) -> DialogueTree:
	var path := "%s/%s.tres" % [TREE_DIR, String(npc_id)]
	if not ResourceLoader.exists(path):
		return null
	return load(path) as DialogueTree


## Mirrors `DialogueRunner._member_for_npc`, which names an NPC by capitalising its id.
func _display_name(npc_id: StringName) -> String:
	return String(npc_id).capitalize()


func _on_dialogue_finished(_outcome: StringName) -> void:
	_close()


func _close() -> void:
	_pending_npc = &""
	visible = false
	set_process(false)
