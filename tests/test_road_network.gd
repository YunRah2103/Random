extends RefCounted


func _make_city() -> CityMapData:
	var city := CityMapData.from_dict({
		"id": "test-city",
		"display_name": "Test City",
		"bounds": {"x": 0, "y": 0, "w": 400, "h": 400},
		"roads": [
			{"class": "primary", "name": "Main Street", "points": [[0, 0], [100, 0], [200, 0]]},
			{"class": "residential", "name": "Cross Road", "points": [[100, -100], [100, 0], [100, 100]]},
		],
		"buildings": [[[10, 10], [30, 10], [30, 30]]],
		"districts": [{"name": "Old Town", "center": [100, 0], "radius": 150}],
	})
	return city


func test_city_parsing() -> String:
	var city := _make_city()
	if city.roads.size() != 2:
		return "expected 2 roads, got %d" % city.roads.size()
	if city.buildings.size() != 1:
		return "expected 1 building"
	if city.district_at(Vector2(120, 20)) != "Old Town":
		return "district lookup failed"
	if city.to_dict()["id"] != "test-city":
		return "serialisation lost the id"
	return ""


func test_network_builds_and_snaps_intersections() -> String:
	var network := RoadNetwork.new()
	network.build_from_city(_make_city())
	# 5 distinct points: (0,0) (100,0) (200,0) (100,-100) (100,100)
	if network.node_count() != 5:
		return "expected 5 nodes after snapping, got %d" % network.node_count()
	if network.edge_count != 4:
		return "expected 4 edges, got %d" % network.edge_count
	return ""


func test_nearest_node() -> String:
	var network := RoadNetwork.new()
	network.build_from_city(_make_city())
	var index := network.nearest_node(Vector2(104, 3))
	if index < 0 or network.node_positions[index] != Vector2(100, 0):
		return "nearest node should be (100, 0)"
	if RoadNetwork.speed_for_class("primary") != 60.0:
		return "primary road speed should be 60 kph"
	return ""


func test_shortest_path_and_cache() -> String:
	var network := RoadNetwork.new()
	network.build_from_city(_make_city())
	var a := network.nearest_node(Vector2(0, 0))
	var b := network.nearest_node(Vector2(100, 100))
	var path := network.shortest_path(a, b)
	if path.size() != 3:
		return "expected a 3-node path, got %d" % path.size()
	if not is_equal_approx(network.path_length(path), 200.0):
		return "expected 200 m path, got %f" % network.path_length(path)
	network.shortest_path(a, b)
	if network.cache_size() != 1:
		return "path cache should hold one entry, got %d" % network.cache_size()
	return ""


func test_path_position() -> String:
	var network := RoadNetwork.new()
	network.build_from_city(_make_city())
	var a := network.nearest_node(Vector2(0, 0))
	var b := network.nearest_node(Vector2(200, 0))
	var path := network.shortest_path(a, b)
	var middle := network.path_position(path, 50.0)
	if not middle.is_equal_approx(Vector2(50, 0)):
		return "expected (50, 0), got %s" % middle
	var end := network.path_position(path, 9999.0)
	if not end.is_equal_approx(Vector2(200, 0)):
		return "position should clamp to the path end, got %s" % end
	return ""


func test_unreachable_path_is_empty() -> String:
	var network := RoadNetwork.new()
	var city := CityMapData.from_dict({
		"bounds": {"x": 0, "y": 0, "w": 100, "h": 100},
		"roads": [
			{"class": "residential", "points": [[0, 0], [10, 0]]},
			{"class": "residential", "points": [[90, 90], [100, 90]]},
		],
	})
	network.build_from_city(city, 1.0)
	var a := network.nearest_node(Vector2(0, 0))
	var b := network.nearest_node(Vector2(100, 90))
	if network.shortest_path(a, b).size() != 0:
		return "disconnected components should return an empty path"
	return ""


## Spawn placement must stay on the main component: a station on an isolated
## stub can never reach a call, which is exactly the "dispatch does nothing" bug.
func test_main_component_placement() -> String:
	var network := RoadNetwork.new()
	var city := CityMapData.from_dict({
		"bounds": {"x": 0, "y": 0, "w": 100, "h": 100},
		"roads": [
			{"class": "residential", "points": [[0, 0], [10, 0]]},
			{"class": "residential", "points": [[90, 90], [100, 90]]},
		],
	})
	network.build_from_city(city, 1.0)
	if network.main_component_size() != 2:
		return "the main component should hold two nodes, got %d" % network.main_component_size()
	var stub := network.nearest_node(Vector2(100, 90))
	var main := network.nearest_node(Vector2(0, 0))
	if network.is_main_component(stub):
		return "the isolated stub should not be the main component"
	if not network.is_main_component(main):
		return "the first component should be the main one on a tie"
	if network.is_main_component(-1):
		return "an invalid node is never in the main component"
	# A point closest to the stub still snaps onto the reachable component.
	var snapped := network.nearest_node_in_main_component(Vector2(95, 90))
	if not network.is_main_component(snapped):
		return "nearest_node_in_main_component returned %d, outside the main component" % snapped
	if network.shortest_path(main, snapped).is_empty():
		return "a station placed through the helper must reach the main network"
	var on_main := network.nearest_node_in_main_component(Vector2(9, 1))
	if on_main != network.nearest_node(Vector2(9, 1)):
		return "when the nearest node is already reachable, keep it"
	return ""


func test_synthetic_city_is_connected() -> String:
	var city := CityMapData.generate_synthetic(7, Vector2(1200, 800))
	if city.roads.is_empty() or city.buildings.is_empty():
		return "synthetic city should contain roads and buildings"
	var network := RoadNetwork.new()
	network.build_from_city(city)
	var a := network.nearest_node(Vector2(10, 10))
	var b := network.nearest_node(Vector2(1190, 790))
	var path := network.shortest_path(a, b)
	if path.is_empty():
		return "synthetic grid should be fully connected"
	if city.district_at(city.bounds.get_center()) != "Old Town":
		return "centre should belong to Old Town"
	return ""
