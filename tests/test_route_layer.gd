extends RefCounted
## RouteLayer tests: dash walking, polyline length, culling and animation state.
## The layer is a Node2D, so each test frees it but never adds it to the tree.

const EPSILON := 0.001


func test_polyline_length() -> String:
	var line := PackedVector2Array([Vector2.ZERO, Vector2(30.0, 40.0)])
	if not is_equal_approx(RouteLayer.polyline_length(line), 50.0):
		return "a 3-4-5 polyline should be 50 m, got %f" % RouteLayer.polyline_length(line)
	var bent := PackedVector2Array([Vector2.ZERO, Vector2(10.0, 0.0), Vector2(10.0, 10.0)])
	if not is_equal_approx(RouteLayer.polyline_length(bent), 20.0):
		return "a bent polyline should sum both segments"
	if not is_equal_approx(RouteLayer.polyline_length(PackedVector2Array()), 0.0):
		return "an empty polyline has zero length"
	return ""


func test_dash_segments_cover_half_the_line() -> String:
	var line := PackedVector2Array([Vector2.ZERO, Vector2(100.0, 0.0)])
	var segments := RouteLayer.dash_segments(line, 10.0, 10.0, 0.0)
	if segments.size() != 5:
		return "expected 5 dashes over 100 m with 10/10, got %d" % segments.size()
	var total := 0.0
	for segment in segments:
		total += RouteLayer.polyline_length(segment)
		if segment[0].y != 0.0:
			return "dashes should lie on the source line"
	if not is_equal_approx(total, 50.0):
		return "dashes should cover half the line, got %f" % total
	var first := segments[0]
	if not first[0].is_equal_approx(Vector2.ZERO):
		return "the first dash should start at the line start, got %s" % first[0]
	return ""


func test_dash_offset_shifts_pattern() -> String:
	var line := PackedVector2Array([Vector2.ZERO, Vector2(100.0, 0.0)])
	var shifted := RouteLayer.dash_segments(line, 10.0, 10.0, 5.0)
	if shifted.is_empty():
		return "an offset dash pattern should still produce segments"
	var first := shifted[0]
	var expected_start := Vector2(5.0, 0.0)
	if not first[0].is_equal_approx(expected_start):
		return "offset 5 should begin the visible dash at %s, got %s" % [expected_start, first[0]]
	var total := 0.0
	for segment in shifted:
		total += RouteLayer.polyline_length(segment)
	if absf(total - 50.0) > 0.5:
		return "offset dashes should still cover about half the line, got %f" % total
	return ""


func test_dash_segments_degenerate_inputs() -> String:
	var line := PackedVector2Array([Vector2.ZERO, Vector2(100.0, 0.0)])
	if not RouteLayer.dash_segments(PackedVector2Array([Vector2.ZERO]), 10.0, 10.0).is_empty():
		return "a single point has nothing to dash"
	if not RouteLayer.dash_segments(line, 0.0, 10.0).is_empty():
		return "a zero dash length should produce nothing"
	if not RouteLayer.dash_segments(line, 10.0, -1.0).is_empty():
		return "a negative gap should produce nothing"
	var repeated := PackedVector2Array([Vector2(5.0, 5.0), Vector2(5.0, 5.0), Vector2(5.0, 5.0)])
	if not RouteLayer.dash_segments(repeated, 10.0, 10.0).is_empty():
		return "repeated points have no length to dash"
	return ""


func test_visible_routes_filters_by_bounds() -> String:
	var rows: Array[Dictionary] = [
		{"points": PackedVector2Array([Vector2(10.0, 10.0), Vector2(40.0, 40.0)])},
		{"points": PackedVector2Array([Vector2(900.0, 900.0), Vector2(950.0, 950.0)])},
		{"points": PackedVector2Array()},
	]
	var visible := RouteLayer.visible_routes(rows, Rect2(0.0, 0.0, 100.0, 100.0))
	if visible.size() != 1:
		return "expected only the in-view route, got %d" % visible.size()
	if not RouteLayer.visible_routes(rows, Rect2(0.0, 0.0, 0.0, 100.0)).is_empty():
		return "a zero-width view should cull every route"
	return ""


func test_state_and_animation() -> String:
	var layer := RouteLayer.new()
	if not layer.routes().is_empty():
		layer.free()
		return "routes should start empty"
	var rows: Array[Dictionary] = [
		{"points": PackedVector2Array([Vector2.ZERO, Vector2(50.0, 0.0)]), "color": Color.BLUE},
	]
	layer.set_routes(rows)
	if layer.routes().size() != 1:
		layer.free()
		return "set_routes should keep the row"
	layer.set_zoom_level(0.5)
	if not is_equal_approx(layer.zoom_level(), 0.5):
		layer.free()
		return "zoom should be stored"
	var view := Rect2(0.0, 0.0, 100.0, 100.0)
	layer.set_view_rect(view)
	if layer.view_rect() != view:
		layer.free()
		return "view rect should be stored"
	layer.advance(1.0)
	if layer.dash_offset() <= 0.0:
		layer.free()
		return "advance should move the dash offset"
	for index in 200:
		layer.advance(0.37)
		var period := RouteLayer.DASH_SCREEN + RouteLayer.GAP_SCREEN
		if layer.dash_offset() < 0.0 or layer.dash_offset() >= period:
			layer.free()
			return "dash offset should wrap into one period after %d steps: %f" % [index, layer.dash_offset()]
	var before := layer.dash_offset()
	layer.advance(-1.0)
	if not is_equal_approx(layer.dash_offset(), before):
		layer.free()
		return "negative deltas should be ignored"
	layer.free()
	return ""
