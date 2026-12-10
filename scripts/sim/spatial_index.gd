class_name SpatialIndex
extends RefCounted
## Uniform-grid spatial hash for units, incidents and map entities.
##
## The world is split into fixed-size square cells and every id lives in exactly
## one cell. Queries only visit the cells overlapping the requested region and
## then apply an exact distance or rectangle test, so results never depend on
## the configured cell size. Cells are erased as soon as they lose their last
## id, which keeps memory bounded during long sessions.

const DEFAULT_CELL_SIZE := 128.0
## Vector2i components are 32-bit; cell coordinates are clamped to this range.
const CELL_COORD_MIN := -2147483648
const CELL_COORD_MAX := 2147483647
## nearest() expands rings around the query cell. If nothing is found within
## this many rings it falls back to a linear scan; that only happens when the
## index is extremely sparse compared to the query point (for example a query
## billions of units away from every item).
const MAX_RING_SCAN := 128

var _cell_size: float = DEFAULT_CELL_SIZE
var _cells: Dictionary = {}      # Vector2i -> Array[int]
var _positions: Dictionary = {}  # int -> Vector2
var _cell_of: Dictionary = {}    # int -> Vector2i


func _init(cell_size: float = DEFAULT_CELL_SIZE) -> void:
	if not is_finite(cell_size) or cell_size <= 0.0:
		push_error("SpatialIndex: cell_size must be positive and finite, got %s" % str(cell_size))
		cell_size = DEFAULT_CELL_SIZE
	_cell_size = cell_size


func cell_size() -> float:
	return _cell_size


func count() -> int:
	return _positions.size()


func occupied_cell_count() -> int:
	return _cells.size()


func clear() -> void:
	_cells.clear()
	_positions.clear()
	_cell_of.clear()


func insert(id: int, position: Vector2) -> void:
	if _positions.has(id):
		update(id, position)
		return
	var cell := _cell_for(position)
	_positions[id] = position
	_cell_of[id] = cell
	if not _cells.has(cell):
		_cells[cell] = []
	var bucket: Array = _cells[cell]
	bucket.append(id)


func update(id: int, position: Vector2) -> void:
	if not _positions.has(id):
		insert(id, position)
		return
	var old_cell: Vector2i = _cell_of[id]
	var new_cell := _cell_for(position)
	_positions[id] = position
	if old_cell == new_cell:
		return
	_detach(id, old_cell)
	_cell_of[id] = new_cell
	if not _cells.has(new_cell):
		_cells[new_cell] = []
	var bucket: Array = _cells[new_cell]
	bucket.append(id)


func remove(id: int) -> bool:
	if not _positions.has(id):
		return false
	var cell: Vector2i = _cell_of[id]
	_detach(id, cell)
	_positions.erase(id)
	_cell_of.erase(id)
	return true


func has(id: int) -> bool:
	return _positions.has(id)


func position_of(id: int) -> Vector2:
	if not _positions.has(id):
		return Vector2.ZERO
	return _positions[id]


## Ids within `radius` of `center`, sorted by distance and then by id.
## Negative or NaN radii return an empty array; an infinite radius returns all.
func query_radius(center: Vector2, radius: float) -> Array[int]:
	var result: Array[int] = []
	if is_nan(radius) or radius < 0.0:
		return result
	var radius_sq := radius * radius
	var min_cell := Vector2i(_cell_axis(center.x - radius), _cell_axis(center.y - radius))
	var max_cell := Vector2i(_cell_axis(center.x + radius), _cell_axis(center.y + radius))
	if _should_scan_cells(min_cell, max_cell):
		for x in range(min_cell.x, max_cell.x + 1):
			for y in range(min_cell.y, max_cell.y + 1):
				var cell := Vector2i(x, y)
				if not _cells.has(cell):
					continue
				for id in _cells[cell]:
					var item_id: int = id
					if _distance_squared(_positions[item_id], center) <= radius_sq:
						result.append(item_id)
	else:
		# The query covers more empty cells than the index occupies; walking
		# the occupied cells is cheaper and still bounded by the index size.
		for cell in _cells:
			for id in _cells[cell]:
				var item_id: int = id
				if _distance_squared(_positions[item_id], center) <= radius_sq:
					result.append(item_id)
	result.sort_custom(_compare_by_distance.bind(center))
	return result


## Ids whose position lies inside `rect` (Rect2.has_point semantics), sorted by id.
func query_rect(rect: Rect2) -> Array[int]:
	var result: Array[int] = []
	var area := rect.abs()
	var min_cell := Vector2i(_cell_axis(area.position.x), _cell_axis(area.position.y))
	var max_cell := Vector2i(_cell_axis(area.end.x), _cell_axis(area.end.y))
	if _should_scan_cells(min_cell, max_cell):
		for x in range(min_cell.x, max_cell.x + 1):
			for y in range(min_cell.y, max_cell.y + 1):
				var cell := Vector2i(x, y)
				if not _cells.has(cell):
					continue
				for id in _cells[cell]:
					var item_id: int = id
					var item_position: Vector2 = _positions[item_id]
					if area.has_point(item_position):
						result.append(item_id)
	else:
		for cell in _cells:
			for id in _cells[cell]:
				var item_id: int = id
				var item_position: Vector2 = _positions[item_id]
				if area.has_point(item_position):
					result.append(item_id)
	result.sort()
	return result


## Closest id to `center` within `max_radius`, or -1 when none exists.
## Ties resolve to the smaller id.
func nearest(center: Vector2, max_radius: float = INF) -> int:
	if _positions.is_empty() or is_nan(max_radius) or max_radius < 0.0:
		return -1
	var max_dist_sq := max_radius * max_radius
	var center_cell := _cell_for(center)
	var best := {"id": -1, "dist_sq": max_dist_sq}
	var ring := 0
	while true:
		if ring == 0:
			_scan_cell(center_cell, center, best)
		else:
			for offset in range(-ring, ring + 1):
				_scan_cell(_cell_key(center_cell.x + offset, center_cell.y - ring), center, best)
				_scan_cell(_cell_key(center_cell.x + offset, center_cell.y + ring), center, best)
			for offset in range(-ring + 1, ring):
				_scan_cell(_cell_key(center_cell.x - ring, center_cell.y + offset), center, best)
				_scan_cell(_cell_key(center_cell.x + ring, center_cell.y + offset), center, best)
		var best_id: int = best["id"]
		var next_min := float(ring) * _cell_size
		if best_id >= 0 and next_min * next_min > float(best["dist_sq"]):
			break
		if next_min > max_radius:
			break
		ring += 1
		if ring > MAX_RING_SCAN:
			return _nearest_linear(center, max_dist_sq)
	return int(best["id"])


func _detach(id: int, cell: Vector2i) -> void:
	var bucket: Array = _cells[cell]
	bucket.erase(id)
	if bucket.is_empty():
		_cells.erase(cell)


func _scan_cell(cell: Vector2i, center: Vector2, best: Dictionary) -> void:
	if not _cells.has(cell):
		return
	for id in _cells[cell]:
		var item_id: int = id
		var dist_sq := _distance_squared(_positions[item_id], center)
		var best_id: int = best["id"]
		var best_dist_sq := float(best["dist_sq"])
		if dist_sq < best_dist_sq or (dist_sq == best_dist_sq and (best_id < 0 or item_id < best_id)):
			best["id"] = item_id
			best["dist_sq"] = dist_sq


func _nearest_linear(center: Vector2, max_dist_sq: float) -> int:
	var best := -1
	var best_dist_sq := max_dist_sq
	for id in _positions:
		var item_id: int = id
		var dist_sq := _distance_squared(_positions[item_id], center)
		if dist_sq < best_dist_sq or (dist_sq == best_dist_sq and (best < 0 or item_id < best)):
			best = item_id
			best_dist_sq = dist_sq
	return best


func _compare_by_distance(a: int, b: int, center: Vector2) -> bool:
	var dist_a := _distance_squared(_positions[a], center)
	var dist_b := _distance_squared(_positions[b], center)
	if dist_a != dist_b:
		return dist_a < dist_b
	return a < b


## True when walking the cell range is cheaper than walking the occupied cells.
func _should_scan_cells(min_cell: Vector2i, max_cell: Vector2i) -> bool:
	var span_x: int = int(max_cell.x) - int(min_cell.x) + 1
	var span_y: int = int(max_cell.y) - int(min_cell.y) + 1
	if span_x <= 0 or span_y <= 0:
		return false
	if span_x > 1_000_000 or span_y > 1_000_000:
		return false
	return span_x * span_y <= maxi(_cells.size() * 2, 64)


func _cell_for(position: Vector2) -> Vector2i:
	return _cell_key(_cell_axis(position.x), _cell_axis(position.y))


func _cell_key(cell_x: int, cell_y: int) -> Vector2i:
	return Vector2i(
		clampi(cell_x, CELL_COORD_MIN, CELL_COORD_MAX),
		clampi(cell_y, CELL_COORD_MIN, CELL_COORD_MAX)
	)


## Cell coordinate for one axis. floori keeps negative positions in the cell
## below zero, and the clamp keeps absurd coordinates inside Vector2i's range.
func _cell_axis(value: float) -> int:
	if is_nan(value):
		return 0
	var cell := value / _cell_size
	if cell >= float(CELL_COORD_MAX):
		return CELL_COORD_MAX
	if cell <= float(CELL_COORD_MIN):
		return CELL_COORD_MIN
	return floori(cell)


## Distance squared in double precision so huge coordinates do not overflow.
static func _distance_squared(a: Vector2, b: Vector2) -> float:
	var dx := float(a.x) - float(b.x)
	var dy := float(a.y) - float(b.y)
	return dx * dx + dy * dy
