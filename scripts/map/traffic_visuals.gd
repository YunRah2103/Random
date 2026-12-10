class_name TrafficVisuals
extends Node2D
## Animated vehicle dots flowing along the city road network.
##
## The layer lives in world space (metres, y down) under a [MapCamera], so the
## integration code feeds it the camera's visible rectangle, the simulation's
## [TrafficSystem] and a real-time delta. Dots are derived from the road
## polylines themselves: each road gets a deterministic number of vehicles based
## on its class and congestion, every vehicle moves at the traffic multiplier of
## its road and wraps around the polyline ends, and drawing is culled to the
## visible rectangle.
##
## Placement is deterministic: slot [code]i[/code] of road [code]r[/code] is
## seeded from [method slot_seed], so the same city plus the same advances always
## produce the same dots. Counts follow congestion, but surviving slots keep
## their travelled distance, so dots never teleport when the count changes.

const MAX_QUALITY := 2
## Hard cap on the dots drawn per frame, indexed by quality (low, normal, high).
const MAX_VEHICLES: Array[int] = [150, 280, 400]
## Vehicles allowed on a single road, indexed by quality.
const PER_ROAD_CAP: Array[int] = [1, 3, 6]
## Overall count scale per quality level.
const QUALITY_VEHICLE_SCALE: Array[float] = [0.5, 1.0, 1.5]

## Relative traffic density per OSM road class (1.0 = average road).
const ROAD_CLASS_DENSITY := {
	"motorway": 2.0,
	"trunk": 1.8,
	"primary": 1.6,
	"secondary": 1.2,
	"tertiary": 0.9,
	"residential": 0.55,
	"unclassified": 0.5,
	"living_street": 0.35,
	"service": 0.25,
}
const DEFAULT_ROAD_DENSITY := 0.4
## Vehicles per road at zero congestion; congestion multiplies this by up to
## [code]1 + CONGESTION_COUNT_BOOST[/code].
const BASE_VEHICLES_PER_ROAD := 1.0
const CONGESTION_COUNT_BOOST := 2.0

## Free-flow speed per road class in metres per second.
const ROAD_CLASS_SPEED := {
	"motorway": 28.0,
	"trunk": 24.0,
	"primary": 16.0,
	"secondary": 13.0,
	"tertiary": 11.0,
	"residential": 8.0,
	"unclassified": 8.0,
	"living_street": 5.0,
	"service": 4.0,
}
const DEFAULT_ROAD_SPEED := 7.0
const SPEED_VARIATION_MIN := 0.75
const SPEED_VARIATION_MAX := 1.15
## Distance in metres between the centre line and lane 1.
const LANE_WIDTH := 3.0
const SEED_SALT := 0x5f3759df

## Marker sizing: screen-space targets converted to world metres through the
## visible rectangle and clamped, so dots stay visible when zoomed out without
## swallowing the map when zoomed in.
const REFERENCE_VIEW_HEIGHT := 720.0
const CAR_SCREEN_LENGTH := 5.0
const CAR_WIDTH_RATIO := 0.5
const MIN_CAR_LENGTH := 1.2
const MAX_CAR_LENGTH := 18.0

const HEADLIGHT_COLOR := Color(0.93, 0.89, 0.72, 0.82)
const TAILLIGHT_COLOR := Color(0.84, 0.28, 0.24, 0.76)
const GLOW_ALPHA := 0.12

var _city: CityMapData = null
var _traffic: TrafficSystem = null
var _quality := 1
var _view_rect := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)
## Cached roads: {points, class, length, bounds, slots}. Each slot is
## {distance, direction, lane, speed, headlights}.
var _roads: Array[Dictionary] = []


## Replaces the displayed road network and rebuilds the road cache.
func set_city(city: CityMapData) -> void:
	if _city == city:
		return
	_city = city
	_rebuild_roads()
	_sync_vehicles()
	_request_redraw()


func get_city() -> CityMapData:
	return _city


## Sets the traffic model queried for congestion and speed. May be null, in
## which case roads flow at free speed.
func set_traffic(traffic: TrafficSystem) -> void:
	if _traffic == traffic:
		return
	_traffic = traffic
	_sync_vehicles()
	_request_redraw()


func get_traffic() -> TrafficSystem:
	return _traffic


## 0 = low, 1 = normal, 2 = high; values outside the range are clamped.
func set_quality(level: int) -> void:
	var clamped := clampi(level, 0, MAX_QUALITY)
	if clamped == _quality:
		return
	_quality = clamped
	_sync_vehicles()
	_request_redraw()


func quality() -> int:
	return _quality


## Updates the world-space culling rectangle, normally
## [code]MapCamera.visible_world_rect()[/code].
func set_view_rect(rect: Rect2) -> void:
	if _view_rect == rect:
		return
	_view_rect = rect
	_request_redraw()


func view_rect() -> Rect2:
	return _view_rect


## Advances every vehicle by [param delta_seconds] of real time, scaled by the
## speed multiplier of its road, and refreshes the counts for the current
## congestion. Distances wrap around each polyline.
func advance(delta_seconds: float) -> void:
	_sync_vehicles()
	if delta_seconds > 0.0:
		for road in _roads:
			var length := float(road["length"])
			if length <= 0.0:
				continue
			var multiplier := 1.0
			if _traffic != null:
				multiplier = _traffic.speed_multiplier(str(road["class"]))
			var slots: Array = road["slots"]
			for slot in slots:
				var step := float(slot["speed"]) * multiplier * float(slot["direction"]) * delta_seconds
				slot["distance"] = wrap_distance(float(slot["distance"]) + step, length)
	_request_redraw()


## Number of active dots; never above [method max_vehicles].
func vehicle_total() -> int:
	var total := 0
	for road in _roads:
		var slots: Array = road["slots"]
		total += slots.size()
	return total


## Snapshot of every active dot as
## [code]{road_index, road_class, position, direction, distance, length}[/code].
## Useful for tests and debug overlays.
func vehicle_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for road_index in range(_roads.size()):
		var road: Dictionary = _roads[road_index]
		var points: PackedVector2Array = road["points"]
		var length := float(road["length"])
		if length <= 0.0:
			continue
		var slots: Array = road["slots"]
		for slot in slots:
			var sample := sample_polyline(points, float(slot["distance"]) / length)
			var forward: Vector2 = sample["direction"]
			rows.append({
				"road_index": road_index,
				"road_class": str(road["class"]),
				"position": sample["position"],
				"direction": forward * float(slot["direction"]),
				"distance": float(slot["distance"]),
				"length": length,
			})
	return rows


## Dots whose marker bounds intersect [param view] (world space).
func visible_vehicle_rows(view: Rect2) -> Array[Dictionary]:
	var visible: Array[Dictionary] = []
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return visible
	var cull := view.grow(_car_length(view) * 0.5)
	for row in vehicle_rows():
		var position: Vector2 = row["position"]
		if cull.has_point(position):
			visible.append(row)
	return visible


## Dot budget for a quality level.
static func max_vehicles_for(quality_level: int) -> int:
	return MAX_VEHICLES[clampi(quality_level, 0, MAX_QUALITY)]


## Dot budget at the current quality.
func max_vehicles() -> int:
	return max_vehicles_for(_quality)


## Deterministic dot count for one road. Congestion is
## [code]1 - TrafficSystem.speed_multiplier(road_class)[/code]; the result grows
## with congestion and road importance and is clamped by the quality caps.
static func vehicle_count_for(road_class: String, congestion: float, quality_level: int) -> int:
	var clamped_quality := clampi(quality_level, 0, MAX_QUALITY)
	var density := float(ROAD_CLASS_DENSITY.get(road_class, DEFAULT_ROAD_DENSITY))
	var clamped_congestion := clampf(congestion, 0.0, 1.0)
	var wanted := BASE_VEHICLES_PER_ROAD * density
	wanted *= 1.0 + CONGESTION_COUNT_BOOST * clamped_congestion
	wanted *= QUALITY_VEHICLE_SCALE[clamped_quality]
	return clampi(roundi(wanted), 0, PER_ROAD_CAP[clamped_quality])


## Perpendicular offset for a lane: lane 0 is the centre line, positive lanes
## sit to the right of travel and negative lanes to the left.
static func lane_offset(direction: Vector2, lane: int) -> Vector2:
	if lane == 0:
		return Vector2.ZERO
	var travel := direction.normalized() if direction.length_squared() > 0.0 else Vector2.RIGHT
	var right := Vector2(-travel.y, travel.x)
	return right * (float(lane) * LANE_WIDTH)


## Position, forward direction and total length at the normalised distance
## [param t] along a polyline. [param t] is clamped to 0..1.
static func sample_polyline(points: PackedVector2Array, t: float) -> Dictionary:
	var result := {
		"position": Vector2.ZERO,
		"direction": Vector2.RIGHT,
		"length": 0.0,
	}
	if points.is_empty():
		return result
	result["position"] = points[0]
	if points.size() == 1:
		return result
	var total := 0.0
	for index in range(points.size() - 1):
		total += points[index].distance_to(points[index + 1])
	result["length"] = total
	if total <= 0.0:
		result["position"] = points[points.size() - 1]
		return result
	var target := clampf(t, 0.0, 1.0) * total
	var travelled := 0.0
	var last_direction := Vector2.RIGHT
	for index in range(points.size() - 1):
		var start := points[index]
		var end := points[index + 1]
		var segment := start.distance_to(end)
		if segment <= 0.0:
			continue
		last_direction = (end - start) / segment
		if target <= travelled + segment:
			var local := (target - travelled) / segment
			result["position"] = start.lerp(end, local)
			result["direction"] = last_direction
			return result
		travelled += segment
	result["position"] = points[points.size() - 1]
	result["direction"] = last_direction
	return result


## Wraps a travelled distance into 0..total. Negative values wrap backwards and
## a non-positive total collapses to 0.
static func wrap_distance(distance: float, total: float) -> float:
	if total <= 0.0 or not is_finite(total) or not is_finite(distance):
		return 0.0
	return fposmod(distance, total)


## Stable seed for vehicle slot [param vehicle_index] of [param road_index].
static func slot_seed(road_index: int, vehicle_index: int) -> int:
	return (road_index * 73856093) ^ (vehicle_index * 19349663) ^ SEED_SALT


func _rebuild_roads() -> void:
	_roads.clear()
	if _city == null:
		return
	for road in _city.roads:
		var points: PackedVector2Array = road["points"]
		if points.size() < 2:
			continue
		var sample := sample_polyline(points, 0.0)
		_roads.append({
			"points": points,
			"class": str(road.get("class", "residential")),
			"length": float(sample["length"]),
			"bounds": _polyline_bounds(points),
			"slots": [],
		})


## Grows or shrinks each road's slot list to the count allowed this frame.
func _sync_vehicles() -> void:
	var counts := _active_counts()
	for index in range(_roads.size()):
		var road: Dictionary = _roads[index]
		var slots: Array = road["slots"]
		var wanted := counts[index]
		while slots.size() > wanted:
			slots.pop_back()
		while slots.size() < wanted:
			slots.append(_make_slot(index, slots.size(), road))


## Wanted dots per road, scaled down to the global budget while keeping one
## dot per road first so traffic spreads over the whole city.
func _active_counts() -> PackedInt32Array:
	var wanted := PackedInt32Array()
	wanted.resize(_roads.size())
	var total := 0
	for index in range(_roads.size()):
		var road: Dictionary = _roads[index]
		if float(road["length"]) <= 0.0:
			continue
		var congestion := 0.0
		if _traffic != null:
			congestion = 1.0 - _traffic.speed_multiplier(str(road["class"]))
		var count := vehicle_count_for(str(road["class"]), congestion, _quality)
		wanted[index] = count
		total += count
	var budget := max_vehicles()
	if total <= budget:
		return wanted
	var allowed := PackedInt32Array()
	allowed.resize(_roads.size())
	var remaining := budget
	for index in range(wanted.size()):
		if remaining <= 0:
			break
		if wanted[index] > 0:
			allowed[index] = 1
			remaining -= 1
	for index in range(wanted.size()):
		if remaining <= 0:
			break
		var extra := mini(wanted[index] - allowed[index], remaining)
		allowed[index] = allowed[index] + extra
		remaining -= extra
	return allowed


func _make_slot(road_index: int, vehicle_index: int, road: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = slot_seed(road_index, vehicle_index)
	var length := float(road["length"])
	var direction := 1.0 if rng.randf() < 0.5 else -1.0
	return {
		"distance": wrap_distance(rng.randf() * length, length),
		"direction": direction,
		"lane": 1,
		"speed": _base_speed(str(road["class"])) * rng.randf_range(SPEED_VARIATION_MIN, SPEED_VARIATION_MAX),
		"headlights": direction > 0.0,
	}


static func _base_speed(road_class: String) -> float:
	return float(ROAD_CLASS_SPEED.get(road_class, DEFAULT_ROAD_SPEED))


func _draw() -> void:
	var view := _view_rect
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return
	var length := _car_length(view)
	var width := length * CAR_WIDTH_RATIO
	var cull := view.grow(length)
	for road in _roads:
		var bounds: Rect2 = road["bounds"]
		if not bounds.grow(length).intersects(view):
			continue
		var points: PackedVector2Array = road["points"]
		var road_length := float(road["length"])
		if road_length <= 0.0:
			continue
		var slots: Array = road["slots"]
		for slot in slots:
			var sample := sample_polyline(points, float(slot["distance"]) / road_length)
			var center: Vector2 = sample["position"]
			if not cull.has_point(center):
				continue
			var forward: Vector2 = sample["direction"]
			var direction := forward * float(slot["direction"])
			center += lane_offset(direction, int(slot["lane"]))
			_draw_vehicle(center, direction, length, width, bool(slot["headlights"]))


## Capsule marker: a dot at low quality, a rounded body at normal quality and
## an extra glow at high quality.
func _draw_vehicle(center: Vector2, direction: Vector2, length: float, width: float, headlights: bool) -> void:
	var color := HEADLIGHT_COLOR if headlights else TAILLIGHT_COLOR
	if _quality >= 2:
		draw_circle(center, width * 1.7, Color(color.r, color.g, color.b, GLOW_ALPHA))
	if _quality <= 0:
		draw_circle(center, width * 0.5, color)
		return
	var travel := direction.normalized() if direction.length_squared() > 0.0 else Vector2.RIGHT
	var half := maxf(length * 0.5 - width * 0.5, 0.0)
	var front := center + travel * half
	var rear := center - travel * half
	draw_line(rear, front, color, width, true)
	draw_circle(front, width * 0.5, color)
	draw_circle(rear, width * 0.5, color)


func _car_length(view: Rect2) -> float:
	var metres_per_pixel := maxf(view.size.y, 1.0) / REFERENCE_VIEW_HEIGHT
	return clampf(CAR_SCREEN_LENGTH * metres_per_pixel, MIN_CAR_LENGTH, MAX_CAR_LENGTH)


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()


static func _polyline_bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var min_x := points[0].x
	var min_y := points[0].y
	var max_x := min_x
	var max_y := min_y
	for index in range(1, points.size()):
		var point := points[index]
		min_x = minf(min_x, point.x)
		min_y = minf(min_y, point.y)
		max_x = maxf(max_x, point.x)
		max_y = maxf(max_y, point.y)
	return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)
