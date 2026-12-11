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
