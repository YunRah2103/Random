extends RefCounted
## UnitLayer tests: service colours, marker sizing, culling, siren phase and the
## row/selection state. The layer is a Node2D, so each test frees it but never
## adds it to the scene tree.

const EPSILON := 0.0001


func test_service_colors() -> String:
	var police := UnitLayer.service_color("police")
	var fire := UnitLayer.service_color("fire")
	var ambulance := UnitLayer.service_color("ambulance")
	if not police.is_equal_approx(Color(77.0 / 255.0, 163.0 / 255.0, 255.0 / 255.0)):
		return "police colour should be #4da3ff, got %s" % police
	if not fire.is_equal_approx(Color(255.0 / 255.0, 107.0 / 255.0, 74.0 / 255.0)):
		return "fire colour should be #ff6b4a, got %s" % fire
	if not ambulance.is_equal_approx(Color(61.0 / 255.0, 220.0 / 255.0, 151.0 / 255.0)):
		return "ambulance colour should be #3ddc97, got %s" % ambulance
	if police == fire or fire == ambulance or police == ambulance:
		return "the three services should have distinct colours"
	var fallback := UnitLayer.service_color("coast_guard")
	if not fallback.is_equal_approx(UnitLayer.DEFAULT_SERVICE_COLOR):
		return "unknown services should use the default colour, got %s" % fallback
	if not UnitLayer.service_color("  POLICE ").is_equal_approx(police):
		return "service lookup should ignore case and surrounding whitespace"
	return ""


func test_marker_radius_clamps() -> String:
	var far := UnitLayer.marker_radius(0.00001)
	if not is_equal_approx(far, UnitLayer.MAX_MARKER_RADIUS):
		return "tiny zoom should clamp to MAX_MARKER_RADIUS, got %f" % far
	var near := UnitLayer.marker_radius(100000.0)
	if not is_equal_approx(near, UnitLayer.MIN_MARKER_RADIUS):
		return "huge zoom should clamp to MIN_MARKER_RADIUS, got %f" % near
	var normal := UnitLayer.marker_radius(1.0)
	if not is_equal_approx(normal, UnitLayer.MARKER_SCREEN_RADIUS):
		return "zoom 1 should give the base radius, got %f" % normal
	if UnitLayer.marker_radius(0.5) <= UnitLayer.marker_radius(1.0):
		return "markers should shrink (in world units) as zoom grows"
	if UnitLayer.marker_radius(2.0) > UnitLayer.marker_radius(1.0):
		return "markers should not grow in world units as zoom grows"
	return ""


func test_visible_rows_filters() -> String:
	var layer := UnitLayer.new()
	layer.set_zoom_level(1.0)
	var rows: Array[Dictionary] = [
		{"id": 1, "position": Vector2(50.0, 50.0), "service": "police", "state": "idle", "name": "P1"},
		{"id": 2, "position": Vector2(500.0, 500.0), "service": "fire", "state": "idle", "name": "F2"},
		{"id": 3, "position": Vector2(150.0, 50.0), "service": "ambulance", "state": "idle", "name": "A3"},
		{"id": 4, "position": Vector2(105.0, 50.0), "service": "police", "state": "idle", "name": "P4"},
	]
	layer.set_units(rows)
	var visible := layer.visible_rows(Rect2(0.0, 0.0, 100.0, 100.0))
	if visible.size() != 2:
		layer.free()
		return "expected 2 visible rows (inside and edge overlap), got %d" % visible.size()
	var ids: Array[int] = []
	for row in visible:
		ids.append(int(row["id"]))
	if not ids.has(1) or not ids.has(4):
		layer.free()
		return "visible rows should be ids 1 and 4, got %s" % [ids]
	var empty := layer.visible_rows(Rect2(0.0, 0.0, 0.0, 100.0))
	if not empty.is_empty():
		layer.free()
		return "a zero-width view should cull everything"
	var everything := layer.visible_rows(Rect2(-1000.0, -1000.0, 3000.0, 3000.0))
	if everything.size() != rows.size():
		layer.free()
		return "a view covering the world should keep all rows"
	layer.free()
	return ""


func test_siren_alpha_range() -> String:
	var steps := 360
	var lowest := 2.0
	var highest := -1.0
	for index in range(steps + 1):
		var phase := TAU * float(index) / float(steps)
		var alpha := UnitLayer.siren_alpha(phase)
		if alpha < UnitLayer.SIREN_MIN_ALPHA - EPSILON or alpha > UnitLayer.SIREN_MAX_ALPHA + EPSILON:
			return "siren alpha %f out of range at phase %f" % [alpha, phase]
		lowest = minf(lowest, alpha)
		highest = maxf(highest, alpha)
	if highest < UnitLayer.SIREN_MAX_ALPHA - EPSILON:
		return "siren never reaches full brightness (max %f)" % highest
	if lowest > UnitLayer.SIREN_MIN_ALPHA + EPSILON:
		return "siren never dims to the minimum (min %f)" % lowest
	if absf(UnitLayer.siren_alpha(0.0) - UnitLayer.siren_alpha(TAU)) > EPSILON:
		return "siren alpha should be periodic over TAU"
	return ""


func test_heading_tick() -> String:
	var small := UnitLayer.heading_tick(4.0)
	var large := UnitLayer.heading_tick(12.0)
	if small.size() != 2 or large.size() != 2:
		return "heading tick should contain two points"
	if small[1].x <= small[0].x:
		return "heading tick should point along +X"
	if large[1].x <= small[1].x:
		return "heading tick should scale with the marker radius"
	var zero := UnitLayer.heading_tick(0.0)
	if zero[0] != Vector2.ZERO or zero[1] != Vector2.ZERO:
		return "zero radius should produce a zero-length tick"
	var negative := UnitLayer.heading_tick(-5.0)
	if negative[1].x < 0.0:
		return "negative radius should clamp to zero"
	return ""


## The three services must read apart by silhouette length and colour.
func test_vehicle_art_is_distinct_per_service() -> String:
	if UnitLayer.vehicle_length("fire") <= UnitLayer.vehicle_length("police"):
		return "the fire truck should be longer than the police car"
	if UnitLayer.vehicle_length("ambulance") <= UnitLayer.vehicle_length("police"):
		return "the ambulance should be longer than the police car"
	if UnitLayer.vehicle_length(" FIRE ") != UnitLayer.vehicle_length("fire"):
		return "vehicle length lookup should trim and ignore case"
	var police := UnitLayer.vehicle_palette("police")
	var fire := UnitLayer.vehicle_palette("fire")
	var ambulance := UnitLayer.vehicle_palette("ambulance")
	if police["body"] == fire["body"] or fire["body"] == ambulance["body"] or police["body"] == ambulance["body"]:
		return "each service should have a distinct body colour"
	if police["light"] == fire["light"] or fire["light"] == ambulance["light"]:
		return "each service should have a distinct emergency light colour"
	if UnitLayer.vehicle_palette("coast_guard")["body"] != police["body"]:
		return "unknown services should fall back to the police vehicle art"
	return ""


func test_set_units_and_selection() -> String:
	var layer := UnitLayer.new()
	if layer.selected_id() != -1:
		layer.free()
		return "selection should start cleared"
	var rows: Array[Dictionary] = [
		{"id": 7, "position": Vector2(10.0, 20.0), "service": "fire", "state": "en_route", "name": "Fire 7"},
		{"id": 8, "position": Vector2(30.0, 40.0), "service": "police", "state": "idle", "name": "Police 8"},
	]
	layer.set_units(rows)
	if layer.units().size() != 2:
		layer.free()
		return "set_units should keep both rows"
	if int(layer.units()[0]["id"]) != 7:
		layer.free()
		return "set_units should preserve row order"
	layer.set_selected(7)
	if layer.selected_id() != 7:
		layer.free()
		return "set_selected should store the id"
	layer.set_selected(7)
	if layer.selected_id() != 7:
		layer.free()
		return "re-selecting the same id should keep it selected"
	var empty: Array[Dictionary] = []
	layer.set_units(empty)
	if not layer.units().is_empty():
		layer.free()
		return "set_units with an empty array should clear the rows"
	layer.free()
	return ""


func test_zoom_level_state() -> String:
	var layer := UnitLayer.new()
	layer.set_zoom_level(2.5)
	if not is_equal_approx(layer.zoom_level(), 2.5):
		layer.free()
		return "set_zoom_level should store the zoom, got %f" % layer.zoom_level()
	layer.set_zoom_level(-4.0)
	if layer.zoom_level() <= 0.0:
		layer.free()
		return "zoom should clamp to a positive value, got %f" % layer.zoom_level()
	var view := Rect2(10.0, 20.0, 30.0, 40.0)
	layer.set_view_rect(view)
	if layer.view_rect() != view:
		layer.free()
		return "set_view_rect should store the culling rectangle"
	layer.free()
	return ""


func test_advance_wraps_phase() -> String:
	var layer := UnitLayer.new()
	layer.advance(0.25)
	if not is_equal_approx(layer.animation_time(), 0.25):
		layer.free()
		return "advance should accumulate animation time"
	if layer.siren_phase() < 0.0 or layer.siren_phase() >= TAU:
		layer.free()
		return "siren phase out of range after one advance: %f" % layer.siren_phase()
	var before_negative := layer.siren_phase()
	layer.advance(-1.0)
	if not is_equal_approx(layer.siren_phase(), before_negative):
		layer.free()
		return "negative deltas should be ignored"
	var before_wrap := layer.siren_phase()
	layer.advance(TAU / UnitLayer.SIREN_SPEED)
	if absf(layer.siren_phase() - before_wrap) > 0.001:
		layer.free()
		return "a full siren cycle should wrap back to the same phase (%f vs %f)" % [
			layer.siren_phase(), before_wrap
		]
	for index in range(1000):
		layer.advance(0.05)
		if layer.siren_phase() < 0.0 or layer.siren_phase() >= TAU:
			layer.free()
			return "siren phase left 0..TAU after %d steps: %f" % [index, layer.siren_phase()]
	layer.free()
	return ""


## Overlapping vehicles fan onto a ring so each one stays individually tappable.
func test_cluster_offsets_keep_markers_apart() -> String:
	var single := UnitLayer.cluster_offsets(1, 0.5)
	if single.size() != 1 or single[0] != Vector2.ZERO:
		return "one marker should stay on its point"
	var none := UnitLayer.cluster_offsets(0, 0.5)
	if not none.is_empty():
		return "zero markers should produce no offsets"
	for count in [2, 3, 5, 9]:
		var zoom := 0.4
		var offsets := UnitLayer.cluster_offsets(count, zoom)
		if offsets.size() != count:
			return "expected %d offsets, got %d" % [count, offsets.size()]
		for a in count:
			for b in range(a + 1, count):
				var screen_distance := offsets[a].distance_to(offsets[b]) * zoom
				if screen_distance < UnitLayer.CLUSTER_SPACING_SCREEN - 0.01:
					return "%d markers: screen gap %f below %f" % [
						count, screen_distance, UnitLayer.CLUSTER_SPACING_SCREEN
					]
	# Screen-space offsets are zoom independent: world offsets scale inversely.
	var near := UnitLayer.cluster_offsets(3, 1.0)
	var far := UnitLayer.cluster_offsets(3, 0.5)
	for index in 3:
		if not is_equal_approx(far[index].x, near[index].x * 2.0):
			return "world offsets should double when zoom halves"
	return ""


## Display positions are unique per row even when every unit shares a point.
func test_cluster_display_positions_are_individual() -> String:
	var rows: Array[Dictionary] = [
		{"id": 10, "position": Vector2(500.0, 500.0)},
		{"id": 11, "position": Vector2(500.0, 500.0)},
		{"id": 12, "position": Vector2(500.0, 500.0)},
		{"id": 20, "position": Vector2(900.0, 900.0)},
	]
	var positions := UnitLayer.cluster_display_positions(rows, 0.5)
	if positions.size() != 4:
		return "every row should get a display position, got %d" % positions.size()
	var seen: Dictionary = {}
	for id in positions:
		var key := Vector2i(roundi(positions[id].x), roundi(positions[id].y))
		if seen.has(key):
			return "two units share the same display position %s" % key
		seen[key] = true
	var far: Vector2 = positions[20]
	if far.distance_to(Vector2(900.0, 900.0)) > 0.001:
		return "a lone unit should stay on its point, got %s" % far
	# The cluster ring is centred on the shared point.
	var average: Vector2 = (positions[10] + positions[11] + positions[12]) / 3.0
	if average.distance_to(Vector2(500.0, 500.0)) > 0.001:
		return "cluster should stay centred on the shared point, got %s" % average
	return ""


## Touch picking is generous, zoom independent on screen, and deterministic.
func test_hit_radius_and_nearest_unit() -> String:
	var touch := UnitLayer.hit_radius(0.5, true)
	var mouse := UnitLayer.hit_radius(0.5, false)
	if not is_equal_approx(touch, UnitLayer.HIT_RADIUS_SCREEN_TOUCH / 0.5):
		return "touch radius should be the screen radius over zoom"
	if touch <= mouse:
		return "fingers should get a bigger radius than mice"
	if not is_equal_approx(UnitLayer.hit_radius(2.0, true), touch * 0.25):
		return "hit radius should shrink in world units as zoom grows"
	var rows: Array[Dictionary] = [
		{"id": 4, "position": Vector2(100.0, 100.0)},
		{"id": 5, "position": Vector2(130.0, 100.0)},
	]
	var display := {4: Vector2(100.0, 100.0), 5: Vector2(130.0, 100.0)}
	if UnitLayer.nearest_unit(rows, display, Vector2(101.0, 100.0), 20.0) != 4:
		return "nearest_unit should pick the closest marker"
	if UnitLayer.nearest_unit(rows, display, Vector2(115.0, 100.0), 20.0) != 4:
		return "a tie should break toward the lower id"
	if UnitLayer.nearest_unit(rows, display, Vector2(500.0, 100.0), 20.0) != -1:
		return "nothing should be picked outside the radius"
	# Display positions win over the raw row position.
	if UnitLayer.nearest_unit(rows, display, Vector2(129.0, 100.0), 20.0) != 5:
		return "hit testing should use the fanned display position"
	return ""


## Each unit state gets a distinct colour and a readable status label; only
## moving units pulse their ring.
func test_state_styles() -> String:
	var seen: Dictionary = {}
	for key in UnitLayer.STATE_STYLES.keys():
		var style: Dictionary = UnitLayer.state_style(str(key))
		var color: Color = style["color"]
		if str(style["label"]).is_empty():
			return "%s should have a status label" % key
		if not str(style["glyph"]).is_empty() and not ["dot", "arrow", "ring", "cross", "home", "moon"].has(str(style["glyph"])):
			return "%s has an unknown pip glyph %s" % [key, style["glyph"]]
		for other in seen.keys():
			if (seen[other] as Color).is_equal_approx(color):
				return "%s and %s should not share a status colour" % [key, other]
		seen[key] = color
	if not bool(UnitLayer.state_style("en_route")["pulse"]):
		return "en_route should pulse"
	if bool(UnitLayer.state_style("on_scene")["pulse"]):
		return "on_scene should be a solid ring"
	var unknown := UnitLayer.state_style("stuck_in_traffic")
	if str(unknown["label"]) != "STUCK IN TRAFFIC":
		return "unknown states should keep a readable label, got '%s'" % unknown["label"]
	if UnitLayer.state_style("")["glyph"] != UnitLayer.DEFAULT_STATE_STYLE["glyph"]:
		return "an empty state should use the default glyph"
	return ""


## Headings come from the row when present and fall back to east-aligned art.
func test_heading_for_row() -> String:
	if UnitLayer.heading_for_row({}) != 0.0:
		return "a row without a heading should draw at angle 0"
	if not is_equal_approx(UnitLayer.heading_for_row({"heading": PI * 0.5}), PI * 0.5):
		return "a numeric heading should pass through"
	var from_vector := UnitLayer.heading_for_row({"heading": Vector2.LEFT})
	if not is_equal_approx(from_vector, PI):
		return "a direction vector should become its angle, got %f" % from_vector
	if UnitLayer.heading_for_row({"heading": NAN}) != 0.0:
		return "NAN headings should fall back to 0"
	if UnitLayer.heading_for_row({"heading": "north"}) != 0.0:
		return "malformed headings should fall back to 0"
	return ""


## The capsule plate is closed, symmetric and scales with the radius.
func test_capsule_outline() -> String:
	var outline := UnitLayer.capsule_outline(Vector2.ZERO, 0.58, 0.98, 6)
	var expected := (6 + 1) * 2
	if outline.size() != expected:
		return "expected %d capsule points, got %d" % [expected, outline.size()]
	var bounds := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		bounds = bounds.expand(point)
	if not is_equal_approx(bounds.size.x, 2.0 * (0.58 + 0.98)):
		return "capsule width should be 2*(half_length+half_width), got %f" % bounds.size.x
	if not is_equal_approx(bounds.size.y, 2.0 * 0.98):
		return "capsule height should be 2*half_width, got %f" % bounds.size.y
	if not bounds.get_center().is_equal_approx(Vector2.ZERO):
		return "capsule should stay centred, got %s" % bounds.get_center()
	var offset := UnitLayer.capsule_outline(Vector2(10.0, 5.0), 0.58, 0.98, 6)
	for index in offset.size():
		if not offset[index].is_equal_approx(outline[index] + Vector2(10.0, 5.0)):
			return "capsule should translate with its centre"
	if UnitLayer.capsule_outline(Vector2.ZERO, -1.0, -2.0, 2).is_empty():
		return "negative extents should clamp, not vanish"
	return ""
