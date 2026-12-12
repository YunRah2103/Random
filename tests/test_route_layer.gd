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


## The travelled/remaining split is exact: lengths add up and both halves meet.
func test_split_at_ratio() -> String:
	var line := PackedVector2Array([Vector2.ZERO, Vector2(100.0, 0.0)])
	var half := RouteLayer.split_at_ratio(line, 0.5)
	var travelled: PackedVector2Array = half["travelled"]
	var remaining: PackedVector2Array = half["remaining"]
	if not is_equal_approx(RouteLayer.polyline_length(travelled), 50.0):
		return "travelled half should be 50 m, got %f" % RouteLayer.polyline_length(travelled)
	if not is_equal_approx(RouteLayer.polyline_length(remaining), 50.0):
		return "remaining half should be 50 m, got %f" % RouteLayer.polyline_length(remaining)
	if not travelled[travelled.size() - 1].is_equal_approx(remaining[0]):
		return "both halves should share the split point"
	var start := RouteLayer.split_at_ratio(line, 0.0)
	if not (start["travelled"] as PackedVector2Array).size() <= 1:
		return "a zero ratio should have no travelled segment to draw"
	if (start["remaining"] as PackedVector2Array).size() != 2:
		return "a zero ratio should keep the whole line remaining"
	var finish := RouteLayer.split_at_ratio(line, 1.0)
	if RouteLayer.polyline_length(finish["travelled"]) < 99.999:
		return "ratio 1 should travel the whole line"
	var bent := PackedVector2Array([Vector2.ZERO, Vector2(30.0, 0.0), Vector2(30.0, 40.0)])
	var split := RouteLayer.split_at_ratio(bent, 0.5)
	if absf(RouteLayer.polyline_length(split["travelled"]) - 35.0) > 0.001:
		return "35 m into a 70 m bent path should split at the corner, got %f" % RouteLayer.polyline_length(split["travelled"])
	if not RouteLayer.split_at_ratio(PackedVector2Array(), 0.5)["remaining"].is_empty():
		return "an empty polyline has nothing to split"
	return ""


## Chevrons are evenly spaced, on the line and point downstream.
func test_chevron_positions() -> String:
	var line := PackedVector2Array([Vector2.ZERO, Vector2(100.0, 0.0)])
	var marks := RouteLayer.chevron_positions(line, 25.0, 0.0)
	if marks.size() != 5:
		return "expected marks at 0,25,50,75,100, got %d" % marks.size()
	for index in marks.size():
		var position: Vector2 = marks[index]["position"]
		if not is_equal_approx(position.x, float(index) * 25.0):
			return "mark %d should sit at x=%d, got %s" % [index, index * 25, position]
		if (marks[index]["direction"] as Vector2).normalized() != Vector2.RIGHT:
			return "marks should point down the line"
	var shifted := RouteLayer.chevron_positions(line, 25.0, 10.0)
	if shifted.is_empty() or not is_equal_approx((shifted[0]["position"] as Vector2).x, 10.0):
		return "an offset should shift the first mark to x=10"
	if not RouteLayer.chevron_positions(line, 0.0).is_empty():
		return "zero spacing should produce no marks"
	if not RouteLayer.chevron_positions(PackedVector2Array([Vector2.ONE]), 10.0).is_empty():
		return "a single point has no direction"
	return ""


func test_format_eta() -> String:
	if not RouteLayer.format_eta(-1.0).is_empty():
		return "unknown ETAs should be empty"
	if RouteLayer.format_eta(0.4) != "<1m":
		return "under a minute should read <1m"
	if RouteLayer.format_eta(8.4) != "~8m":
		return "minutes should round to ~Nm"
	if RouteLayer.format_eta(65.0) != "~1h05m":
		return "past an hour should read ~HhMMm, got '%s'" % RouteLayer.format_eta(65.0)
	if not RouteLayer.format_eta(NAN).is_empty():
		return "non-finite ETAs should be empty"
	return ""
