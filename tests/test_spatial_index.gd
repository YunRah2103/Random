extends RefCounted
## Unit tests for SpatialIndex.


func _make_index(cell_size: float = 128.0) -> SpatialIndex:
	return SpatialIndex.new(cell_size)


func _ids_equal(actual: Array, expected: Array) -> bool:
	if actual.size() != expected.size():
		return false
	for i in expected.size():
		if actual[i] != expected[i]:
			return false
	return true


func _format(ids: Array) -> String:
	return str(ids)


func test_insert_update_remove_lifecycle() -> String:
	var index := _make_index()
	index.insert(7, Vector2(10, 10))
	if not index.has(7):
		return "insert should register the id"
	if index.count() != 1:
		return "count should be 1 after one insert, got %d" % index.count()
	if index.position_of(7) != Vector2(10, 10):
		return "position_of should return the inserted position"
	index.update(7, Vector2(500, -300))
	if index.position_of(7) != Vector2(500, -300):
		return "update should move the id"
	if index.count() != 1:
		return "update must not change the item count"
	if index.occupied_cell_count() != 1:
		return "update should clean up the old cell, %d cells left" % index.occupied_cell_count()
	index.insert(8, Vector2(505, -295))
	if not index.remove(7):
		return "remove of an existing id should return true"
	if index.occupied_cell_count() != 1:
		return "removing one of two ids in a cell must keep the cell"
	if index.remove(7):
		return "removing a missing id should return false"
	if not index.remove(8):
		return "remove of the last id should return true"
	if index.occupied_cell_count() != 0:
		return "empty cells should be erased"
	if index.has(7) or index.count() != 0:
		return "remove should unregister the id"
	return ""


func test_duplicate_insert_updates() -> String:
	var index := _make_index()
	index.insert(3, Vector2(5, 5))
	index.insert(3, Vector2(200, 5))
	if index.count() != 1:
		return "duplicate insert must not create a second item, got %d" % index.count()
	if index.position_of(3) != Vector2(200, 5):
		return "duplicate insert should update the position"
	var old_cell := index.query_radius(Vector2(5, 5), 10.0)
	if not old_cell.is_empty():
		return "the old cell should no longer contain the id"
	var new_cell := index.query_radius(Vector2(200, 5), 10.0)
	if not _ids_equal(new_cell, [3]):
		return "the new cell should contain the id, got %s" % _format(new_cell)
	return ""


func test_radius_query_exact_at_cell_boundaries() -> String:
	var index := _make_index(128.0)
	index.insert(1, Vector2(0, 0))
	index.insert(2, Vector2(128, 0))
	index.insert(3, Vector2(129, 0))
	index.insert(4, Vector2(0, -128))
	index.insert(5, Vector2(-1, 0))
	index.insert(6, Vector2(90, 90))
	var found := index.query_radius(Vector2.ZERO, 128.0)
	if found.has(3):
		return "a point just outside the radius must not be returned"
	if not found.has(2) or not found.has(4):
		return "points exactly on the radius must be returned"
	if not found.has(6):
		return "a diagonal point inside the radius must be returned"
	if not found.has(5):
		return "negative coordinates must be handled"
	var expected: Array = [1, 5, 6, 2, 4]
	if not _ids_equal(found, expected):
		return "expected %s, got %s" % [_format(expected), _format(found)]
	return ""


func test_radius_results_sorted_by_distance_then_id() -> String:
	var index := _make_index(32.0)
	index.insert(5, Vector2(20, 0))
	index.insert(3, Vector2(-20, 0))
	index.insert(9, Vector2(0, 0))
	index.insert(1, Vector2(10, 0))
	var found := index.query_radius(Vector2.ZERO, 100.0)
	var expected: Array = [9, 1, 3, 5]
	if not _ids_equal(found, expected):
		return "expected %s, got %s" % [_format(expected), _format(found)]
	return ""


func test_nearest_with_and_without_max_radius() -> String:
	var index := _make_index()
	index.insert(10, Vector2(0, 0))
	index.insert(11, Vector2(50, 0))
	index.insert(12, Vector2(-400, 0))
	if index.nearest(Vector2(40, 0)) != 11:
		return "nearest should pick the closest id"
	if index.nearest(Vector2(40, 0), 5.0) != -1:
		return "max_radius should exclude ids that are too far"
	if index.nearest(Vector2(40, 0), 10.0) != 11:
		return "an id exactly at max_radius should be included"
	if index.nearest(Vector2(1000, 0), 100.0) != -1:
		return "max_radius should return -1 when nothing is in range"
	if index.nearest(Vector2(1000, 0)) != 11:
		return "without max_radius nearest should search the whole index"
	if index.nearest(Vector2.ZERO, NAN) != -1:
		return "a NaN radius should return -1"
	return ""


func test_nearest_tie_breaks_by_id() -> String:
	var index := _make_index()
	index.insert(21, Vector2(10, 0))
	index.insert(20, Vector2(-10, 0))
	if index.nearest(Vector2.ZERO) != 20:
		return "equally distant ids should resolve to the smaller id"
	return ""


func test_rect_query() -> String:
	var index := _make_index(64.0)
	index.insert(1, Vector2(10, 10))
	index.insert(2, Vector2(70, 10))
	index.insert(3, Vector2(150, 150))
	index.insert(4, Vector2(-50, -50))
	var found := index.query_rect(Rect2(-100, -100, 200, 200))
	var expected: Array = [1, 2, 4]
	if not _ids_equal(found, expected):
		return "expected %s, got %s" % [_format(expected), _format(found)]
	found = index.query_rect(Rect2(0, 0, 80, 20))
	expected = [1, 2]
	if not _ids_equal(found, expected):
		return "expected %s, got %s" % [_format(expected), _format(found)]
	if not index.query_rect(Rect2(1000, 1000, 10, 10)).is_empty():
		return "an empty region should return no ids"
	found = index.query_rect(Rect2(Vector2(100, 100), Vector2(-200, -200)))
	expected = [1, 2, 4]
	if not _ids_equal(found, expected):
		return "negative rect sizes should be normalised, expected %s, got %s" % [
			_format(expected), _format(found)
		]
	return ""


func test_huge_and_negative_coordinates() -> String:
	var index := _make_index(128.0)
	var far := Vector2(1.0e9, -1.0e9)
	index.insert(1, far)
	index.insert(2, Vector2(-5000000.0, 2000000.0))
	if index.position_of(1) != far:
		return "huge coordinates should round-trip through position_of"
	var found := index.query_radius(far, 1.0)
	if not _ids_equal(found, [1]):
		return "radius query around a huge coordinate should find the id, got %s" % _format(found)
	if index.nearest(Vector2.ZERO) != 2:
		return "nearest should find the closer of two far ids"
	index.update(1, Vector2(-1.0e9, 1.0e9))
	if index.position_of(1) != Vector2(-1.0e9, 1.0e9):
		return "update should support huge negative coordinates"
	if not index.remove(1):
		return "remove should work at huge coordinates"
	if index.count() != 1:
		return "count should drop after removing a far id"
	if index.nearest(Vector2.ZERO) != 2:
		return "nearest should still find the remaining id"
	return ""


func test_empty_index() -> String:
	var index := _make_index()
	if index.count() != 0:
		return "a new index should be empty"
	if not index.query_radius(Vector2.ZERO, 100.0).is_empty():
		return "radius query on an empty index should return nothing"
	if not index.query_rect(Rect2(0, 0, 100, 100)).is_empty():
		return "rect query on an empty index should return nothing"
	if index.nearest(Vector2.ZERO) != -1:
		return "nearest on an empty index should return -1"
	if index.has(1):
		return "has should be false for an unknown id"
	if index.position_of(1) != Vector2.ZERO:
		return "position_of should return Vector2.ZERO for an unknown id"
	if index.remove(1):
		return "remove of an unknown id should return false"
	if index.occupied_cell_count() != 0:
		return "an empty index should have no cells"
	return ""


func test_invalid_radii() -> String:
	var index := _make_index()
	index.insert(1, Vector2(5, 5))
	if not index.query_radius(Vector2.ZERO, -1.0).is_empty():
		return "negative radius should return an empty array"
	if not index.query_radius(Vector2.ZERO, NAN).is_empty():
		return "NaN radius should return an empty array"
	if index.nearest(Vector2.ZERO, -5.0) != -1:
		return "negative max_radius should return -1"
	var all_ids := index.query_radius(Vector2.ZERO, INF)
	if not _ids_equal(all_ids, [1]):
		return "infinite radius should return every id"
	return ""


func test_cells_are_cleaned_up() -> String:
	var index := _make_index(16.0)
	for i in 100:
		index.insert(i, Vector2(i * 32, 0))
	if index.occupied_cell_count() != 100:
		return "expected 100 occupied cells, got %d" % index.occupied_cell_count()
	for i in 100:
		index.remove(i)
	if index.occupied_cell_count() != 0:
		return "removing every id should leave no cells, got %d" % index.occupied_cell_count()
	if index.count() != 0:
		return "count should be zero after removing everything"
	return ""
