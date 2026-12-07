extends Node2D
## An objective panel and a short floor trail pointing toward the next encounter.

const CUE_STEPS := 6
const FAR_ARROW_OPACITY := 0.35
const GOLD := Color("#f6cf79")
const SHADOW := Color("#212033")
const TRAIL_SHADER := preload("res://common/shaders/grid_overlay.gdshader")
const LIFT := GridOverlay.LIFT
const CHECKLIST_ICON_SIZE := 14.0
const CHECKLIST_GAP := 4.0

var route: Array[Vector2i] = []
var _panel: Panel
var _instructions: Label
var _instruction_width := 0.0
var _exit_cell := Vector2i(-1, -1)
var _exit_label: Label
var _ground: MeshInstance3D
var _characters: Node3D
var _party_hud: PartyHud
var _check_labels: Array[Label] = []
var _check_icons: Array[TextureRect] = []
var _checklist: Array[bool] = []
var _done_icon := AtlasTexture.new()
var _waiting_icon := AtlasTexture.new()


func _ready() -> void:
	# Place the panels after the world labels and projected sprites update.
	process_priority = 11
	_characters = get_node_or_null(^"../../Characters") as Node3D
	_party_hud = get_node_or_null(^"../../../UI/PartyHud") as PartyHud
	_ground = MeshInstance3D.new()
	_ground.name = &"GroundTrail"
	_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = TRAIL_SHADER
	_ground.material_override = material
	add_child(_ground)
	visibility_changed.connect(_update_ground_visibility)
	_panel = Panel.new()
	_panel.theme_type_variation = &"PanelContainer"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_instructions = Label.new()
	_instructions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_instructions)
	_done_icon.atlas = TurnOrderBar.SHEET
	_done_icon.region = TurnOrderBar.DONE_REGION
	_waiting_icon.atlas = TurnOrderBar.SHEET
	_waiting_icon.region = TurnOrderBar.WAITING_REGION
	var steps := [
		"Select %s (You)." % PartyManager.HERO.display_name,
		"Press Q or E to rotate.",
		"Scroll to zoom.",
	]
	for step in steps:
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size = Vector2.ONE * CHECKLIST_ICON_SIZE
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel.add_child(icon)
		_check_icons.append(icon)
		var label := Label.new()
		label.text = step
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel.add_child(label)
		_check_labels.append(label)
	_exit_label = Label.new()
	_exit_label.text = "Exit to Floor 2"
	_exit_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_exit_label.theme_type_variation = &"WorldLabel"
	_exit_label.add_theme_color_override(&"font_color", GOLD)
	add_child(_exit_label)
	hide()


func update_route(
	path: Array[Vector2i], target_name: String, exit_cell := Vector2i(-1, -1),
	loading := false, setup_hint := "", checklist: Array[bool] = [], tutorial_complete := false,
) -> void:
	var ground_changed := route != path or _exit_cell != exit_cell
	route = path
	_exit_cell = exit_cell
	if ground_changed:
		_rebuild_ground()
	# Typed on both paths, since an untyped [] from a ternary fails the Array[bool] assignment
	var visible_checklist: Array[bool] = []
	if not loading:
		visible_checklist = checklist
	if visible_checklist != _checklist:
		_checklist = visible_checklist.duplicate()
		_instruction_width = 0.0
	var has_exit := _exit_cell.x >= 0
	var exit_without_route := has_exit and route.is_empty() and setup_hint.is_empty() and _checklist.is_empty()
	var exit_prompt := target_name == "Exit to Floor 2" or exit_without_route
	var fight_prompt := not route.is_empty() and not tutorial_complete
	_panel.visible = loading or not setup_hint.is_empty() or not _checklist.is_empty() or exit_prompt or fight_prompt
	visible = _panel.visible or not route.is_empty() or has_exit
	var instructions := ""
	var hero_name: String = PartyManager.HERO.display_name
	if loading:
		instructions = "Generating Floor 2..."
	elif exit_without_route:
		instructions = "Move %s onto Exit to Floor 2." % hero_name
	elif target_name == "Exit to Floor 2":
		instructions = "Follow the arrows with %s.\nStep onto Exit to Floor 2." % hero_name
	elif fight_prompt:
		instructions = "Follow the arrows with %s.\nStep onto %s to fight." % [hero_name, target_name]
	if not setup_hint.is_empty() and not loading:
		instructions = setup_hint if instructions.is_empty() else setup_hint + "\n" + instructions
	if _panel.visible and not loading and not tutorial_complete and _checklist.is_empty():
		instructions += "\nPress Q or E to rotate the camera."
		instructions += "\nScroll to zoom in or out."
	_size_instructions(instructions)


func _process(_delta: float) -> void:
	if not GameManager.is_state(GameManager.State.EXPLORATION):
		return
	var camera := get_viewport().get_camera_3d()
	_exit_label.visible = visible and camera != null and _exit_cell.x >= 0
	if _exit_label.visible:
		var world := IsoMetrics.cell_to_world(_exit_cell)
		var point := IsoMetrics.camera_to_screen(
			camera.unproject_position(world), get_viewport_rect().size)
		_exit_label.visible = (
			not camera.is_position_behind(world) and get_viewport_rect().has_point(point))
		_exit_label.position = point - Vector2(_exit_label.size.x / 2.0, _exit_label.size.y + 12.0)
	_place_panels()


func _place_panels() -> void:
	var viewport := get_viewport_rect()
	var obstacles: Array[Rect2] = []
	if _characters != null:
		for actor in _characters.get_children():
			var sprite := actor.get_node_or_null(^"Artwork") as AnimatedSprite2D
			if sprite == null or not sprite.is_visible_in_tree():
				continue
			var frames := sprite.sprite_frames
			if frames == null or not frames.has_animation(sprite.animation):
				continue
			var texture := frames.get_frame_texture(sprite.animation, sprite.frame)
			if texture == null:
				continue
			var body := Rect2(sprite.position + sprite.offset * sprite.scale,
				texture.get_size() * sprite.scale)
			if viewport.intersects(body):
				obstacles.append(body.grow(3.0))
	for node in get_parent().get_children():
		if node is Label and node.is_visible_in_tree():
			obstacles.append(node.get_global_rect().grow(3.0))
	if _exit_label.is_visible_in_tree():
		obstacles.append(_exit_label.get_global_rect().grow(3.0))
	var margin := ExplorationHudLayout.MARGIN
	if _panel.is_visible_in_tree():
		_size_instructions(_instructions.text)
	if _party_hud != null and _party_hud.is_visible_in_tree():
		_party_hud.position = ExplorationHudLayout.place(
			viewport, _party_hud.size, Vector2.ONE * margin, _party_hud.position, obstacles)
		obstacles.append(_party_hud.get_global_rect().grow(margin))
	if _panel.is_visible_in_tree():
		var preferred := Vector2(viewport.end.x - _panel.size.x - margin, margin)
		_panel.position = ExplorationHudLayout.place(viewport, _panel.size, preferred, _panel.position, obstacles)


func _size_instructions(text: String) -> void:
	var style := _panel.get_theme_stylebox(&"panel")
	var padding := style.get_minimum_size()
	var width := floorf(clampf(get_viewport_rect().size.x - 2.0 * ExplorationHudLayout.MARGIN
		- padding.x, 1.0, 280.0))
	if _instruction_width == width and _instructions.text == text:
		return
	_instruction_width = width
	# Set a definite line width before breaking the text. A wrapping Label in a
	# PanelContainer can size itself from a zero-width first layout pass.
	var offset := style.get_offset()
	var y := offset.y
	for i in range(_check_labels.size()):
		var show_step := i < _checklist.size()
		var icon := _check_icons[i]
		var label := _check_labels[i]
		icon.visible = show_step
		label.visible = show_step
		if not show_step:
			continue
		icon.texture = _done_icon if _checklist[i] else _waiting_icon
		var indent := CHECKLIST_ICON_SIZE + CHECKLIST_GAP
		label.position = Vector2(offset.x + indent, y)
		label.size.x = maxf(1.0, width - indent)
		label.size.y = _text_height(label)
		icon.position = Vector2(offset.x, y + maxf(0.0, (_line_height(label) - CHECKLIST_ICON_SIZE) * 0.5))
		y += maxf(CHECKLIST_ICON_SIZE, label.size.y)
	if not _checklist.is_empty() and not text.is_empty():
		y += CHECKLIST_GAP
	_instructions.position = Vector2(offset.x, y)
	_instructions.size.x = width
	_instructions.text = text
	_instructions.visible = not text.is_empty()
	_instructions.size = Vector2(width, _text_height(_instructions))
	var footer_height := _instructions.size.y if _instructions.visible else 0.0
	_panel.size = Vector2(width + padding.x, y - offset.y + footer_height + padding.y)


func _line_height(label: Label) -> float:
	return label.get_theme_font(&"font").get_height(label.get_theme_font_size(&"font_size"))


func _text_height(label: Label) -> float:
	var lines := label.get_line_count()
	return ceilf(lines * _line_height(label)
		+ maxi(0, lines - 1) * label.get_theme_constant(&"line_spacing"))


func _update_ground_visibility() -> void:
	_ground.visible = is_visible_in_tree()


func _rebuild_ground() -> void:
	if route.size() < 2 and _exit_cell.x < 0:
		_ground.mesh = null
		return
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	if _exit_cell.x >= 0:
		var center := Vector2(_exit_cell) + Vector2(0.5, 0.5)
		var diamond := PackedVector2Array([
			center + Vector2(0.0, -0.22), center + Vector2(0.28, 0.0),
			center + Vector2(0.0, 0.22), center + Vector2(-0.28, 0.0),
		])
		_add_stroke(surface, diamond, 0.08, SHADOW, true)
		_add_stroke(surface, diamond, 0.05, GOLD, true)
	for i in range(1, mini(route.size(), CUE_STEPS + 1)):
		if route[i] == _exit_cell:
			continue
		var direction := Vector2(route[i] - route[i - 1]).normalized()
		var center := Vector2(route[i]) + Vector2(0.5, 0.5)
		var tip := center + direction * 0.08
		var base := center - direction * 0.08
		var wing := direction.orthogonal() * 0.13
		var arrow := PackedVector2Array([base + wing, tip, base - wing])
		var progress := float(i - 1) / (CUE_STEPS - 1)
		var opacity := lerpf(1.0, FAR_ARROW_OPACITY, progress)
		_add_stroke(surface, arrow, 0.065, Color(SHADOW, opacity))
		_add_stroke(surface, arrow, 0.034, Color(GOLD, opacity))
	_ground.mesh = surface.commit()


static func _add_stroke(
	surface: SurfaceTool, points: PackedVector2Array, half_width: float, color: Color,
	closed := false,
) -> void:
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var count := points.size()
	for i in range(count):
		var prev := i - 1 if i > 0 else (count - 1 if closed else i)
		var next := i + 1 if i < count - 1 else (0 if closed else i)
		var incoming := (points[i] - points[prev]).normalized().orthogonal()
		var outgoing := (points[next] - points[i]).normalized().orthogonal()
		var normal := (incoming + outgoing).normalized()
		var segment_normal := outgoing if outgoing != Vector2.ZERO else incoming
		var offset := normal * half_width / maxf(normal.dot(segment_normal), 0.5)
		left.append(points[i] + offset)
		right.append(points[i] - offset)
	for i in range(count if closed else count - 1):
		var next := (i + 1) % count
		for point in [left[i], right[i], right[next], left[i], right[next], left[next]]:
			surface.set_color(color)
			surface.set_uv(Vector2(0.5, 0.5))
			surface.add_vertex(Vector3(point.x * IsoMetrics.CELL, LIFT, point.y * IsoMetrics.CELL))
