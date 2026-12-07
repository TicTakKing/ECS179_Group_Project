## Tracks the active grid's occlusion texture and procedural torch lights for world shaders.
##
## `GridRenderer` updates its own `material_override` from its own `GridModel` so hidden
## exploration grids and active combat boards never overwrite each other's uniforms, while
## `ShaderLighting` tracks the active grid (via `EventBus.grid_ready` or explicit `set_grid`)
## so `Billboard` materials stay synced with zero `_process()` allocations.
class_name ShaderLighting
extends Object

const MAX_TORCHES: int = 8
const MAX_AUTO_TORCHES: int = 6
const DEFAULT_TORCH_COLOR := Color(1.0, 0.62, 0.24, 1.0)
const DEFAULT_TORCH_RADIUS: float = 6.5
const DEFAULT_TORCH_ENERGY: float = 1.2
const DEFAULT_COMBAT_RADIUS: float = 7.0
const DEFAULT_COMBAT_ENERGY: float = 0.96
const DEFAULT_MARCH_QUALITY: int = 2
const DEFAULT_FOG_TORCH_BOOST: float = 0.25
const MIN_TORCH_SPACING: float = 5.0

static var _active_grid: GridModel = null
static var _occluder_tex: ImageTexture = null
static var _grid_rect: Rect2i = Rect2i()
static var _torch_count: int = 0
static var _pos_radius: Array[Vector4] = _zero_vec4_array()
static var _color_energy: Array[Vector4] = _zero_vec4_array()
static var _has_custom_torches: bool = false
static var _march_quality: int = DEFAULT_MARCH_QUALITY
static var _fog_torch_boost: float = DEFAULT_FOG_TORCH_BOOST
static var _subscribers: Array[Callable] = []
static var _bus_connected: bool = false
static var _refresh_queued: bool = false


## Connects to `EventBus.grid_ready` lazily and adopts `Pathfinder.get_grid()` if one was
## already announced before anything touched `ShaderLighting`.
static func _ensure_ready() -> void:
	if _bus_connected or Engine.is_editor_hint():
		return
	_bus_connected = true
	if not EventBus.grid_ready.is_connected(_on_grid_ready):
		EventBus.grid_ready.connect(_on_grid_ready)
	if _active_grid == null and Pathfinder.get_grid() != null:
		set_grid(Pathfinder.get_grid())


static func _on_grid_ready(grid: GridModel) -> void:
	set_grid(grid)


static func _on_active_cell_changed(_cell: Vector2i) -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_flush_active_refresh.call_deferred()


static func _flush_active_refresh() -> void:
	_refresh_queued = false
	if _active_grid == null:
		return
	_grid_rect = _active_grid.rect
	_occluder_tex = update_occluder_texture(_occluder_tex, _active_grid)
	if not _has_custom_torches:
		var packed := default_torches_for(_active_grid)
		_torch_count = int(packed["count"])
		_pos_radius = packed["pos_radius"]
		_color_energy = packed["color_energy"]
	_notify_subscribers()


## Sets the active grid tracked for `Billboard`s and builds its occlusion mask and default
## torches (clearing any custom torch override when switching to a different grid).
static func set_grid(grid: GridModel) -> void:
	_ensure_ready()
	if grid != _active_grid:
		_has_custom_torches = false
	if _active_grid != null and _active_grid.cell_changed.is_connected(_on_active_cell_changed):
		_active_grid.cell_changed.disconnect(_on_active_cell_changed)
	_active_grid = grid
	_refresh_queued = false
	if _active_grid != null and not _active_grid.cell_changed.is_connected(_on_active_cell_changed):
		_active_grid.cell_changed.connect(_on_active_cell_changed)
	_grid_rect = _active_grid.rect if _active_grid != null else Rect2i()
	_occluder_tex = update_occluder_texture(_occluder_tex, _active_grid)
	if not _has_custom_torches:
		var packed := default_torches_for(_active_grid)
		_torch_count = int(packed["count"])
		_pos_radius = packed["pos_radius"]
		_color_energy = packed["color_energy"]
	_notify_subscribers()


static func active_grid() -> GridModel:
	_ensure_ready()
	return _active_grid


static func get_occluder_texture() -> ImageTexture:
	_ensure_ready()
	return _occluder_tex


static func get_grid_rect() -> Rect2i:
	_ensure_ready()
	return _grid_rect


static func get_torch_count() -> int:
	_ensure_ready()
	return _torch_count


static func has_custom_torches() -> bool:
	return _has_custom_torches


static func get_march_quality() -> int:
	return _march_quality


static func set_march_quality(quality: int) -> void:
	var clamped := clampi(quality, 0, 2)
	if _march_quality == clamped:
		return
	_march_quality = clamped
	_notify_subscribers()


static func get_fog_torch_boost() -> float:
	return _fog_torch_boost


static func set_fog_torch_boost(boost: float) -> void:
	var clamped := clampf(boost, 0.0, 2.0)
	if is_equal_approx(_fog_torch_boost, clamped):
		return
	_fog_torch_boost = clamped
	_notify_subscribers()


## Overrides the active torch list (up to `MAX_TORCHES`). Accepts typed `Array[Vector4]`
## or untyped array literals `[Vector4(...)]`.
static func set_torches(pos_radius: Array, color_energy: Array) -> void:
	_ensure_ready()
	_has_custom_torches = true
	var packed := _pack_torches(_to_vec4_array(pos_radius), _to_vec4_array(color_energy))
	_torch_count = int(packed["count"])
	_pos_radius = packed["pos_radius"]
	_color_energy = packed["color_energy"]
	_notify_subscribers()


## Clears custom torch overrides and regenerates default torches from the active grid.
static func clear_custom_torches() -> void:
	_ensure_ready()
	_has_custom_torches = false
	var packed := default_torches_for(_active_grid)
	_torch_count = int(packed["count"])
	_pos_radius = packed["pos_radius"]
	_color_energy = packed["color_energy"]
	_notify_subscribers()


static func subscribe(callback: Callable) -> void:
	_ensure_ready()
	for existing: Callable in _subscribers:
		if existing == callback:
			return
	_subscribers.append(callback)


static func unsubscribe(callback: Callable) -> void:
	for i: int in range(_subscribers.size() - 1, -1, -1):
		var cb: Callable = _subscribers[i]
		if cb == callback or not cb.is_valid():
			_subscribers.remove_at(i)


static func _notify_subscribers() -> void:
	for i: int in range(_subscribers.size() - 1, -1, -1):
		var cb: Callable = _subscribers[i]
		if not cb.is_valid():
			_subscribers.remove_at(i)
			continue
		var obj: Object = cb.get_object()
		if obj != null and not is_instance_valid(obj):
			_subscribers.remove_at(i)
			continue
		cb.call()


## Pushes the active occlusion mask, grid rect, torches, and quality settings onto `material`.
static func apply_to(material: ShaderMaterial) -> void:
	_ensure_ready()
	if material == null:
		return
	apply_uniforms(
		material,
		_occluder_tex,
		_grid_rect,
		{
			"count": _torch_count,
			"pos_radius": _pos_radius,
			"color_energy": _color_energy,
		},
		_march_quality,
		_fog_torch_boost
	)


## Applies explicit lighting parameters onto `material`. Used by both `apply_to` and
## per-renderer updates in `GridRenderer`.
static func apply_uniforms(
	material: ShaderMaterial,
	tex: Texture2D,
	rect: Rect2i,
	torches: Dictionary,
	quality: int = DEFAULT_MARCH_QUALITY,
	fog_boost: float = DEFAULT_FOG_TORCH_BOOST
) -> void:
	if material == null:
		return
	var count: int = mini(int(torches.get("count", 0)), MAX_TORCHES)
	var raw_pos: Variant = torches.get("pos_radius", null)
	var raw_col: Variant = torches.get("color_energy", null)
	var pos_arr: Array[Vector4] = _to_vec4_array(raw_pos)
	var col_arr: Array[Vector4] = _to_vec4_array(raw_col)
	if pos_arr.size() != MAX_TORCHES or col_arr.size() != MAX_TORCHES:
		var repacked := _pack_torches(pos_arr, col_arr)
		count = mini(count, int(repacked["count"]))
		pos_arr = repacked["pos_radius"]
		col_arr = repacked["color_energy"]

	material.set_shader_parameter(&"torch_count", count)
	material.set_shader_parameter(&"torch_pos_radius", pos_arr)
	material.set_shader_parameter(&"torch_color_energy", col_arr)
	if tex != null:
		material.set_shader_parameter(&"occluder_tex", tex)
	var world_rect := Vector4(
		float(rect.position.x) * IsoMetrics.CELL,
		float(rect.position.y) * IsoMetrics.CELL,
		float(maxi(rect.size.x, 1)) * IsoMetrics.CELL,
		float(maxi(rect.size.y, 1)) * IsoMetrics.CELL
	)
	material.set_shader_parameter(&"grid_rect", world_rect)
	material.set_shader_parameter(&"march_quality", clampi(quality, 0, 2))
	material.set_shader_parameter(&"fog_torch_boost", clampf(fog_boost, 0.0, 2.0))


## Updates `existing` in place when dimensions match `grid.rect.size`, or creates a new
## `ImageTexture` from `grid.build_occluder_image()`.
static func update_occluder_texture(existing: ImageTexture, grid: GridModel) -> ImageTexture:
	var image: Image
	if grid != null:
		image = grid.build_occluder_image()
	else:
		image = Image.create(1, 1, false, Image.FORMAT_R8)
		image.set_pixel(0, 0, Color(0.0, 0.0, 0.0, 1.0))
	if (
		existing != null
		and DisplayServer.get_name() != "headless"
		and Vector2i(existing.get_size()) == image.get_size()
		and existing.get_format() == image.get_format()
	):
		existing.update(image)
		return existing
	return ImageTexture.create_from_image(image)


## Deterministically places up to `MAX_AUTO_TORCHES` warm torches beside wall clusters, or up
## to 4 corner braziers on open all-floor boards (e.g. combat `Battlefield`).
static func default_torches_for(grid: GridModel) -> Dictionary:
	var pos_radius: Array[Vector4] = []
	var color_energy: Array[Vector4] = []
	var mount_directions: Array[Vector2i] = []
	if grid == null or not grid.rect.has_area():
		return _pack_torches(pos_radius, color_energy)

	var linear_color: Color = DEFAULT_TORCH_COLOR.srgb_to_linear()
	var candidates: Array[Dictionary] = []

	for y: int in range(grid.rect.position.y, grid.rect.end.y):
		for x: int in range(grid.rect.position.x, grid.rect.end.x):
			var cell := Vector2i(x, y)
			if grid.terrain_at(cell) != TileType.Id.WALL:
				continue
			for dir: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
				var adj := cell + dir
				if grid.terrain_at(adj) != TileType.Id.FLOOR:
					continue
				var floor_center := IsoMetrics.cell_to_world(adj)
				var mount := Vector3(
					floor_center.x - float(dir.x) * (IsoMetrics.CELL * 0.25),
					IsoMetrics.CELL * 0.85,
					floor_center.z - float(dir.y) * (IsoMetrics.CELL * 0.25)
				)
				var score: int = 2 if dir == Vector2i(0, 1) else 1
				candidates.append({"pos": mount, "score": score, "direction": dir})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["score"]) > int(b["score"])
	)

	var chosen: Array[Vector3] = []
	for item: Dictionary in candidates:
		if chosen.size() >= MAX_AUTO_TORCHES:
			break
		var pos: Vector3 = item["pos"]
		if _is_spaced_apart(pos, chosen, MIN_TORCH_SPACING):
			chosen.append(pos)
			pos_radius.append(Vector4(pos.x, pos.y, pos.z, DEFAULT_TORCH_RADIUS))
			color_energy.append(Vector4(linear_color.r, linear_color.g, linear_color.b, DEFAULT_TORCH_ENERGY))
			mount_directions.append(item["direction"])

	if chosen.is_empty():
		var r: Rect2i = grid.rect
		var inset_x: int = mini(2, maxi(0, (r.size.x - 1) / 2))
		var inset_y: int = mini(2, maxi(0, (r.size.y - 1) / 2))
		var corner_cells: Array[Vector2i] = [
			Vector2i(r.position.x + inset_x, r.position.y + inset_y),
			Vector2i(r.end.x - 1 - inset_x, r.position.y + inset_y),
			Vector2i(r.position.x + inset_x, r.end.y - 1 - inset_y),
			Vector2i(r.end.x - 1 - inset_x, r.end.y - 1 - inset_y),
		]
		for corner: Vector2i in corner_cells:
			if chosen.size() >= 4:
				break
			if not grid.is_walkable(corner):
				continue
			var pos := IsoMetrics.cell_to_world(corner) + Vector3(0.0, IsoMetrics.CELL * 1.1, 0.0)
			if _is_spaced_apart(pos, chosen, 3.0):
				chosen.append(pos)
				pos_radius.append(Vector4(pos.x, pos.y, pos.z, DEFAULT_COMBAT_RADIUS))
				color_energy.append(Vector4(linear_color.r, linear_color.g, linear_color.b, DEFAULT_COMBAT_ENERGY))
				mount_directions.append(Vector2i.ZERO)

	var packed := _pack_torches(pos_radius, color_energy)
	packed["mount_directions"] = mount_directions
	return packed


static func _is_spaced_apart(candidate: Vector3, existing: Array[Vector3], min_dist: float) -> bool:
	var min_sq: float = min_dist * min_dist
	for other: Vector3 in existing:
		var dx: float = candidate.x - other.x
		var dz: float = candidate.z - other.z
		if dx * dx + dz * dz < min_sq:
			return false
	return true


static func _pack_torches(pos_radius: Array[Vector4], color_energy: Array[Vector4]) -> Dictionary:
	var count: int = mini(mini(pos_radius.size(), color_energy.size()), MAX_TORCHES)
	var out_pos := _zero_vec4_array()
	var out_col := _zero_vec4_array()
	for i: int in count:
		out_pos[i] = pos_radius[i]
		out_col[i] = color_energy[i]
	return {
		"count": count,
		"pos_radius": out_pos,
		"color_energy": out_col,
	}


static func _to_vec4_array(raw: Variant) -> Array[Vector4]:
	if raw is Array[Vector4]:
		return raw as Array[Vector4]
	var out: Array[Vector4] = []
	if raw is Array or raw is PackedVector4Array:
		for item: Variant in raw:
			if item is Vector4:
				out.append(item)
	return out


static func _zero_vec4_array() -> Array[Vector4]:
	var arr: Array[Vector4] = []
	arr.resize(MAX_TORCHES)
	arr.fill(Vector4.ZERO)
	return arr
