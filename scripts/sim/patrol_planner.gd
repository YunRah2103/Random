class_name PatrolPlanner
extends RefCounted
## Plans closed patrol loops over a RoadNetwork graph for idle emergency units.
##
## A route is a PackedInt32Array of graph node indices shaped `start ... start`.
## `waypoint_count` is the number of intermediate nodes the walk tries to visit
## before returning to the start node, so a route has at most
## `waypoint_count + 2` entries. The walk stays inside the connected component
## of the start node, prefers nodes it has not visited yet and never steps back
## to the node it came from while another neighbour exists. At a dead end it
## restarts from another reachable node instead of stalling.

const MIN_WAYPOINTS := 3
const MAX_WAYPOINTS := 24
const DEFAULT_WAYPOINTS := 6

var network: RoadNetwork = null


func _init(network: RoadNetwork) -> void:
	self.network = network


func plan_route(
	start_position: Vector2,
	waypoint_count: int = DEFAULT_WAYPOINTS,
	rng: RandomNumberGenerator = null
) -> PackedInt32Array:
	## Plans a loop that starts at the graph node nearest to `start_position`.
	if not _has_network():
		return PackedInt32Array()
	var start_node := network.nearest_node(start_position)
	if start_node < 0:
		return PackedInt32Array()
	return plan_route_at_node(start_node, waypoint_count, rng)


func plan_route_at_node(
	start_node: int,
	waypoint_count: int = DEFAULT_WAYPOINTS,
	rng: RandomNumberGenerator = null
) -> PackedInt32Array:
	## Plans a loop from an existing graph node. Returns `start ... start` with at
	## least 3 entries, or an empty array when the network cannot form a loop.
	if not _has_network():
		return PackedInt32Array()
	if start_node < 0 or start_node >= network.node_count():
		return PackedInt32Array()
	var random: RandomNumberGenerator = rng if rng != null else _new_rng()
	var steps := clampi(waypoint_count, MIN_WAYPOINTS, MAX_WAYPOINTS)
	var component := _reachable_component(start_node)
	if component.size() < 2:
		return PackedInt32Array()

	var route := PackedInt32Array([start_node])
	var visited := {start_node: true}
	var current := start_node
	var previous := -1
	for _step in steps:
		var options := _neighbours_excluding(current, previous)
		var next := -1
		if options.is_empty():
			# Dead end: restart the walk from another node of the same component.
			next = _random_component_node(component, current, random)
			previous = -1
		else:
			next = _choose(options, visited, random)
			previous = current
		if next < 0:
			break
		route.append(next)
		visited[next] = true
		current = next
	if route[route.size() - 1] != start_node:
		route.append(start_node)
	if route.size() < 3:
		return PackedInt32Array()
	return route


func route_waypoints(route: PackedInt32Array) -> PackedVector2Array:
	## Node positions for every entry of `route`; empty when the route is invalid.
	var waypoints := PackedVector2Array()
	if not _is_valid_route(route):
		return waypoints
	for index in route:
		waypoints.append(network.node_positions[index])
	return waypoints


func route_length(route: PackedInt32Array) -> float:
	## Total metres along the route, summing RoadNetwork.path_length for every leg.
	var total := 0.0
	if not _is_valid_route(route):
		return total
	for i in range(route.size() - 1):
		var leg := PackedInt32Array([route[i], route[i + 1]])
		total += network.path_length(leg)
	return total


func next_index(route: PackedInt32Array, current: int) -> int:
	## Index after `current`, wrapping to 0 at the end. -1 for an empty route.
	if route.is_empty():
		return -1
	return (posmod(current, route.size()) + 1) % route.size()


func is_loop(route: PackedInt32Array) -> bool:
	## True when the route has at least 3 entries and ends where it started.
	return route.size() >= 3 and route[0] == route[route.size() - 1]


func _has_network() -> bool:
	return network != null and network.is_built()


func _is_valid_route(route: PackedInt32Array) -> bool:
	if not _has_network() or route.is_empty():
		return false
	for index in route:
		if index < 0 or index >= network.node_count():
			return false
	return true


func _new_rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng


func _neighbours_excluding(node: int, excluded: int) -> Array[int]:
	var options: Array[int] = []
	for edge in network.adjacency[node]:
		var neighbour: int = int(edge["to"])
		if neighbour != excluded:
			options.append(neighbour)
	return options


func _choose(options: Array[int], visited: Dictionary, rng: RandomNumberGenerator) -> int:
	if options.is_empty():
		return -1
	var unvisited: Array[int] = []
	for option in options:
		if not visited.has(option):
			unvisited.append(option)
	var pool: Array[int] = unvisited if not unvisited.is_empty() else options
	return pool[rng.randi_range(0, pool.size() - 1)]


func _random_component_node(component: PackedInt32Array, excluded: int, rng: RandomNumberGenerator) -> int:
	var pool: Array[int] = []
	for node in component:
		if node != excluded:
			pool.append(node)
	if pool.is_empty():
		return excluded
	return pool[rng.randi_range(0, pool.size() - 1)]


func _reachable_component(start: int) -> PackedInt32Array:
	var component := PackedInt32Array()
	var seen := {start: true}
	var stack: Array[int] = [start]
	while not stack.is_empty():
		var node: int = stack.pop_back()
		component.append(node)
		for edge in network.adjacency[node]:
			var neighbour: int = int(edge["to"])
			if not seen.has(neighbour):
				seen[neighbour] = true
				stack.append(neighbour)
	return component
