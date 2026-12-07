## Checks the teammate material `common/shaders/iso_mesh.tres` (board item #26) against a
## real rendered frame: a one-cell quad wearing it must cover exactly the same pixels as
## the same quad wearing `tile.gdshader`, the floor's own material.
##
## The whole point of the material is that the camera's sqrt(2) clip-space stretch is a
## per-material convention, so a mesh with a stock StandardMaterial3D renders 0.707 as
## tall as everything around it. The scene therefore draws three identical quads, side by
## side, one cell apart in z-alignment:
##     tile.gdshader -- the reference the rest of the world is drawn with
##     iso_mesh.tres -- the material under test
##     StandardMaterial3D -- the control, which should come out squashed
## If the control measures 32px tall too, the measurement is not sensitive to the failure
## it is meant to catch, so the control failing to squash is itself a failure.
##
## Everything is built in code in a 640x480 SubViewport, so no scene outside this folder
## is touched and the measurement does not depend on the window size.
##
## Run from the project root:
##     godot --path . common/tests/iso_mesh_contract.tscn
## It prints the measurements, saves the frame to `user://iso_mesh_contract.png` and exits
## non-zero if anything is off. Under `--headless` no window can draw into a viewport, so
## it checks the shader and material resources, skips the frame readback loudly, and exits
## 0 (non-zero if the resource checks fail).
extends Node

const OUT_PATH := "user://iso_mesh_contract.png"
const MATERIAL_PATH := "res://common/shaders/iso_mesh.tres"
const SHADER_PATH := "res://common/shaders/iso_mesh.gdshader"
const TILE_SHADER_PATH := "res://common/shaders/tile.gdshader"
const INCLUDE_PATH := "res://common/shaders/iso_stretch.gdshaderinc"
## Every world shader lives here, so the shadow-pass guard below can audit all of them
## rather than only the one this contract measures.
const SHADER_DIR := "res://common/shaders/"

## Cells the three quads sit on. Six cells apart, so their 32px footprints cannot touch.
const REFERENCE_CELL := Vector2i(3, 10)
const CANDIDATE_CELL := Vector2i(9, 10)
const CONTROL_CELL := Vector2i(15, 10)
## Ground point the camera is centred on. x is mid-screen, z is the quads' own centre, so
## all three land on whole artwork pixels.
const LOOK_AT := Vector3(10.0, 0.0, 10.5)
const CAMERA_HEIGHT: float = 12.0
## Pixel slack on a measured edge. The quad edges land on exact pixel boundaries, so this
## only absorbs a half-pixel of rasteriser rounding.
const EDGE_TOLERANCE: float = 1.0
## What a squashed quad measures: one cell tall, times cos(45), and no stretch to undo it.
const SQUASHED_PX: float = IsoMetrics.TILE_PX / IsoMetrics.STRETCH

var _failures: int = 0


func _ready() -> void:
	_check_resources()
	_check_shadow_pass_guard()

	if DisplayServer.get_name() == "headless":
		print("rendered frame: SKIPPED (headless display cannot draw into a viewport)")
		print("iso mesh contract: ", "FAILED" if _failures > 0 else "SKIPPED (headless)")
		get_tree().quit(1 if _failures > 0 else 0)
		return

	var viewport: SubViewport = _build_scene()
	# Two full frames, so the quads are in the tree and drawn before the buffer is read.
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var image: Image = viewport.get_texture().get_image()
	if image == null or image.is_empty():
		_failures += 1
		printerr("  FAIL rendered frame: SubViewport returned an empty image")
		print("iso mesh contract: FAILED")
		get_tree().quit(1)
		return
	print("viewport %dx%d" % [image.get_width(), image.get_height()])

	_check_quads(image)

	image.save_png(OUT_PATH)
	print("frame saved to ", ProjectSettings.globalize_path(OUT_PATH))
	print("iso mesh contract: ", "FAILED" if _failures > 0 else "ok")
	get_tree().quit(1 if _failures > 0 else 0)


## Resource-level checks: that the shipped `.tres` really is a ShaderMaterial pointing at
## the shader, and that the shader goes through `iso_clip()`. Runs headless too, so a
## headless batch still catches a broken reference or a dropped include.
func _check_resources() -> void:
	print("shipped material")
	var material := load(MATERIAL_PATH) as ShaderMaterial
	if material == null:
		_failures += 1
		printerr("  FAIL %s does not load as a ShaderMaterial" % MATERIAL_PATH)
		return
	print("  ok  %s loads as a ShaderMaterial" % MATERIAL_PATH)

	var shader: Shader = material.shader
	if shader == null:
		_failures += 1
		printerr("  FAIL the material carries no shader (check load_steps in the .tres)")
		return
	_assert(shader.resource_path == SHADER_PATH,
		"the material's shader is %s" % SHADER_PATH,
		"the material's shader is %s, want %s" % [shader.resource_path, SHADER_PATH])

	var code: String = shader.code
	_assert(code.contains(INCLUDE_PATH),
		"the shader includes iso_stretch.gdshaderinc",
		"the shader does not include %s, so it will render squashed" % INCLUDE_PATH)
	_assert(code.contains("iso_clip("),
		"the shader calls iso_clip()",
		"the shader never calls iso_clip(), so the include does nothing")

	var names: Array[String] = []
	for uniform: Dictionary in shader.get_shader_uniform_list():
		names.append(str(uniform["name"]))
	for wanted: String in ["albedo", "albedo_color", "alpha_scissor"]:
		_assert(names.has(wanted),
			"uniform %s is exposed" % wanted,
			"uniform %s is missing (uniforms found: %s)" % [wanted, ", ".join(names)])


## Every `iso_clip()` call in every world shader has to hand it `IN_SHADOW_PASS`, because
## the stretch belongs to the camera's framing and the sun's shadow map is not framed for
## the player. A call that passes a literal `false`, or an older three-argument call, puts
## the caster into the shadow map stretched while receivers look it up unstretched, and the
## shadows slide out from under their casters (#101).
##
## Text, not behaviour: nothing fails at load if a shader gets this wrong, and the symptom
## is a soft visual one that went unnoticed on `dev` for as long as the lighting was dark
## enough to hide it. So it is checked the same way `scene_contract` checks for the include
## at all -- by reading the source.
func _check_shadow_pass_guard() -> void:
	print("iso_clip() shadow-pass guard")
	var dir := DirAccess.open(SHADER_DIR)
	if dir == null:
		_failures += 1
		printerr("  FAIL cannot open %s" % SHADER_DIR)
		return
	var checked: int = 0
	var calls: int = 0
	for file: String in dir.get_files():
		# `.gdshaderinc` included: the include defines iso_clip and must not call it unguarded.
		if not (file.ends_with(".gdshader") or file.ends_with(".gdshaderinc")):
			continue
		var text := FileAccess.get_file_as_string(SHADER_DIR + file)
		if text.is_empty() or not text.contains("iso_clip("):
			continue
		checked += 1
		var line_no: int = 0
		for line: String in text.split("\n"):
			line_no += 1
			var trimmed := line.strip_edges()
			# Prose mentions iso_clip() constantly; only real call sites matter. The
			# definition in the include is a declaration, not a call.
			if trimmed.begins_with("//") or not trimmed.contains("iso_clip("):
				continue
			if trimmed.begins_with("vec4 iso_clip("):
				_assert(trimmed.contains("bool shadow_pass"),
					"  %s:%d declares iso_clip with a shadow_pass flag" % [file, line_no],
					"  %s:%d declares iso_clip without a shadow_pass flag" % [file, line_no])
				continue
			calls += 1
			_assert(trimmed.contains("IN_SHADOW_PASS"),
				"  %s:%d passes IN_SHADOW_PASS" % [file, line_no],
				"  %s:%d calls iso_clip() without IN_SHADOW_PASS, so its shadows will be offset (#101)"
					% [file, line_no])
	_assert(calls > 0,
		"%d call site(s) across %d shader file(s)" % [calls, checked],
		"found no iso_clip() call sites at all, so this check is measuring nothing")


## Builds the three quads, a light and an orthographic 45-degree camera into a SubViewport
## at exactly `IsoMetrics.VIEW_PX`, and returns it.
func _build_scene() -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = IsoMetrics.VIEW_PX
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# No MSAA, no screen-space AA: a blurred quad edge would be measured as a wider quad.
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	# A world of its own, so nothing the project autoloads into the main world can draw
	# into the measurement. Assigned rather than read back from `own_world_3d`, which only
	# builds one once the SubViewport is in the tree.
	var world := World3D.new()
	# Black background and no ambient, so a quad's own colour is what gets measured.
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	world.environment = environment
	viewport.world_3d = world
	add_child(viewport)

	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = IsoMetrics.ORTHO_WIDTH
	camera.near = 0.05
	camera.far = 100.0
	# Straight back and up at 45 degrees from the point it looks at, no yaw, so a ground
	# quad stays an axis-aligned rectangle on screen and its bounds are its size.
	camera.position = LOOK_AT + Vector3(0.0, CAMERA_HEIGHT, CAMERA_HEIGHT)
	camera.rotation = Vector3(deg_to_rad(-IsoMetrics.PITCH_DEG), 0.0, 0.0)
	viewport.add_child(camera)

	# Straight down, full strength: `light()` in both world shaders turns ATTENUATION == 1
	# into "draw the albedo", so the lit quads come out at their own colour.
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
	sun.shadow_enabled = false
	viewport.add_child(sun)

	var tile_material := ShaderMaterial.new()
	tile_material.shader = load(TILE_SHADER_PATH)
	tile_material.set_shader_parameter("atlas", _solid_texture(Color.RED))
	viewport.add_child(_quad(REFERENCE_CELL, tile_material))

	# The shipped material itself, duplicated only to tint it apart from the others.
	var candidate := (load(MATERIAL_PATH) as ShaderMaterial).duplicate() as ShaderMaterial
	candidate.set_shader_parameter("albedo_color", Color.GREEN)
	viewport.add_child(_quad(CANDIDATE_CELL, candidate))

	var control := StandardMaterial3D.new()
	control.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	control.albedo_color = Color.BLUE
	viewport.add_child(_quad(CONTROL_CELL, control))

	return viewport


## One flat 1x1 cell quad, face up, centred on `cell`.
func _quad(cell: Vector2i, material: Material) -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(IsoMetrics.CELL, IsoMetrics.CELL)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = IsoMetrics.cell_to_world(cell)
	# QuadMesh faces +Z; lay it on the grid plane facing +Y.
	instance.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
	return instance


func _solid_texture(color: Color) -> ImageTexture:
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)


## Measures each quad's on-screen rectangle and compares them.
func _check_quads(image: Image) -> void:
	var reference: Rect2i = _bounds(image, 0)
	var candidate: Rect2i = _bounds(image, 1)
	var control: Rect2i = _bounds(image, 2)
	print("quad bounds (x, y, w, h)")
	print("  tile.gdshader       %s" % _describe(reference))
	print("  iso_mesh.tres       %s" % _describe(candidate))
	print("  StandardMaterial3D  %s" % _describe(control))

	print("reference quad (tile.gdshader)")
	_expect("width", _span(reference.size.x), IsoMetrics.TILE_PX)
	_expect("height", _span(reference.size.y), IsoMetrics.TILE_PX)

	print("candidate quad (iso_mesh.tres)")
	_expect("width", _span(candidate.size.x), IsoMetrics.TILE_PX)
	_expect("height", _span(candidate.size.y), IsoMetrics.TILE_PX)
	# The claim that matters: the same cell, drawn two ways, lands on the same rows and
	# the same number of pixels.
	_expect("top row vs reference", candidate.position.y, reference.position.y, "px row")
	_expect("bottom row vs reference",
		candidate.position.y + candidate.size.y, reference.position.y + reference.size.y, "px row")
	_expect("width vs reference", _span(candidate.size.x), _span(reference.size.x))
	_expect("height vs reference", _span(candidate.size.y), _span(reference.size.y))

	print("control quad (StandardMaterial3D, expected squashed)")
	_expect("width", _span(control.size.x), IsoMetrics.TILE_PX)
	_expect("height", _span(control.size.y), SQUASHED_PX)
	_assert(_span(control.size.y) < IsoMetrics.TILE_PX - 4.0,
		"the control really is squashed, so this measurement can see the bug",
		"the control measured %.2f px tall, as tall as a stretched quad: the measurement"
		% _span(control.size.y) + " cannot see the bug it exists to catch")


## Inclusive pixel bounds -> covered width or height.
func _span(size: int) -> float:
	return float(size + 1)


func _describe(bounds: Rect2i) -> String:
	return "%4d %4d %4.0f %4.0f" % [
		bounds.position.x, bounds.position.y, _span(bounds.size.x), _span(bounds.size.y),
	]


## Bounding box of the pixels whose dominant colour channel is `channel`. Each quad is
## drawn in a different primary, so one pass per channel separates them without caring
## about the exact shade the lighting pass produced.
func _bounds(image: Image, channel: int) -> Rect2i:
	var found := false
	var bounds := Rect2i()
	for y: int in image.get_height():
		for x: int in image.get_width():
			var c: Color = image.get_pixel(x, y)
			var channels := [c.r, c.g, c.b]
			var value: float = channels[channel]
			if value < 0.4:
				continue
			var others_dark := true
			for i: int in 3:
				if i != channel and channels[i] > value * 0.5:
					others_dark = false
			if not others_dark:
				continue
			var point := Vector2i(x, y)
			if found:
				bounds = bounds.expand(point)
			else:
				bounds = Rect2i(point, Vector2i.ZERO)
				found = true
	if not found:
		_failures += 1
		printerr("  FAIL nothing rendered in channel %d: the quad is missing" % channel)
	return bounds


func _expect(label: String, got: float, want: float, unit: String = "artwork px") -> void:
	var ok: bool = absf(got - want) <= EDGE_TOLERANCE
	if not ok:
		_failures += 1
	print("  %s %s: %.2f %s (want %.2f)" % ["ok  " if ok else "FAIL", label, got, unit, want])


func _assert(condition: bool, pass_message: String, fail_message: String) -> void:
	if condition:
		print("  ok  %s" % pass_message)
	else:
		_failures += 1
		printerr("  FAIL %s" % fail_message)
