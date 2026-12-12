class_name RouteLayer
extends Node2D
## Animated dispatch routes drawn between responding units and their call.
##
## Lives in world space (metres, y down) under a [MapCamera], above the city
## and traffic layers but below incident/unit markers. The integration code
## feeds it route rows, the camera's visible rectangle, the zoom level and a
## real-time delta for the marching-dash animation.
##
## Rows are plain dictionaries:
## [code]{points: PackedVector2Array, color: Color, active: bool}[/code].
## Widths are converted from screen pixels so a route stays a thin readable
## line at every zoom level, and the dash walk is a pure static helper that can
## be unit tested without a scene tree.

const ROUTE_WIDTH_SCREEN := 2.6
const CASING_WIDTH_SCREEN := 5.4
const DASH_SCREEN := 13.0
const GAP_SCREEN := 9.0
const ARROW_SIZE_SCREEN := 8.0
const DESTINATION_RADIUS_SCREEN := 9.0

const CASING_COLOR := Color(0.015, 0.025, 0.045, 0.72)
const DEFAULT_COLOR := Color(0.42, 0.72, 1.0, 0.92)
const ACTIVE_COLOR := Color(1.0, 0.84, 0.35, 0.96)
## Dash animation speed in screen pixels per second.
const DASH_SPEED := 26.0
## Guards against pathological paths: only this many points per route are walked.
const MAX_POINTS := 256

var _routes: Array[Dictionary] = []
var _zoom := 1.0
var _view_rect := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)
var _dash_offset := 0.0


## Replaces the displayed routes. Dictionaries are kept by reference.
func set_routes(rows: Array[Dictionary]) -> void:
	_routes.assign(rows)
	_request_redraw()


func routes() -> Array[Dictionary]:
	return _routes


func set_zoom_level(zoom: float) -> void:
	var clamped := maxf(zoom, 0.0001)
	if is_equal_approx(clamped, _zoom):
		return
	_zoom = clamped
	_request_redraw()


func zoom_level() -> float:
	return _zoom


func set_view_rect(rect: Rect2) -> void:
	if _view_rect == rect:
		return
	_view_rect = rect
	_request_redraw()


func view_rect() -> Rect2:
	return _view_rect


## Advances the marching-dash phase by [param delta_seconds] of real time.
func advance(delta_seconds: float) -> void:
	if delta_seconds <= 0.0:
		return
	_dash_offset = fposmod(_dash_offset + delta_seconds * DASH_SPEED, DASH_SCREEN + GAP_SCREEN)
	_request_redraw()


func dash_offset() -> float:
	return _dash_offset


## Total length of a polyline in metres.
static func polyline_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for index in range(points.size() - 1):
		total += points[index].distance_to(points[index + 1])
	return total


## Splits a polyline into dash sub-polylines. [param dash] and [param gap] are
## in the same units as the points; [param offset] shifts the pattern so dashes
## can march along the line. Degenerate input returns an empty array.
static func dash_segments(points: PackedVector2Array, dash: float, gap: float, offset: float = 0.0) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	if points.size() < 2 or dash <= 0.0 or gap < 0.0:
		return result
	var period := dash + gap
	var travel := -fposmod(offset, period)
	var current := PackedVector2Array()
	for index in range(points.size() - 1):
		var a := points[index]
		var b := points[index + 1]
		var segment := a.distance_to(b)
		if segment <= 0.000001:
			continue
		var direction := (b - a) / segment
		var consumed := 0.0
		while consumed < segment - 0.000001:
			var phase := fposmod(travel, period)
			var in_dash := phase < dash
			var remaining := (dash - phase) if in_dash else (period - phase)
			var step := minf(remaining, segment - consumed)
			if step <= 0.000001:
				break
			var start := a + direction * consumed
			var finish := a + direction * (consumed + step)
			if in_dash:
				if current.is_empty():
					current.append(start)
				current.append(finish)
			elif not current.is_empty():
				result.append(current)
				current = PackedVector2Array()
			consumed += step
			travel += step
	if not current.is_empty():
		result.append(current)
	return result


## Routes whose polyline bounds intersect [param view].
static func visible_routes(rows: Array[Dictionary], view: Rect2) -> Array[Dictionary]:
	var visible: Array[Dictionary] = []
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return visible
	for row in rows:
		var points: PackedVector2Array = row.get("points", PackedVector2Array())
		if points.is_empty():
			continue
		var bounds := Rect2(points[0], Vector2.ZERO)
		for point in points:
			bounds = bounds.expand(point)
		if view.intersects(bounds):
			visible.append(row)
	return visible


func _draw() -> void:
	if _routes.is_empty():
		return
	var dash := DASH_SCREEN / _zoom
	var gap := GAP_SCREEN / _zoom
	var width := maxf(ROUTE_WIDTH_SCREEN / _zoom, 0.05)
	var casing := maxf(CASING_WIDTH_SCREEN / _zoom, width)
	for row in visible_routes(_routes, _view_rect):
		var points: PackedVector2Array = row.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var color: Color = row.get("color", DEFAULT_COLOR)
		if bool(row.get("active", false)):
			color = ACTIVE_COLOR
		draw_polyline(points, CASING_COLOR, casing, true)
		draw_polyline(points, Color(color, 0.20), width * 3.2, true)
		draw_polyline(points, color.lightened(0.55), width, true)
		_draw_destination(points, color)


## Arrowhead and target ring at the end of a route.
func _draw_destination(points: PackedVector2Array, color: Color) -> void:
	var end := points[points.size() - 1]
	var previous := points[points.size() - 2]
	for index in range(points.size() - 2, -1, -1):
		if points[index].distance_to(end) > 0.0001:
			previous = points[index]
			break
	var direction := (end - previous).normalized() if end.distance_to(previous) > 0.0001 else Vector2.RIGHT
	var side := Vector2(-direction.y, direction.x)
	var size := ARROW_SIZE_SCREEN / _zoom
	var arrow := PackedVector2Array([
		end,
		end - direction * size + side * size * 0.55,
		end - direction * size - side * size * 0.55,
	])
	draw_colored_polygon(arrow, color)
	var width := maxf(ROUTE_WIDTH_SCREEN / _zoom, 0.05)
	draw_arc(end, DESTINATION_RADIUS_SCREEN / _zoom, 0.0, TAU, 20, Color(color, 0.45), maxf(width * 0.8, 0.4), true)


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()
