class_name GameTooltip
extends VBoxContainer
## The themed tooltip. Godot's own tooltip is an OS-styled popup, so every control that
## wants one returns this from `Control._make_custom_tooltip()` instead.
##
## This is the *contents* only, deliberately: the engine parents whatever
## `_make_custom_tooltip()` returns into a `PopupPanel` of its own, so a panel here would
## draw a second frame inside the engine's. The frame comes from the theme's `TooltipPanel`
## entry instead, which is the same 9-patch every other panel uses.
##
## It carries three registers at once -- a name, figures, and prose -- and the theme has
## exactly one font size, so they are told apart by colour: the name in accent, the figures
## dim, a reason the ability cannot be used in the danger colour, the description in body
## text, with a rule between the figures and the prose.
##
## Subwindows are embedded, so the popup is laid out inside the main viewport and the
## project's integer stretch scales it with everything else rather than leaving it at 1x.
## The engine keeps it on screen: horizontally it slides back from the edge, vertically it
## flips above the cursor when there is no room below. `MAX_WIDTH` is what stops it needing
## to slide far.

const SCENE := preload("res://ui/tooltip/game_tooltip.tscn")

## Widest the tooltip is allowed to get, in design pixels. More than roughly a third of the
## 640px viewport has nowhere to sit beside the right edge.
const MAX_WIDTH := 180

## Called while the tooltip is open to re-compose its lines, or null to leave it static.
##
## A figure can move while a tooltip is still on screen -- a use spent, an action paid,
## moves left -- and a tooltip quoting a number the command layer has already moved past is
## a tooltip that lies. Godot exposes no way to dismiss an open tooltip, so rather than
## fight for one the tooltip keeps itself true.
var refresh: Callable = Callable()

## How often the lines are re-composed while open, in seconds. Fast enough that nothing
## visibly lags, slow enough that composing strings is not per-frame work.
const REFRESH_SEC := 0.1

## Set before the node enters the tree; applied in `_ready`, which is the only place the
## children are resolvable. Nothing is written to a label before then, so a tooltip never
## measures or draws the scene's placeholder text.
var _lines: TooltipText.Lines = null


## Builds a tooltip for `lines`. Call this from `_make_custom_tooltip()` and return the
## result; the engine owns and frees it.
static func build(lines: TooltipText.Lines) -> GameTooltip:
	var tooltip: GameTooltip = SCENE.instantiate()
	tooltip.set_lines(lines)
	return tooltip


## Builds a prose-only tooltip, for a control with no figures to report.
static func build_text(text: String) -> GameTooltip:
	var lines := TooltipText.Lines.new()
	lines.description = text
	return build(lines)


func _ready() -> void:
	_apply()
	if refresh.is_valid():
		var timer := Timer.new()
		timer.wait_time = REFRESH_SEC
		# The tooltip must keep telling the truth while the game is paused, where it is
		# most likely to be read at leisure.
		timer.process_mode = Node.PROCESS_MODE_ALWAYS
		timer.timeout.connect(_recompose)
		add_child(timer)
		timer.start()


func _recompose() -> void:
	if not refresh.is_valid():
		return
	var lines: Variant = refresh.call()
	if lines is TooltipText.Lines:
		_lines = lines
		_apply()


## Safe to call before or after the node is in the tree.
func set_lines(lines: TooltipText.Lines) -> void:
	_lines = lines
	if is_node_ready():
		_apply()


func _apply() -> void:
	var lines := _lines if _lines != null else TooltipText.Lines.new()
	_set_line($Name, lines.name)
	_set_line($Figures, lines.figures_text())
	_set_line($Unavailable, lines.unavailable)
	_set_line($Description, lines.description)
	# The rule separates the figures from the prose, so it is only there when both exist.
	($Rule as HSeparator).visible = ($Figures as Label).visible and ($Description as Label).visible


## An empty register is hidden rather than left as a blank line taking vertical space.
func _set_line(label: Label, text: String) -> void:
	label.text = text
	label.visible = text != ""
