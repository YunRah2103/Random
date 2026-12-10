extends RefCounted
## Unit tests for PatrolPlanner: closed loops, waypoint bounds, route lengths,
## seeded determinism, index wrapping and empty-network behaviour.


func _make_network(seed_value: int = 1) -> RoadNetwork:
	var city := CityMapData.generate_synthetic(seed_value, Vector2(1200.0, 800.0))
	var network := RoadNetwork.new()
	network.build_from_city(city)
	return network


func _seeded(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func test_plan_route_is_a_closed_loop_on_the_grid() -> String:
	var network := _make_network()
	var planner := PatrolPlanner.new(network)
	var start := Vector2(420.0, 260.0)
	var route := planner.plan_route(start, 8, _seeded(11))
	if route.is_empty():
		return "expected a patrol route on a built network"
	if route.size() < 3:
		return "a patrol loop needs at least 3 entries, got %d" % route.size()
	var start_node := network.nearest_node(start)
	if route[0] != start_node:
		return "route should start at the nearest node (%d), got %d" % [start_node, route[0]]
	if route[route.size() - 1] != start_node:
		return "route should return to the start node, got %d" % route[route.size() - 1]
	if not planner.is_loop(route):
		return "is_loop should accept the planned route"
	for i in range(route.size() - 1):
		if network.shortest_path(route[i], route[i + 1]).is_empty():
			return "leg %d -> %d is not reachable on the road network" % [route[i], route[i + 1]]
	return ""


func test_waypoint_count_is_clamped() -> String:
	var network := _make_network()
	var planner := PatrolPlanner.new(network)
	var start := Vector2(600.0, 400.0)
	var minimum := planner.plan_route(start, -5, _seeded(3))
	if minimum.size() > PatrolPlanner.MIN_WAYPOINTS + 2:
		return "waypoint_count should clamp up to %d, route has %d entries" % [
			PatrolPlanner.MIN_WAYPOINTS, minimum.size()
		]
	var maximum := planner.plan_route(start, 999, _seeded(3))
	if maximum.size() > PatrolPlanner.MAX_WAYPOINTS + 2:
		return "waypoint_count should clamp down to %d, route has %d entries" % [
			PatrolPlanner.MAX_WAYPOINTS, maximum.size()
		]
	var default_route := planner.plan_route(start, PatrolPlanner.DEFAULT_WAYPOINTS, _seeded(3))
	if default_route.size() > PatrolPlanner.DEFAULT_WAYPOINTS + 2:
		return "default waypoints should produce at most %d entries, got %d" % [
			PatrolPlanner.DEFAULT_WAYPOINTS + 2, default_route.size()
		]
	return ""


func test_route_length_sums_every_leg() -> String:
	var network := _make_network(4)
	var planner := PatrolPlanner.new(network)
	var route := planner.plan_route(Vector2(100.0, 100.0), 10, _seeded(5))
	if route.is_empty():
		return "expected a route"
	var expected := 0.0
	for i in range(route.size() - 1):
		expected += network.node_positions[route[i]].distance_to(network.node_positions[route[i + 1]])
	var actual := planner.route_length(route)
	if actual <= 0.0:
		return "a loop over the grid should have a positive length"
	if not is_equal_approx(actual, expected):
		return "route_length %f should equal the summed legs %f" % [actual, expected]
	return ""


func test_seeded_rng_is_deterministic() -> String:
	var network := _make_network(2)
	var planner := PatrolPlanner.new(network)
	var start := Vector2(700.0, 500.0)
	var first := planner.plan_route(start, 12, _seeded(1234))
	var second := planner.plan_route(start, 12, _seeded(1234))
	var other := planner.plan_route(start, 12, _seeded(4321))
	if first != second:
		return "the same seed must produce the same route"
	if first == other:
		return "a different seed should explore a different route"
	return ""


func test_next_index_wraps() -> String:
	var planner := PatrolPlanner.new(RoadNetwork.new())
	var route := PackedInt32Array([5, 9, 2, 5])
	if planner.next_index(route, 0) != 1:
		return "index 0 should advance to 1"
	if planner.next_index(route, 2) != 3:
		return "index 2 should advance to 3"
	if planner.next_index(route, 3) != 0:
		return "the last index should wrap to 0"
	if planner.next_index(route, -1) != 0:
		return "negative indices should wrap as well"
	if planner.next_index(PackedInt32Array(), 0) != -1:
		return "an empty route has no next index"
	return ""


func test_is_loop_edge_cases() -> String:
	var planner := PatrolPlanner.new(RoadNetwork.new())
	if planner.is_loop(PackedInt32Array()):
		return "an empty route is not a loop"
	if planner.is_loop(PackedInt32Array([4])):
		return "a single node is not a loop"
	if planner.is_loop(PackedInt32Array([4, 5, 6])):
		return "an open route is not a loop"
	if not planner.is_loop(PackedInt32Array([4, 5, 4])):
		return "a closed route is a loop"
	return ""


func test_route_waypoints_match_node_positions() -> String:
	var network := _make_network(3)
	var planner := PatrolPlanner.new(network)
	var route := planner.plan_route(Vector2(200.0, 600.0), 5, _seeded(9))
	if route.is_empty():
		return "expected a route"
	var points := planner.route_waypoints(route)
	if points.size() != route.size():
		return "expected %d waypoints, got %d" % [route.size(), points.size()]
	for i in route.size():
		if points[i] != network.node_positions[route[i]]:
			return "waypoint %d does not match node %d" % [i, route[i]]
	if not planner.route_waypoints(PackedInt32Array([9999])).is_empty():
		return "out-of-range node indices should be rejected"
	return ""


func test_dead_end_restarts_instead_of_stalling() -> String:
	var city := CityMapData.from_dict({
		"bounds": {"x": 0, "y": 0, "w": 200, "h": 100},
		"roads": [
			{"class": "residential", "points": [[0, 0], [100, 0]]},
			{"class": "residential", "points": [[100, 0], [200, 0]]},
		],
	})
	var network := RoadNetwork.new()
	network.build_from_city(city)
	var planner := PatrolPlanner.new(network)
	var route := planner.plan_route_at_node(0, 10, _seeded(6))
	if route.is_empty():
		return "a walk on a dead-end line should still produce a loop"
	if not planner.is_loop(route):
		return "dead-end restarts must keep the route closed"
	if route.size() > 12:
		return "route exceeded the waypoint bound: %d entries" % route.size()
	return ""


func test_invalid_start_node_is_rejected() -> String:
	var planner := PatrolPlanner.new(_make_network())
	if not planner.plan_route_at_node(-1, 6, _seeded(1)).is_empty():
		return "negative start nodes should be rejected"
	if not planner.plan_route_at_node(999999, 6, _seeded(1)).is_empty():
		return "out-of-range start nodes should be rejected"
	return ""


func test_isolated_start_node_returns_empty() -> String:
	var network := _make_network()
	var isolated := network.node_count()
	network.node_positions.append(Vector2(-500.0, -500.0))
	network.adjacency.append([])
	var planner := PatrolPlanner.new(network)
	if not planner.plan_route_at_node(isolated, 6, _seeded(2)).is_empty():
		return "an isolated node cannot form a loop"
	return ""


func test_empty_network_returns_empty_results() -> String:
	var planner := PatrolPlanner.new(RoadNetwork.new())
	var rng := _seeded(1)
	if not planner.plan_route(Vector2(10.0, 10.0), 6, rng).is_empty():
		return "an unbuilt network should not produce a route"
	if not planner.plan_route_at_node(0, 6, rng).is_empty():
		return "an unbuilt network should not produce a route from a node"
	var route := PackedInt32Array([0, 1, 0])
	if not planner.route_waypoints(route).is_empty():
		return "waypoints need a built network"
	if planner.route_length(route) != 0.0:
		return "length needs a built network"
	if not planner.is_loop(route):
		return "is_loop should still work on raw indices without a network"
	var null_planner := PatrolPlanner.new(null)
	if not null_planner.plan_route(Vector2.ZERO, 6, rng).is_empty():
		return "a planner without a network should not produce a route"
	return ""
