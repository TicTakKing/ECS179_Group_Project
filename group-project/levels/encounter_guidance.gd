extends Node2D
## A short trail on the current camera view, pointing toward the next encounter.

const CUE_STEPS := 6
const GOLD := Color("#f6cf79")
const SHADOW := Color("#212033")

var route: Array[Vector2i] = []
var _panel: PanelContainer
var _instructions: Label


func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_instructions = Label.new()
	_instructions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_instructions)
	hide()


func update_route(path: Array[Vector2i], target_name: String) -> void:
	route = path
	visible = not route.is_empty()
	if visible:
		_instructions.text = "Follow the arrows with Hero.\nStep onto %s to fight." % target_name


func _process(_delta: float) -> void:
	if not visible:
		return
	_panel.position = Vector2(maxf(6.0, get_viewport_rect().size.x - _panel.size.x - 6.0), 6.0)
	queue_redraw()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var viewport_size := get_viewport_rect().size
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
		draw_polyline(arrow, SHADOW, 4.0)
		draw_polyline(arrow, GOLD, 2.0)
