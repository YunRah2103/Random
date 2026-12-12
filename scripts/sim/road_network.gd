class_name RoadNetwork
extends RefCounted
## Road graph built from city polylines. Provides nearest-node lookup on a spatial grid,
## A* shortest paths with an LRU cache, and helpers to place units along a path.

const DEFAULT_SNAP_DISTANCE := 18.0
const MAX_CACHE_ENTRIES := 512
const MAX_SPEED_KPH := 100.0

const ROAD_SPEEDS := {
	"motorway": 100.0, "trunk": 80.0, "primary": 60.0, "secondary": 50.0,
	"tertiary": 40.0, "residential": 30.0, "unclassified": 30.0,
	"service": 20.0, "living_street": 15.0,
}

var node_positions := PackedVector2Array()
var adjacency: Array = []
var edge_count: int = 0

var _grid: Dictionary = {}
var _grid_cell: float = 64.0
var _path_cache: Dictionary = {}
var _cache_keys: Array[String] = []
## Connected-component lookup filled after the graph is built. OSM extracts
## often contain isolated stubs; spawn code uses the main component so units,
## stations and calls are always mutually reachable.
var _component_of := PackedInt32Array()
var _main_component := PackedInt32Array()


func build_from_city(city: CityMapData, snap_distance: float = DEFAULT_SNAP_DISTANCE) -> void:
	node_positions = PackedVector2Array()
	adjacency = []
	edge_count = 0
	_grid.clear()
	clear_cache()
	for road in city.roads:
		var points: PackedVector2Array = road["points"]
		var speed := speed_for_class(str(road["class"]))
		var road_class := str(road["class"])
		var previous := -1
		for point in points:
			var index := _get_or_add_node(point, snap_distance)
			if previous >= 0 and index != previous:
				_add_edge(previous, index, speed, road_class)
			previous = index
	_compute_components()


func is_built() -> bool:
	return not node_positions.is_empty() and not adjacency.is_empty()


func node_count() -> int:
	return node_positions.size()


static func speed_for_class(road_class: String) -> float:
	return float(ROAD_SPEEDS.get(road_class, 25.0))


func nearest_node(point: Vector2) -> int:
	if node_positions.is_empty():
		return -1
	var cell := Vector2i(floori(point.x / _grid_cell), floori(point.y / _grid_cell))
	var best := -1
	var best_distance := INF
	for radius in range(0, 16):
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var key := cell + Vector2i(dx, dy)
				if not _grid.has(key):
					continue
				for index in _grid[key]:
					var distance := node_positions[index].distance_squared_to(point)
					if distance < best_distance:
						best_distance = distance
						best = index
		if best >= 0:
			break
	return best


## Nodes of the largest connected component, in discovery order. Empty before
## the graph is built.
func main_component() -> PackedInt32Array:
	return _main_component


func main_component_size() -> int:
	return _main_component.size()


## True when [param node] belongs to the largest connected component.
func is_main_component(node: int) -> bool:
	if node < 0 or node >= _component_of.size():
		return false
	return _main_component.has(node)


## Nearest node that is reachable from the rest of the main road network. Falls
## back to [method nearest_node] when the graph is empty. Used for station,
## hospital and call placement so a dispatch route always exists.
func nearest_node_in_main_component(point: Vector2) -> int:
	if _main_component.is_empty():
		return nearest_node(point)
	var best := -1
	var best_distance := INF
	for node in _main_component:
		var distance := node_positions[node].distance_squared_to(point)
		if distance < best_distance:
			best_distance = distance
			best = node
	return best


func shortest_path(from_node: int, to_node: int) -> PackedInt32Array:
	if from_node < 0 or to_node < 0 or from_node >= node_positions.size() or to_node >= node_positions.size():
		return PackedInt32Array()
	if from_node == to_node:
		return PackedInt32Array([from_node])
	var cached := cached_path(from_node, to_node)
	if not cached.is_empty():
		return cached
	var path := compute_path(from_node, to_node)
	cache_path(from_node, to_node, path)
	return path


## Returns a cached path without computing one.
func cached_path(from_node: int, to_node: int) -> PackedInt32Array:
	var key := "%d:%d" % [from_node, to_node]
	if _path_cache.has(key):
		return _path_cache[key]
	return PackedInt32Array()


## Stores a path in the shared LRU cache. Main thread only.
func cache_path(from_node: int, to_node: int, path: PackedInt32Array) -> void:
	if path.is_empty():
		return
	var key := "%d:%d" % [from_node, to_node]
	if _path_cache.has(key):
		return
	_cache_path(key, path)


## Pure A* over the immutable graph. Safe to call from worker threads:
## it reads node_positions/adjacency and never touches the shared cache.
func compute_path(from_node: int, to_node: int) -> PackedInt32Array:
	if from_node < 0 or to_node < 0 or from_node >= node_positions.size() or to_node >= node_positions.size():
		return PackedInt32Array()
	if from_node == to_node:
		return PackedInt32Array([from_node])
	var target := node_positions[to_node]
	var open: Array[int] = [from_node]
	var g_score := {from_node: 0.0}
	var came_from := {}
	var closed := {}

	while not open.is_empty():
		var best_index := 0
		var best_f := INF
		for i in open.size():
			var node: int = open[i]
			var f: float = g_score[node] + _heuristic(node, target)
			if f < best_f:
				best_f = f
				best_index = i
		var current: int = open[best_index]
		open.remove_at(best_index)
		if current == to_node:
			var path := PackedInt32Array()
			var walk := to_node
			while walk != from_node:
				path.insert(0, walk)
				walk = came_from[walk]
			path.insert(0, from_node)
			return path
		closed[current] = true
		for edge in adjacency[current]:
			var neighbour: int = edge["to"]
			if closed.has(neighbour):
				continue
			var cost: float = g_score[current] + float(edge["length"]) * 3.6 / float(edge["speed"])
			if not g_score.has(neighbour) or cost < g_score[neighbour]:
				g_score[neighbour] = cost
				came_from[neighbour] = current
				if not open.has(neighbour):
					open.append(neighbour)
	return PackedInt32Array()


func path_length(path: PackedInt32Array) -> float:
	var total := 0.0
	for i in range(path.size() - 1):
		total += node_positions[path[i]].distance_to(node_positions[path[i + 1]])
	return total


func path_position(path: PackedInt32Array, travelled: float) -> Vector2:
	if path.is_empty():
		return Vector2.ZERO
	var remaining := maxf(0.0, travelled)
	for i in range(path.size() - 1):
		var a := node_positions[path[i]]
		var b := node_positions[path[i + 1]]
		var segment := a.distance_to(b)
		if remaining <= segment and segment > 0.0:
			return a.lerp(b, remaining / segment)
		remaining -= segment
	return node_positions[path[path.size() - 1]]


func edge_speed(a: int, b: int) -> float:
	if a < 0 or a >= adjacency.size():
		return 0.0
	for edge in adjacency[a]:
		if int(edge["to"]) == b:
			return float(edge["speed"])
	return 0.0


func clear_cache() -> void:
	_path_cache.clear()
	_cache_keys.clear()


func cache_size() -> int:
	return _path_cache.size()


func _heuristic(node: int, target: Vector2) -> float:
	return node_positions[node].distance_to(target) / (MAX_SPEED_KPH / 3.6)


## Flood-fills the undirected graph once after building and keeps the largest
## component. Ties keep the component discovered first, which is stable because
## nodes are created in road order.
func _compute_components() -> void:
	_component_of = PackedInt32Array()
	_component_of.resize(node_positions.size())
	_component_of.fill(-1)
	var best := PackedInt32Array()
	var component_id := 0
	for start in range(node_positions.size()):
		if _component_of[start] >= 0:
			continue
		var stack: Array[int] = [start]
		_component_of[start] = component_id
		var members := PackedInt32Array()
		while not stack.is_empty():
			var node: int = stack.pop_back()
			members.append(node)
			for edge in adjacency[node]:
				var neighbour := int(edge["to"])
				if _component_of[neighbour] < 0:
					_component_of[neighbour] = component_id
					stack.append(neighbour)
		if members.size() > best.size():
			best = members
		component_id += 1
	_main_component = best


func _cache_path(key: String, path: PackedInt32Array) -> void:
	_path_cache[key] = path
	_cache_keys.append(key)
	while _cache_keys.size() > MAX_CACHE_ENTRIES:
		_path_cache.erase(_cache_keys.pop_front())


func _get_or_add_node(position: Vector2, snap_distance: float) -> int:
	var cell := Vector2i(floori(position.x / _grid_cell), floori(position.y / _grid_cell))
	var best := -1
	var best_distance := snap_distance
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var key := cell + Vector2i(dx, dy)
			if not _grid.has(key):
				continue
			for index in _grid[key]:
				var distance := node_positions[index].distance_to(position)
				if distance <= best_distance:
					best_distance = distance
					best = index
	if best >= 0:
		return best
	var index := node_positions.size()
	node_positions.append(position)
	adjacency.append([])
	if not _grid.has(cell):
		_grid[cell] = []
	_grid[cell].append(index)
	return index


func _add_edge(a: int, b: int, speed: float, road_class: String) -> void:
	for edge in adjacency[a]:
		if int(edge["to"]) == b:
			return
	var length := node_positions[a].distance_to(node_positions[b])
	adjacency[a].append({"to": b, "speed": speed, "length": length, "class": road_class})
	adjacency[b].append({"to": a, "speed": speed, "length": length, "class": road_class})
	edge_count += 1
