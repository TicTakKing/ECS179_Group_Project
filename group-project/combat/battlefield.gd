## The fight's floor: a `TileController` whose grid is the battlefield rather than the world.
##
## Everything about owning a grid is inherited -- the model, handing it to the renderer, and
## announcing it on `EventBus.grid_ready` so `Pathfinder` and `CellCursor` see it. What this
## changes is *when* that announcement happens. `TileController` builds a grid in `_ready`
## and publishes it at once, which is right for the world, which is always loaded, and wrong
## for a scene that sits idle between fights: combat's grid would take the world's place at
## boot and leave exploration pathing over a battlefield. So this board exists only while a
## fight is standing on it, and the grid it displaced is handed back when the fight ends.
##
## Occupancy stays with `CombatManager`. Fighters are not registered on this grid: `Character`
## leaves `grid` null in combat by design, `CombatManager._cells_of_others()` is what actually
## stops two fighters sharing a cell, and `Pathfinder` already adds a grid's occupants to its
## own blockers -- so registering them here would make the same rule hold in two places and
## let the two disagree. The board is terrain only.
class_name Battlefield
extends TileController

## Cells of floor around the fight, so a fighter has somewhere to walk that is not the edge.
const MARGIN: int = 2

## The board is never smaller than the view plus this, on either axis. The camera is centred
## on the board's centre, which is a whole cell, while the board is sized in whole cells
## around a fight whose own centre may be half a cell off -- so one spare cell all round is
## what stops that half cell showing up as a strip of background at the screen edge.
const OVERSCAN: int = 1

## The rows `CombatManager` spawns on -- party on 0, enemies on 3. The fallback for a board
## asked for before there is a roster to size one around.
const SPAWN_ROWS: Rect2i = Rect2i(0, 0, 1, 4)

## One visible pillar between the two starting rows, with room to pass on either side.
const COVER_CELL := Vector2i(0, 2)

## Safety ceiling on dynamic floor expansion if an actor teleports extremely far away.
const MAX_EXPANDED_AREA: int = 16384

## The grid this node has announced, or null while it has none out. Kept so the grid that
## arrives on `grid_ready` can be told apart from the grids other views publish.
var _published: GridModel = null
## The last grid somebody else published: the world's, nearly always. Handed back when the
## fight ends.
var _displaced: GridModel = null


func _ready() -> void:
	# Deliberately not `super()`: that builds the world's placeholder layout, publishes it,
	# and listens for `dungeon_loaded`. A dungeon is the world's map; this board is sized to
	# the fight.
	EventBus.grid_ready.connect(_on_grid_ready)
	EventBus.state_changed.connect(_on_state_changed)
	# The world publishes its grid before this node exists, so the grid this one displaces
	# is read rather than heard: `Pathfinder` holds whatever was last announced.
	_displaced = Pathfinder.get_grid()


## Sizes the board around `cells` -- the fight's roster -- and publishes it.
func take_board(
	cells: Array[Vector2i], view_tiles: Vector2i = IsoMetrics.VIEW_TILES, with_cover := false
) -> void:
	var board := board_for(cells, view_tiles)
	if with_cover and cells.has(Vector2i.ZERO) and cells.has(Vector2i(0, 3)) \
			and not cells.has(COVER_CELL):
		board.set_terrain(COVER_CELL, TileType.Id.WALL)
	set_model(board)
	_published = model


## Expands the floor if needed so every pixel around `world_center` (for `view_tiles`) has
## floor under it. Preserves terrain-only and existing non-floor terrain cells.
func ensure_covers(world_center: Vector3, view_tiles: Vector2i = IsoMetrics.VIEW_TILES) -> void:
	var needed := view_rect_at(world_center, view_tiles)
	var has_model := model != null and model.rect.has_area()
	if has_model and model.rect.encloses(needed):
		return
	var target_rect := needed if not has_model else model.rect.merge(needed)
	if target_rect.size.x * target_rect.size.y > MAX_EXPANDED_AREA:
		# Past the ceiling, keep the board we have rather than re-cutting it around the
		# camera. `needed` alone cannot hold both a camera this far out and the fighters,
		# and a board that drops them is the worse failure: they fall out of bounds, so
		# `Pathfinder` and the overlays stop answering for them and terrain resets to
		# floor. Void at the edge of the screen is only ugly.
		if has_model:
			push_warning(
				"Battlefield: %s would exceed the %d-cell ceiling, so the board stays %s"
				% [target_rect, MAX_EXPANDED_AREA, model.rect]
			)
			return
		target_rect = needed
	var next := GridModel.new(target_rect, TileType.Id.FLOOR)
	if has_model:
		var overlap := model.rect.intersection(target_rect)
		for y: int in range(overlap.position.y, overlap.end.y):
			for x: int in range(overlap.position.x, overlap.end.x):
				var cell := Vector2i(x, y)
				var terrain := model.terrain_at(cell)
				if terrain != TileType.Id.FLOOR:
					next.set_terrain(cell, terrain)
	set_model(next)
	_published = model


## World-space centre of the board. This is what the camera frames: the board is built
## around the fighters, so its centre is theirs to within half a cell, and centring on the
## board rather than on the fighters is what keeps floor under every pixel of the view.
func center() -> Vector3:
	if model == null:
		return Vector3.ZERO
	var area: Rect2i = model.rect
	return Vector3(
		(area.position.x + area.size.x * 0.5) * IsoMetrics.CELL,
		0.0,
		(area.position.y + area.size.y * 0.5) * IsoMetrics.CELL,
	)


## An all-floor board centred on `cells`: their span plus `MARGIN`, never smaller than the
## view plus `OVERSCAN`.
static func board_for(cells: Array[Vector2i], view_tiles: Vector2i = IsoMetrics.VIEW_TILES) -> GridModel:
	return GridModel.new(board_rect(cells, view_tiles), TileType.Id.FLOOR)


static func board_rect(cells: Array[Vector2i], view_tiles: Vector2i = IsoMetrics.VIEW_TILES) -> Rect2i:
	var span := span_of(cells)
	var size := Vector2i(
		maxi(span.size.x + MARGIN * 2, view_tiles.x + OVERSCAN * 2),
		maxi(span.size.y + MARGIN * 2, view_tiles.y + OVERSCAN * 2),
	)
	var center_cell := Vector2(span.position) + Vector2(span.size) * 0.5
	return Rect2i(Vector2i((center_cell - Vector2(size) * 0.5).round()), size)


## Whole-cell rect covering a viewport of `view_tiles` centered on `world_center`, plus `OVERSCAN`.
static func view_rect_at(world_center: Vector3, view_tiles: Vector2i = IsoMetrics.VIEW_TILES) -> Rect2i:
	var half := Vector2(view_tiles) * (0.5 * IsoMetrics.CELL)
	var min_x := floori((world_center.x - half.x) / IsoMetrics.CELL) - OVERSCAN
	var min_z := floori((world_center.z - half.y) / IsoMetrics.CELL) - OVERSCAN
	var end_x := ceili((world_center.x + half.x) / IsoMetrics.CELL) + OVERSCAN
	var end_z := ceili((world_center.z + half.y) / IsoMetrics.CELL) + OVERSCAN
	return Rect2i(Vector2i(min_x, min_z), Vector2i(end_x - min_x, end_z - min_z))


## The cells' bounding box, `SPAWN_ROWS` when there are none.
static func span_of(cells: Array[Vector2i]) -> Rect2i:
	if cells.is_empty():
		return SPAWN_ROWS
	var low: Vector2i = cells[0]
	var high: Vector2i = cells[0]
	for cell: Vector2i in cells:
		low = low.min(cell)
		high = high.max(cell)
	return Rect2i(low, high - low + Vector2i.ONE)


func _on_grid_ready(grid: GridModel) -> void:
	if grid != model:
		_displaced = grid


## Hands the displaced grid back on the way out of combat, so whatever is on screen next
## paths over its own map. Null is a legal answer: `Pathfinder` reads it as "no grid" and
## falls back to open floor, which is what it did before any of this existed.
func _on_state_changed(new_state: int) -> void:
	# PAUSE keeps the fight alive underneath, board and all.
	if new_state == GameManager.State.PAUSE or new_state == GameManager.State.COMBAT:
		return
	if _published == null:
		return
	_published = null
	EventBus.grid_ready.emit(_displaced)
	clear_board()


## Takes the board away between fights, which is what keeps this scene's `CellCursor` quiet
## while the world is on screen. `Main` binds the world's cursor for the whole run and this
## one is bound alongside it, so a cursor with a board to answer for would resolve every
## exploration click twice -- once against each grid -- and `UnitMover` acts on those.
## Quietly, not through `set_model`: that would announce the empty board as the grid in play.
func clear_board() -> void:
	model = null
	if renderer != null:
		renderer.model = null
