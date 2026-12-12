extends RefCounted
## StationLayer tests: service colours/glyphs, marker sizing, hospital capacity
## ring, culling and row state. The layer is a Node2D, so each test frees it but
## never adds it to the scene tree.

const EPSILON := 0.0001


func test_service_colors_and_glyphs_are_distinct() -> String:
	var police := StationLayer.service_color("police")
	var fire := StationLayer.service_color("fire")
	var ambulance := StationLayer.service_color("ambulance")
	if police == fire or fire == ambulance or police == ambulance:
		return "the three services should have distinct colours"
	if not StationLayer.service_color("  POLICE ").is_equal_approx(police):
		return "service lookup should trim and ignore case"
	if not StationLayer.service_color("coast_guard").is_equal_approx(StationLayer.DEFAULT_SERVICE_COLOR):
		return "unknown services should use the default colour"
	if StationLayer.service_glyph("police") != "P":
		return "police should use the P glyph"
	if StationLayer.service_glyph("fire") != "F":
		return "fire should use the F glyph"
	if StationLayer.service_glyph("ambulance") != "A":
		return "ambulance should use the A glyph"
	if StationLayer.service_glyph("coast_guard") != StationLayer.DEFAULT_SERVICE_GLYPH:
		return "unknown services should use the fallback glyph"
	if StationLayer.service_glyph(" FIRE ") != "F":
		return "glyph lookup should trim and ignore case"
	return ""


func test_marker_radius_scales_and_clamps() -> String:
	var mid := StationLayer.marker_radius(0.5)
	if not is_equal_approx(mid, StationLayer.MARKER_SCREEN_RADIUS / 0.5):
		return "marker radius should be screen radius / zoom, got %f" % mid
	if StationLayer.marker_radius(0.00001) != StationLayer.MAX_MARKER_RADIUS:
		return "tiny zoom should clamp to max radius"
	if StationLayer.marker_radius(100.0) != StationLayer.MIN_MARKER_RADIUS:
		return "huge zoom should clamp to min radius"
	if StationLayer.marker_radius(0.0) != StationLayer.MAX_MARKER_RADIUS:
		return "zero zoom should be treated as tiny"
	return ""


func test_label_font_size_stays_readable() -> String:
	var normal := StationLayer.label_font_size(0.5)
	if not is_equal_approx(normal, StationLayer.LABEL_SCREEN_FONT_SIZE / 0.5):
		return "font should scale inversely with zoom, got %f" % normal
	if StationLayer.label_font_size(0.0001) > StationLayer.MAX_LABEL_FONT_SIZE:
		return "font should clamp at max"
	if StationLayer.label_font_size(1000.0) < StationLayer.MIN_LABEL_FONT_SIZE:
		return "font should clamp at min"
	return ""


func test_capacity_ratio_and_colors() -> String:
	if not is_equal_approx(StationLayer.capacity_ratio(3, 12), 0.25):
		return "three of twelve beds should be 0.25"
	if StationLayer.capacity_ratio(-2, 12) != 0.0:
		return "negative patients should clamp to 0"
	if StationLayer.capacity_ratio(15, 12) != 1.0:
		return "over capacity should clamp to 1"
	if StationLayer.capacity_ratio(1, 0) != 1.0:
		return "a hospital without capacity reads as full"
	if StationLayer.capacity_color(0.1) != StationLayer.CAPACITY_LOW_COLOR:
		return "a free hospital should use the low-usage colour"
	if StationLayer.capacity_color(0.8) != StationLayer.CAPACITY_MID_COLOR:
		return "a nearly full hospital should use the warning colour"
	if StationLayer.capacity_color(1.0) != StationLayer.CAPACITY_FULL_COLOR:
		return "a full hospital should use the danger colour"
	if StationLayer.capacity_color(2.0) != StationLayer.CAPACITY_FULL_COLOR:
		return "out-of-range ratios should clamp"
	return ""


func test_visible_rows_filters_by_view_rect() -> String:
	var rows: Array[Dictionary] = [
		{"kind": "station", "id": 0, "position": Vector2(100, 100)},
		{"kind": "hospital", "id": 0, "position": Vector2(900, 900)},
		{"kind": "station", "id": 1, "position": "not-a-vector"},
	]
	var visible := StationLayer.visible_rows(rows, Rect2(0, 0, 500, 500))
	if visible.size() != 1 or int(visible[0]["id"]) != 0:
		return "expected only the in-view row, got %s" % str(visible)
	var all := StationLayer.visible_rows(rows, Rect2(0, 0, 1000, 1000))
	if all.size() != 2:
		return "malformed positions should be skipped, got %d" % all.size()
	if not StationLayer.visible_rows(rows, Rect2(0, 0, 0, 500)).is_empty():
		return "a zero-width view should cull everything"
	return ""


func test_state_setters() -> String:
	var layer := StationLayer.new()
	if not layer.rows().is_empty():
		layer.free()
		return "rows should start empty"
	var rows: Array[Dictionary] = [{"kind": "station", "id": 3, "position": Vector2(10, 10)}]
	layer.set_rows(rows)
	if layer.rows().size() != 1:
		layer.free()
		return "set_rows should keep the rows"
	layer.set_zoom_level(0.4)
	if not is_equal_approx(layer.zoom_level(), 0.4):
		layer.free()
		return "zoom should be stored"
	layer.set_zoom_level(-2.0)
	if layer.zoom_level() <= 0.0:
		layer.free()
		return "zoom should clamp to a positive value"
	var view := Rect2(0, 0, 100, 100)
	layer.set_view_rect(view)
	if layer.view_rect() != view:
		layer.free()
		return "view rect should be stored"
	if layer.visible_row_count() != 1:
		layer.free()
		return "the in-view row should be counted"
	layer.free()
	return ""
