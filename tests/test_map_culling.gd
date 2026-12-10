extends RefCounted


func test_building_spatial_query() -> String:
	var city := CityMapData.generate_synthetic(2, Vector2(800, 600))
	var renderer := MapRenderer.new()
	renderer.set_city(city)
	var all := renderer.building_candidates(Rect2(0, 0, 800, 600))
	if all.is_empty():
		renderer.free()
		return "expected buildings in a full-view query"
	if all.size() < city.buildings.size() * 0.8:
		renderer.free()
		return "expected most buildings, got %d of %d" % [all.size(), city.buildings.size()]
	var first := int(all[0])
	var center: Vector2 = renderer._building_bounds[first].get_center()
	var local := renderer.building_candidates(Rect2(center - Vector2(5, 5), Vector2(10, 10)))
	if not local.has(first):
		renderer.free()
		return "the queried building should be returned"
	if local.size() >= all.size():
		renderer.free()
		return "a small query should return fewer buildings than the full view"
	var far := renderer.building_candidates(Rect2(-5000, -5000, 10, 10))
	if not far.is_empty():
		renderer.free()
		return "expected no buildings far outside the city"
	renderer.free()
	return ""


func test_empty_renderer_query_is_safe() -> String:
	var renderer := MapRenderer.new()
	if not renderer.building_candidates(Rect2(0, 0, 100, 100)).is_empty():
		renderer.free()
		return "a renderer without a city should return no candidates"
	renderer.free()
	return ""
