extends Node

var _failures := 0


func _ready() -> void:
	_check_surface_data()
	_check_grid_material()
	if _failures == 0:
		print("tile material contract: all checks passed")
	get_tree().quit(1 if _failures > 0 else 0)


func _check_surface_data() -> void:
	var px := IsoMetrics.TILE_PX
	var atlas := Image.create(px * 2, px, false, Image.FORMAT_RGBA8)
	atlas.fill_rect(Rect2i(0, 0, px, px), Color(0.2, 0.2, 0.2))
	atlas.fill_rect(Rect2i(px, 0, px, px), Color(0.8, 0.8, 0.8))
	var surface := TileAtlas._surface_data(atlas)
	var dark := surface.get_pixel(px - 1, px / 2)
	var light := surface.get_pixel(px, px / 2)
	_expect(absf(dark.r - 0.5) < 0.005 and absf(light.r - 0.5) < 0.005,
		"unrelated neighboring tiles do not tilt edge normals")
	_expect(dark.b > 0.99 and light.b > 0.99 and dark.a > light.a,
		"flat texels face out and darker mortar is rougher than bright stone")
	atlas.set_pixel(5, 4, Color.WHITE)
	atlas.set_pixel(4, 5, Color.WHITE)
	var slope := TileAtlas._surface_data(atlas).get_pixel(4, 4)
	_expect(slope.r < 0.4 and slope.g < 0.4 and slope.b > 0.8,
		"a rise toward positive U and V tilts the normal against it")
	var muted_stone := Image.create(px, px, false, Image.FORMAT_RGBA8)
	muted_stone.fill(Color(0.18, 0.18, 0.18))
	muted_stone.set_pixel(5, 4, Color(0.23, 0.23, 0.23))
	var subtle := TileAtlas._surface_data(muted_stone).get_pixel(4, 4)
	var normal := (Vector3(subtle.r, subtle.g, subtle.b) * 2.0 - Vector3.ONE).normalized()
	var west := Vector3(-0.8, 0.0, 0.6)
	var east := Vector3(0.8, 0.0, 0.6)
	_expect(normal.dot(west) - normal.dot(east) > 0.15,
		"subtle blue-gray mortar responds when the light moves between opposite angles")
	_expect(TileAtlas.build_surface().get_size() == TileAtlas.build().get_size()
		and TileAtlas.build_surface() == TileAtlas.build_surface(), "color and cached surface atlases align")


func _check_grid_material() -> void:
	var model := GridModel.new(Rect2i(0, 0, 3, 3))
	model.set_terrain(Vector2i(1, 1), TileType.Id.WALL)
	var renderer := GridRenderer.new()
	renderer.model = model
	add_child(renderer)
	var material := renderer.material_override as ShaderMaterial
	_expect(material.get_shader_parameter(&"surface_atlas") == TileAtlas.build_surface(),
		"the normal and roughness atlas is bound to the live grid material")
	_expect(renderer.mesh.get_surface_count() == 1, "floor and walls still use one terrain surface")
	var arrays := renderer.mesh.surface_get_arrays(0)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var bases := {
		Vector3.UP: [Vector3.RIGHT, Vector3.BACK],
		Vector3.BACK: [Vector3.RIGHT, Vector3.DOWN],
		Vector3.FORWARD: [Vector3.LEFT, Vector3.DOWN],
		Vector3.RIGHT: [Vector3.FORWARD, Vector3.DOWN],
		Vector3.LEFT: [Vector3.BACK, Vector3.DOWN],
	}
	var checked := {}
	var valid_basis := tangents.size() == 4 * normals.size()
	if valid_basis:
		for i in normals.size():
			var normal := normals[i]
			var tangent := Vector3(tangents[i * 4], tangents[i * 4 + 1], tangents[i * 4 + 2])
			var bitangent := normal.cross(tangent) * tangents[i * 4 + 3]
			for face: Vector3 in bases:
				if normal.distance_to(face) < 0.001:
					var pair: Array = bases[face]
					# ArrayMesh quantizes these directions when it stores the vertex stream.
					valid_basis = valid_basis and tangent.distance_to(pair[0]) < 0.001 \
						and bitangent.distance_to(pair[1]) < 0.001
					checked[face] = true
	_expect(valid_basis and checked.size() == bases.size(),
		"the tangent basis follows tile art on the floor and all four walls")


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)
