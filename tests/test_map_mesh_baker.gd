extends RefCounted
## MapMeshBaker tests: baked surfaces and vertex colours, triangle counts,
## road quad geometry, invalid polygon filtering and determinism.

const EPSILON := 0.001


func test_synthetic_city_bakes_both_meshes() -> String:
	var city := CityMapData.generate_synthetic(7, Vector2(800.0, 600.0))
	var buildings := MapMeshBaker.build_buildings(city)
	var roads := MapMeshBaker.build_roads(city)
	if buildings.get_surface_count() != 1:
		return "expected one building surface, got %d" % buildings.get_surface_count()
	if roads.get_surface_count() != 1:
		return "expected one road surface, got %d" % roads.get_surface_count()
	if MapMeshBaker.count_triangles(buildings) <= 0:
		return "building mesh has no triangles"
	if MapMeshBaker.count_triangles(roads) <= 0:
		return "road mesh has no triangles"
	return ""


func test_empty_city_bakes_empty_mesh() -> String:
	var empty := CityMapData.new()
	var buildings := MapMeshBaker.build_buildings(empty)
	var roads := MapMeshBaker.build_roads(empty)
	if buildings.get_surface_count() != 0:
		return "an empty city should bake no building surface"
	if roads.get_surface_count() != 0:
		return "an empty city should bake no road surface"
	if MapMeshBaker.count_triangles(buildings) != 0:
		return "an empty building mesh should count zero triangles"
	if MapMeshBaker.count_triangles(null) != 0:
		return "counting triangles of null should be zero"
	return ""


func test_building_triangle_count_matches_triangulation() -> String:
	var city := CityMapData.generate_synthetic(3, Vector2(800.0, 600.0))
	var expected := 0
	for polygon in city.buildings:
		expected += floori(MapMeshBaker.polygon_triangles(polygon).size() / 3.0)
	var actual := MapMeshBaker.count_triangles(MapMeshBaker.build_buildings(city))
	if actual != expected:
		return "expected %d building triangles, baked %d" % [expected, actual]
	return ""


func test_road_triangle_count_matches_segments() -> String:
	var city := CityMapData.generate_synthetic(4, Vector2(500.0, 500.0))
	var expected_segments := 0
	for road in city.roads:
		var points: PackedVector2Array = road["points"]
		for index in range(points.size() - 1):
			if points[index].distance_squared_to(points[index + 1]) > 0.000001:
				expected_segments += 1
	var actual := MapMeshBaker.count_triangles(MapMeshBaker.build_roads(city, 0))
	if actual != expected_segments * 2:
		return "expected %d road triangles, baked %d" % [expected_segments * 2, actual]
	return ""


func test_road_quad_geometry() -> String:
	var a := Vector2(10.0, 20.0)
	var b := Vector2(110.0, 20.0)
	var width := 8.0
	var quad := MapMeshBaker.road_quad(a, b, width)
	if quad.size() != 4:
		return "road quad should have four corners, got %d" % quad.size()
	var direction := (b - a).normalized()
	var offset := Vector2(-direction.y, direction.x) * (width * 0.5)
	if not quad[0].is_equal_approx(a + offset):
		return "first corner is %s, expected %s" % [quad[0], a + offset]
	if not quad[1].is_equal_approx(b + offset):
		return "second corner is %s, expected %s" % [quad[1], b + offset]
	if not quad[2].is_equal_approx(b - offset):
		return "third corner is %s, expected %s" % [quad[2], b - offset]
	if not quad[3].is_equal_approx(a - offset):
		return "fourth corner is %s, expected %s" % [quad[3], a - offset]
	if absf(quad[0].distance_to(quad[3]) - width) > EPSILON:
		return "quad is %f wide at the start, expected %f" % [quad[0].distance_to(quad[3]), width]
	if absf(quad[1].distance_to(quad[2]) - width) > EPSILON:
		return "quad is %f wide at the end, expected %f" % [quad[1].distance_to(quad[2]), width]
	if absf((quad[1] - quad[0]).normalized().dot(direction) - 1.0) > EPSILON:
		return "quad is not oriented along the segment"
	if not MapMeshBaker.road_quad(a, a, width).is_empty():
		return "a zero-length segment should produce no quad"
	if not MapMeshBaker.road_quad(a, b, 0.0).is_empty():
		return "a zero-width road should produce no quad"
	return ""


func test_invalid_and_degenerate_polygons_are_skipped() -> String:
	var city := CityMapData.new()
	city.bounds = Rect2(0.0, 0.0, 100.0, 100.0)
	# A valid square.
	city.buildings.append(PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(10.0, 0.0), Vector2(10.0, 10.0), Vector2(0.0, 10.0),
	]))
	# A bow-tie: edges cross, so it is self-intersecting.
	var bow_tie := PackedVector2Array([
		Vector2(20.0, 0.0), Vector2(30.0, 10.0), Vector2(30.0, 0.0), Vector2(20.0, 10.0),
	])
	city.buildings.append(bow_tie)
	# A zero-area line.
	city.buildings.append(PackedVector2Array([
		Vector2(0.0, 20.0), Vector2(10.0, 20.0), Vector2(20.0, 20.0),
	]))
	if not MapMeshBaker.polygon_triangles(bow_tie).is_empty():
		return "a self-intersecting polygon should not triangulate"
	var mesh := MapMeshBaker.build_buildings(city)
	var triangles := MapMeshBaker.count_triangles(mesh)
	if triangles != 2:
		return "expected only the square to bake (2 triangles), got %d" % triangles
	return ""


func test_meshes_carry_matching_vertex_colors() -> String:
	var city := CityMapData.generate_synthetic(5, Vector2(800.0, 600.0))
	var meshes: Array[ArrayMesh] = [
		MapMeshBaker.build_buildings(city),
		MapMeshBaker.build_roads(city),
	]
	for mesh in meshes:
		if mesh.get_surface_count() != 1:
			return "expected one surface to inspect"
		var arrays := mesh.surface_get_arrays(0)
		var vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
		var colors: Variant = arrays[Mesh.ARRAY_COLOR]
		if not (colors is PackedColorArray):
			return "mesh surface has no per-vertex colours"
		if colors.size() != vertices.size():
			return "vertex and colour counts differ: %d vs %d" % [vertices.size(), colors.size()]
	return ""


func test_casing_grows_with_quality() -> String:
	var city := CityMapData.generate_synthetic(9, Vector2(600.0, 600.0))
	var low := MapMeshBaker.count_triangles(MapMeshBaker.build_roads(city, 0))
	var normal := MapMeshBaker.count_triangles(MapMeshBaker.build_roads(city, 1))
	var high := MapMeshBaker.count_triangles(MapMeshBaker.build_roads(city, 2))
	if not (low < normal and normal < high):
		return "expected casing to add triangles: low=%d normal=%d high=%d" % [low, normal, high]
	return ""


func test_counts_are_deterministic() -> String:
	var city := CityMapData.generate_synthetic(11, Vector2(900.0, 700.0))
	var first_buildings := MapMeshBaker.count_triangles(MapMeshBaker.build_buildings(city))
	var second_buildings := MapMeshBaker.count_triangles(MapMeshBaker.build_buildings(city))
	var first_roads := MapMeshBaker.count_triangles(MapMeshBaker.build_roads(city))
	var second_roads := MapMeshBaker.count_triangles(MapMeshBaker.build_roads(city))
	if first_buildings != second_buildings:
		return "building triangle count changed between bakes: %d vs %d" % [
			first_buildings, second_buildings,
		]
	if first_roads != second_roads:
		return "road triangle count changed between bakes: %d vs %d" % [first_roads, second_roads]
	return ""


func test_style_tables_match_renderer() -> String:
	if MapRenderer.ROAD_STYLES.size() != MapMeshBaker.ROAD_STYLES.size():
		return "road style tables have different sizes"
	for road_class in MapRenderer.ROAD_STYLES:
		if not MapMeshBaker.ROAD_STYLES.has(road_class):
			return "MapMeshBaker is missing road class '%s'" % road_class
		var renderer_style: Dictionary = MapRenderer.ROAD_STYLES[road_class]
		var baker_style: Dictionary = MapMeshBaker.ROAD_STYLES[road_class]
		if renderer_style["color"] != baker_style["color"]:
			return "colour drifted for road class '%s'" % road_class
		if float(renderer_style["width"]) != float(baker_style["width"]):
			return "width drifted for road class '%s'" % road_class
	if MapRenderer.BUILDING_PALETTE != MapMeshBaker.BUILDING_PALETTE:
		return "building palettes drifted"
	if MapRenderer.MAJOR_ROAD_CLASSES != MapMeshBaker.MAJOR_ROAD_CLASSES:
		return "major road class lists drifted"
	if MapRenderer.CASING_EXTRA_WIDTH != MapMeshBaker.CASING_EXTRA_WIDTH:
		return "casing width drifted"
	if MapRenderer.AREA_STYLES.size() != MapMeshBaker.AREA_STYLES.size():
		return "area style tables have different sizes"
	for kind in MapRenderer.AREA_STYLES:
		if not MapMeshBaker.AREA_STYLES.has(kind):
			return "MapMeshBaker is missing area kind '%s'" % kind
		if MapRenderer.AREA_STYLES[kind] != MapMeshBaker.AREA_STYLES[kind]:
			return "area style drifted for kind '%s'" % kind
	if MapRenderer.DEFAULT_AREA_KIND != MapMeshBaker.DEFAULT_AREA_KIND:
		return "default area kind drifted"
	return ""


func test_parks_and_water_bake_from_synthetic_city() -> String:
	var city := CityMapData.generate_synthetic(7, Vector2(800.0, 600.0))
	if city.areas.is_empty() or city.rivers.is_empty():
		return "the synthetic city should carry areas and a river"
	var parks := MapMeshBaker.build_parks(city, 2)
	var water := MapMeshBaker.build_water(city, 2)
	if parks.get_surface_count() != 1:
		return "expected one baked park surface, got %d" % parks.get_surface_count()
	if water.get_surface_count() != 1:
		return "expected one baked water surface, got %d" % water.get_surface_count()
	if MapMeshBaker.count_triangles(parks) <= 0:
		return "park mesh has no triangles"
	if MapMeshBaker.count_triangles(water) <= 0:
		return "water mesh has no triangles"
	var empty := CityMapData.new()
	if MapMeshBaker.build_parks(empty).get_surface_count() != 0:
		return "an empty city should bake no park surface"
	if MapMeshBaker.build_water(empty).get_surface_count() != 0:
		return "an empty city should bake no water surface"
	return ""


func test_water_layer_includes_river_and_quality_outline() -> String:
	var city := CityMapData.new()
	city.areas.append({
		"kind": "water",
		"name": "Pond",
		"points": PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(40.0, 0.0), Vector2(40.0, 40.0), Vector2(0.0, 40.0),
		]),
	})
	var polygon_only := MapMeshBaker.count_triangles(MapMeshBaker.build_water(city, 0))
	city.rivers.append({
		"name": "River",
		"width": 12.0,
		"points": PackedVector2Array([Vector2(0.0, 60.0), Vector2(100.0, 60.0)]),
	})
	var with_river := MapMeshBaker.count_triangles(MapMeshBaker.build_water(city, 0))
	if with_river <= polygon_only:
		return "a river should add water triangles (%d vs %d)" % [with_river, polygon_only]
	var outlined := MapMeshBaker.count_triangles(MapMeshBaker.build_water(city, 2))
	if outlined <= with_river:
		return "quality 2 should add banks/outlines (%d vs %d)" % [outlined, with_river]
	var parks := MapMeshBaker.build_parks(city)
	if parks.get_surface_count() != 0:
		return "a water-only area must not appear on the park layer"
	return ""

