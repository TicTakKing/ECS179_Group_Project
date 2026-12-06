extends Node2D
## A short trail on the current camera view, pointing toward the next encounter.

const CUE_STEPS := 6
const FAR_ARROW_OPACITY := 0.35
const GOLD := Color("#f6cf79")
const SHADOW := Color("#212033")

var route: Array[Vector2i] = []
var _panel: PanelContainer
var _instructions: Label
var _exit_cell := Vector2i(-1, -1)
var _exit_label: Label


func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_instructions = Label.new()
	_instructions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_instructions)
	_exit_label = Label.new()
	_exit_label.text = "Exit to Floor 2"
	_exit_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_exit_label.theme_type_variation = &"WorldLabel"
	_exit_label.add_theme_color_override(&"font_color", GOLD)
	add_child(_exit_label)
	hide()


func update_route(
	path: Array[Vector2i], target_name: String, exit_cell := Vector2i(-1, -1),
	loading := false, suggest_recruiting := false,
) -> void:
	route = path
	_exit_cell = exit_cell
	_panel.visible = loading or suggest_recruiting or not route.is_empty() or _exit_cell.x >= 0
	visible = _panel.visible
	var instructions := ""
	if loading:
		instructions = "Generating Floor 2..."
	elif route.is_empty() and _exit_cell.x >= 0:
		instructions = "Move Hero onto Exit to Floor 2."
	elif target_name == "Exit to Floor 2":
		instructions = "Follow the arrows with Hero.\nStep onto Exit to Floor 2."
	elif not route.is_empty():
		instructions = "Follow the arrows with Hero.\nStep onto %s to fight." % target_name
	if suggest_recruiting and not loading:
		var hint := "Talk to nearby adventurers.\nInvite them to join before your first fight."
		instructions = hint if instructions.is_empty() else hint + "\n" + instructions
	_instructions.text = instructions
	_panel.reset_size()


func _process(_delta: float) -> void:
	if not visible:
		return
	_panel.position = Vector2(maxf(6.0, get_viewport_rect().size.x - _panel.size.x - 6.0), 6.0)
	var camera := get_viewport().get_camera_3d()
	_exit_label.visible = camera != null and _exit_cell.x >= 0
	if _exit_label.visible:
		var world := IsoMetrics.cell_to_world(_exit_cell)
		var point := IsoMetrics.camera_to_screen(
			camera.unproject_position(world), get_viewport_rect().size)
		_exit_label.visible = (
			not camera.is_position_behind(world) and get_viewport_rect().has_point(point))
		_exit_label.position = point - Vector2(_exit_label.size.x / 2.0, _exit_label.size.y + 12.0)
	queue_redraw()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var viewport_size := get_viewport_rect().size
	if _exit_label.visible:
		var point := IsoMetrics.camera_to_screen(
			camera.unproject_position(IsoMetrics.cell_to_world(_exit_cell)), viewport_size)
		var diamond := PackedVector2Array([
			point + Vector2(0, -7), point + Vector2(9, 0), point + Vector2(0, 7),
			point + Vector2(-9, 0), point + Vector2(0, -7),
		])
		draw_polyline(diamond, SHADOW, 5.0)
		draw_polyline(diamond, GOLD, 3.0)
	for i in range(1, mini(route.size(), CUE_STEPS + 1)):
		var start := IsoMetrics.cell_to_world(route[i - 1])
		var end := IsoMetrics.cell_to_world(route[i])
		if camera.is_position_behind(start) or camera.is_position_behind(end):
			continue
		var from := IsoMetrics.camera_to_screen(camera.unproject_position(start), viewport_size)
		var to := IsoMetrics.camera_to_screen(camera.unproject_position(end), viewport_size)
		var direction := (to - from).normalized()
		var tip := from.lerp(to, 0.6) + direction * 2.0
		var base := tip - direction * 5.0
		var wing := direction.orthogonal() * 4.0
		var arrow := PackedVector2Array([base + wing, tip, base - wing])
		var progress := float(i - 1) / (CUE_STEPS - 1)
		var opacity := lerpf(1.0, FAR_ARROW_OPACITY, progress)
		draw_polyline(arrow, Color(SHADOW, opacity), 4.0)
		draw_polyline(arrow, Color(GOLD, opacity), 2.0)
