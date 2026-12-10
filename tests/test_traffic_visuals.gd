extends RefCounted
## TrafficVisuals tests: congestion-scaled counts, quality clamping, lane
## offsets, polyline sampling, distance wrapping, deterministic placement,
## state setters, culling and the global dot cap. Every test instantiates the
## Node2D but never adds it to the scene tree.

const EPSILON := 0.001


func _straight_line() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(150.0, 0.0)])


func _rush_hour_traffic(seed_value: int = 1) -> TrafficSystem:
	var traffic := TrafficSystem.new(seed_value)
	for step in range(8):
		traffic.update(15.0, 8)
	return traffic


func test_counts_scale_with_congestion() -> String:
	var free_primary := TrafficVisuals.vehicle_count_for("primary", 0.0, 2)
	var busy_primary := TrafficVisuals.vehicle_count_for("primary", 1.0, 2)
	if busy_primary <= free_primary:
		return "a congested primary road should show more dots (%d) than a free one (%d)" % [busy_primary, free_primary]
	var free_residential := TrafficVisuals.vehicle_count_for("residential", 0.0, 2)
	var busy_residential := TrafficVisuals.vehicle_count_for("residential", 1.0, 2)
	if busy_residential < free_residential:
		return "congestion must never reduce the dot count"
	if busy_primary <= busy_residential:
		return "a busy primary road should outdraw a busy residential road (%d <= %d)" % [busy_primary, busy_residential]
	for road_class in TrafficVisuals.ROAD_CLASS_DENSITY:
		var low := TrafficVisuals.vehicle_count_for(road_class, 0.0, 2)
		var mid := TrafficVisuals.vehicle_count_for(road_class, 0.5, 2)
		var high := TrafficVisuals.vehicle_count_for(road_class, 1.0, 2)
		if low > mid or mid > high:
			return "counts should be monotonic in congestion for %s: %d %d %d" % [road_class, low, mid, high]
	if TrafficVisuals.vehicle_count_for("primary", -5.0, 2) != free_primary:
		return "negative congestion should clamp to 0"
	if TrafficVisuals.vehicle_count_for("primary", 5.0, 2) != busy_primary:
		return "congestion above 1 should clamp to 1"
	if TrafficVisuals.vehicle_count_for("hovercraft", 1.0, 2) <= 0:
		return "unknown road classes should still get the default density"
	return ""


func test_counts_clamp_by_quality() -> String:
	for road_class in TrafficVisuals.ROAD_CLASS_DENSITY:
		var low := TrafficVisuals.vehicle_count_for(road_class, 1.0, 0)
		var normal := TrafficVisuals.vehicle_count_for(road_class, 1.0, 1)
		var high := TrafficVisuals.vehicle_count_for(road_class, 1.0, 2)
		if low > TrafficVisuals.PER_ROAD_CAP[0] or normal > TrafficVisuals.PER_ROAD_CAP[1] or high > TrafficVisuals.PER_ROAD_CAP[2]:
			return "%s exceeds a per-road cap: %d %d %d" % [road_class, low, normal, high]
		if low > normal or normal > high:
			return "%s count should not shrink with quality: %d %d %d" % [road_class, low, normal, high]
	if TrafficVisuals.vehicle_count_for("primary", 1.0, -4) != TrafficVisuals.vehicle_count_for("primary", 1.0, 0):
		return "quality below 0 should clamp to low"
	if TrafficVisuals.vehicle_count_for("primary", 1.0, 42) != TrafficVisuals.vehicle_count_for("primary", 1.0, 2):
		return "quality above MAX_QUALITY should clamp to high"
	if TrafficVisuals.max_vehicles_for(0) >= TrafficVisuals.max_vehicles_for(1):
		return "the dot budget should grow from low to normal quality"
	if TrafficVisuals.max_vehicles_for(1) >= TrafficVisuals.max_vehicles_for(2):
		return "the dot budget should grow from normal to high quality"
	if TrafficVisuals.max_vehicles_for(9) != TrafficVisuals.MAX_VEHICLES[2]:
		return "max_vehicles_for should clamp the quality"
	if TrafficVisuals.max_vehicles_for(-1) != TrafficVisuals.MAX_VEHICLES[0]:
		return "max_vehicles_for should clamp negative qualities"
	return ""


func test_lane_offsets_are_perpendicular() -> String:
	var direction := Vector2(0.6, 0.8)
	var center := TrafficVisuals.lane_offset(direction, 0)
	if center != Vector2.ZERO:
		return "lane 0 should sit on the centre line, got %s" % center
	var right := TrafficVisuals.lane_offset(direction, 1)
	var left := TrafficVisuals.lane_offset(direction, -1)
	if absf(right.dot(direction.normalized())) > EPSILON:
		return "lane offset should be perpendicular to the direction, dot = %f" % right.dot(direction)
	if absf(left.dot(direction.normalized())) > EPSILON:
		return "negative lane offset should be perpendicular too"
	if not right.is_equal_approx(-left):
		return "opposite lanes should mirror each other: %s vs %s" % [right, left]
	if right.length() <= EPSILON:
		return "lane 1 should be offset from the centre"
	if not TrafficVisuals.lane_offset(direction, 2).is_equal_approx(right * 2.0):
		return "lane offsets should scale linearly with the lane index"
	if TrafficVisuals.lane_offset(Vector2.ZERO, 1).length() <= EPSILON:
		return "a zero direction should fall back to a valid perpendicular"
	if TrafficVisuals.lane_offset(Vector2.RIGHT, 1) != Vector2.DOWN * TrafficVisuals.LANE_WIDTH:
		return "driving right should put lane 1 below the line (y down)"
	return ""


func test_sample_polyline_straight_line() -> String:
	var points := _straight_line()
	var start := TrafficVisuals.sample_polyline(points, 0.0)
	var middle := TrafficVisuals.sample_polyline(points, 0.5)
	var end := TrafficVisuals.sample_polyline(points, 1.0)
	if not is_equal_approx(float(start["length"]), 150.0):
		return "polyline length should be the total segment length, got %f" % float(start["length"])
	var start_pos: Vector2 = start["position"]
	if not start_pos.is_equal_approx(Vector2(0.0, 0.0)):
		return "t=0 should be the first point, got %s" % start_pos
	var middle_pos: Vector2 = middle["position"]
	if not middle_pos.is_equal_approx(Vector2(75.0, 0.0)):
		return "t=0.5 should be 75 m along a 150 m line, got %s" % middle_pos
	var end_pos: Vector2 = end["position"]
	if not end_pos.is_equal_approx(Vector2(150.0, 0.0)):
		return "t=1 should be the last point, got %s" % end_pos
	for sample in [start, middle, end]:
		var direction: Vector2 = sample["direction"]
		if not direction.is_equal_approx(Vector2.RIGHT):
			return "every sample of a straight +X line should point +X, got %s" % direction
	var beyond := TrafficVisuals.sample_polyline(points, 2.5)
	var beyond_pos: Vector2 = beyond["position"]
	if not beyond_pos.is_equal_approx(Vector2(150.0, 0.0)):
		return "t above 1 should clamp to the end, got %s" % beyond_pos
	var before := TrafficVisuals.sample_polyline(points, -1.0)
	var before_pos: Vector2 = before["position"]
	if not before_pos.is_equal_approx(Vector2(0.0, 0.0)):
		return "t below 0 should clamp to the start, got %s" % before_pos
	var corner := TrafficVisuals.sample_polyline(
		PackedVector2Array([Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0)]),
		0.75
	)
	var corner_pos: Vector2 = corner["position"]
	if not corner_pos.is_equal_approx(Vector2(100.0, 50.0)):
		return "t=0.75 of a 200 m L should be at (100, 50), got %s" % corner_pos
	var corner_dir: Vector2 = corner["direction"]
	if not corner_dir.is_equal_approx(Vector2.DOWN):
		return "after the corner the direction should turn down, got %s" % corner_dir
	var empty := TrafficVisuals.sample_polyline(PackedVector2Array(), 0.5)
	if float(empty["length"]) != 0.0:
		return "an empty polyline should have zero length"
	var single := TrafficVisuals.sample_polyline(PackedVector2Array([Vector2(7.0, 9.0)]), 0.3)
	var single_pos: Vector2 = single["position"]
	if not single_pos.is_equal_approx(Vector2(7.0, 9.0)):
		return "a single point should sample to itself, got %s" % single_pos
	var duplicated := TrafficVisuals.sample_polyline(
		PackedVector2Array([Vector2(5.0, 5.0), Vector2(5.0, 5.0), Vector2(15.0, 5.0)]),
		0.5
	)
	var duplicated_pos: Vector2 = duplicated["position"]
	if not duplicated_pos.is_equal_approx(Vector2(10.0, 5.0)):
		return "zero-length segments should be skipped, got %s" % duplicated_pos
	return ""


func test_wrap_distance() -> String:
	if not is_equal_approx(TrafficVisuals.wrap_distance(12.0, 10.0), 2.0):
		return "12 mod 10 should be 2, got %f" % TrafficVisuals.wrap_distance(12.0, 10.0)
	if not is_equal_approx(TrafficVisuals.wrap_distance(10.0, 10.0), 0.0):
		return "a full loop should wrap back to 0"
	if not is_equal_approx(TrafficVisuals.wrap_distance(0.0, 10.0), 0.0):
		return "zero distance stays zero"
	if not is_equal_approx(TrafficVisuals.wrap_distance(-3.0, 10.0), 7.0):
		return "negative distances should wrap backwards, got %f" % TrafficVisuals.wrap_distance(-3.0, 10.0)
	if not is_equal_approx(TrafficVisuals.wrap_distance(5.0, 0.0), 0.0):
		return "a zero total should return 0"
	if not is_equal_approx(TrafficVisuals.wrap_distance(5.0, -2.0), 0.0):
		return "a negative total should return 0"
	var backwards := TrafficVisuals.wrap_distance(-0.25, 10.0)
	if absf(backwards - 9.75) > EPSILON:
		return "-0.25 should wrap to 9.75, got %f" % backwards
	for step in range(-40, 41):
		var wrapped := TrafficVisuals.wrap_distance(float(step) * 1.7, 9.0)
		if wrapped < 0.0 or wrapped >= 9.0:
			return "wrapped distance %f left 0..9" % wrapped
	return ""


func test_deterministic_placement() -> String:
	if TrafficVisuals.slot_seed(3, 5) != TrafficVisuals.slot_seed(3, 5):
		return "slot seeds should be stable for the same indices"
	if TrafficVisuals.slot_seed(3, 5) == TrafficVisuals.slot_seed(3, 6):
		return "different vehicle indices should get different seeds"
	if TrafficVisuals.slot_seed(3, 5) == TrafficVisuals.slot_seed(4, 5):
		return "different road indices should get different seeds"
	var city := CityMapData.generate_synthetic(7)
	var traffic := TrafficSystem.new(3)
	var first := TrafficVisuals.new()
	var second := TrafficVisuals.new()
	first.set_city(city)
	second.set_city(city)
	first.set_traffic(traffic)
	second.set_traffic(traffic)
	first.set_quality(2)
	second.set_quality(2)
	for step in range(20):
		first.advance(0.2)
		second.advance(0.2)
	var a := first.vehicle_rows()
	var b := second.vehicle_rows()
	if a.size() != b.size():
		first.free()
		second.free()
		return "same inputs produced different dot counts: %d vs %d" % [a.size(), b.size()]
	if a.is_empty():
		first.free()
		second.free()
		return "expected vehicles on a synthetic city"
	for index in range(a.size()):
		var first_pos: Vector2 = a[index]["position"]
		var second_pos: Vector2 = b[index]["position"]
		if not first_pos.is_equal_approx(second_pos):
			first.free()
			second.free()
			return "dot %d diverged: %s vs %s" % [index, first_pos, second_pos]
		var first_dir: Vector2 = a[index]["direction"]
		var second_dir: Vector2 = b[index]["direction"]
		if not first_dir.is_equal_approx(second_dir):
			first.free()
			second.free()
			return "dot %d direction diverged" % index
	first.free()
	second.free()
	return ""


func test_set_city_and_traffic_state() -> String:
	var visuals := TrafficVisuals.new()
	if visuals.get_city() != null:
		visuals.free()
		return "city should start empty"
	if visuals.get_traffic() != null:
		visuals.free()
		return "traffic should start empty"
	if visuals.quality() != 1:
		visuals.free()
		return "quality should default to normal (1)"
	var city := CityMapData.generate_synthetic(11)
	var traffic := TrafficSystem.new(5)
	visuals.set_city(city)
	visuals.set_traffic(traffic)
	if visuals.get_city() != city:
		visuals.free()
		return "set_city should keep the city reference"
	if visuals.get_traffic() != traffic:
		visuals.free()
		return "set_traffic should keep the traffic reference"
	visuals.set_quality(7)
	if visuals.quality() != TrafficVisuals.MAX_QUALITY:
		visuals.free()
		return "quality should clamp to MAX_QUALITY, got %d" % visuals.quality()
	visuals.set_quality(-3)
	if visuals.quality() != 0:
		visuals.free()
		return "quality should clamp to 0, got %d" % visuals.quality()
	if visuals.max_vehicles() != TrafficVisuals.max_vehicles_for(0):
		visuals.free()
		return "max_vehicles should follow the current quality"
	var view := Rect2(10.0, 20.0, 300.0, 200.0)
	visuals.set_view_rect(view)
	if visuals.view_rect() != view:
		visuals.free()
		return "set_view_rect should store the rectangle"
	visuals.advance(0.1)
	if visuals.vehicle_total() <= 0:
		visuals.free()
		return "a city with roads should produce vehicles"
	visuals.free()
	return ""


func test_visible_rows_cull() -> String:
	var visuals := TrafficVisuals.new()
	visuals.set_city(CityMapData.generate_synthetic(5))
	visuals.set_quality(2)
	visuals.advance(0.1)
	var all := visuals.vehicle_rows()
	if all.is_empty():
		visuals.free()
		return "expected vehicles on a synthetic city"
	var wide := visuals.visible_vehicle_rows(Rect2(-10.0, -10.0, 2420.0, 2420.0))
	if wide.size() != all.size():
		visuals.free()
		return "a full-city view should keep every dot (%d vs %d)" % [wide.size(), all.size()]
	var away := visuals.visible_vehicle_rows(Rect2(100000.0, 100000.0, 10.0, 10.0))
	if not away.is_empty():
		visuals.free()
		return "a view far from the city should cull everything"
	var empty := visuals.visible_vehicle_rows(Rect2(0.0, 0.0, 0.0, 100.0))
	if not empty.is_empty():
		visuals.free()
		return "a zero-width view should cull everything"
	for row in all:
		var distance := float(row["distance"])
		var length := float(row["length"])
		if distance < 0.0 or distance >= length:
			visuals.free()
			return "dot distance %f should stay inside its road length %f" % [distance, length]
	visuals.free()
	return ""


func test_total_vehicles_capped() -> String:
	var city := CityMapData.generate_synthetic(3)
	var traffic := _rush_hour_traffic(1)
	var visuals := TrafficVisuals.new()
	visuals.set_city(city)
	visuals.set_traffic(traffic)
	for quality in range(TrafficVisuals.MAX_QUALITY + 1):
		visuals.set_quality(quality)
		visuals.advance(0.1)
		var total := visuals.vehicle_total()
		var budget := TrafficVisuals.max_vehicles_for(quality)
		if total > budget:
			visuals.free()
			return "quality %d drew %d dots over the %d budget" % [quality, total, budget]
		if total <= 0:
			visuals.free()
			return "quality %d produced no vehicles" % quality
		if quality == TrafficVisuals.MAX_QUALITY and total != budget:
			visuals.free()
			return "a busy city at high quality should fill the %d-dot budget, got %d" % [budget, total]
	var free_flow := TrafficSystem.new(1)
	visuals.set_traffic(free_flow)
	visuals.set_quality(TrafficVisuals.MAX_QUALITY)
	visuals.advance(0.1)
	if visuals.vehicle_total() > TrafficVisuals.max_vehicles_for(TrafficVisuals.MAX_QUALITY):
		visuals.free()
		return "free-flowing traffic exceeded the high-quality budget"
	# A small network keeps both totals under the budget, so congestion shows.
	var small := CityMapData.new()
	small.bounds = Rect2(0.0, 0.0, 1000.0, 1000.0)
	for index in range(10):
		small.roads.append({
			"class": "primary",
			"name": "",
			"points": PackedVector2Array([Vector2(0.0, float(index) * 20.0), Vector2(1000.0, float(index) * 20.0)]),
		})
	visuals.set_city(small)
	visuals.set_traffic(traffic)
	visuals.set_quality(TrafficVisuals.MAX_QUALITY)
	visuals.advance(0.1)
	var busy_small := visuals.vehicle_total()
	visuals.set_traffic(free_flow)
	visuals.advance(0.1)
	var free_small := visuals.vehicle_total()
	if free_small >= busy_small:
		visuals.free()
		return "rush-hour traffic should show more dots than free flow (%d vs %d)" % [free_small, busy_small]
	visuals.free()
	return ""


func test_circle_rim_and_quads() -> String:
	var rim := TrafficVisuals.circle_rim(2.0, 8)
	if rim.size() != 8:
		return "expected 8 rim points, got %d" % rim.size()
	for point in rim:
		if absf(point.length() - 2.0) > EPSILON:
			return "rim point %s is off the 2 m circle" % point
	if not rim[0].is_equal_approx(Vector2(2.0, 0.0)):
		return "the first rim point should sit at angle 0, got %s" % rim[0]
	if TrafficVisuals.circle_rim(2.0, -4).size() != 3:
		return "segments should clamp to at least 3"
	var collapsed := TrafficVisuals.circle_rim(-1.0, 8)
	for point in collapsed:
		if point != Vector2.ZERO:
			return "a negative radius should collapse to the origin"
	var center := Vector2(10.0, -5.0)
	var quad := TrafficVisuals.dot_quad(center, 3.0)
	if quad.size() != 4:
		return "a dot quad should have four corners"
	if quad[0] != center + Vector2(-3.0, -3.0) or quad[2] != center + Vector2(3.0, 3.0):
		return "dot quad corners are wrong: %s" % quad
	if TrafficVisuals.dot_quad(center, -2.0)[0] != center:
		return "a negative dot radius should clamp to zero"
	var capsule := TrafficVisuals.capsule_quad(Vector2(0.0, 0.0), Vector2(10.0, 0.0), 4.0)
	if capsule.size() != 4:
		return "a capsule body should be a quad"
	if not capsule[0].is_equal_approx(Vector2(0.0, 2.0)) or not capsule[1].is_equal_approx(Vector2(10.0, 2.0)):
		return "capsule corners should sit half a width off the axis: %s" % capsule
	if not capsule[2].is_equal_approx(Vector2(10.0, -2.0)) or not capsule[3].is_equal_approx(Vector2(0.0, -2.0)):
		return "capsule right side is wrong: %s" % capsule
	var diagonal := TrafficVisuals.capsule_quad(Vector2.ZERO, Vector2(6.0, 8.0), 2.0)
	var along := (diagonal[1] - diagonal[0]).normalized()
	if not along.is_equal_approx(Vector2(0.6, 0.8)):
		return "the capsule side should follow the travel direction, got %s" % along
	var across := diagonal[3] - diagonal[0]
	if absf(across.normalized().dot(Vector2(0.6, 0.8))) > EPSILON:
		return "the capsule cap edge should be perpendicular to travel"
	if absf(across.length() - 2.0) > EPSILON:
		return "the capsule cap edge should span the full width, got %f" % across.length()
	var degenerate := TrafficVisuals.capsule_quad(Vector2(5.0, 5.0), Vector2(5.0, 5.0), 0.0)
	for point in degenerate:
		if not point.is_equal_approx(Vector2(5.0, 5.0)):
			return "a zero-length capsule should collapse to its point"
	return ""


func test_mesh_batches_all_vehicles() -> String:
	var city := CityMapData.generate_synthetic(5)
	var traffic := _rush_hour_traffic(2)
	var visuals := TrafficVisuals.new()
	visuals.set_city(city)
	visuals.set_traffic(traffic)
	var view := Rect2(-50.0, -50.0, 2500.0, 2500.0)
	visuals.set_view_rect(view)
	for quality in range(TrafficVisuals.MAX_QUALITY + 1):
		visuals.set_quality(quality)
		visuals.advance(0.1)
		var rows := visuals.visible_vehicle_rows(view)
		if rows.is_empty():
			visuals.free()
			return "expected visible vehicles at quality %d" % quality
		var vertices := visuals._build_vehicle_mesh(view)
		var per_vehicle := 0
		if quality <= 0:
			per_vehicle = TrafficVisuals.CIRCLE_SEGMENTS * 3
		else:
			per_vehicle = TrafficVisuals.CIRCLE_SEGMENTS * 3 * 2 + 6
		if quality >= 2:
			per_vehicle += TrafficVisuals.CIRCLE_SEGMENTS * 3
		if vertices != rows.size() * per_vehicle:
			visuals.free()
			return "quality %d: expected %d batched vertices for %d dots, got %d" % [
				quality, rows.size() * per_vehicle, rows.size(), vertices
			]
		var arrays := visuals._mesh.surface_get_arrays(0)
		var positions: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		if positions.size() != vertices or colors.size() != vertices:
			visuals.free()
			return "quality %d: mesh arrays do not match the vertex count" % quality
		for color in colors:
			if color.a <= 0.0:
				visuals.free()
				return "quality %d: marker colours must be visible" % quality
		for position in positions:
			if not view.grow(64.0).has_point(Vector2(position.x, position.y)):
				visuals.free()
				return "quality %d: vertex %s escaped the culled view" % [quality, position]
	if visuals._build_vehicle_mesh(Rect2(100000.0, 100000.0, 10.0, 10.0)) != 0:
		visuals.free()
		return "a view far from the city should emit no geometry"
	visuals.free()
	return ""
