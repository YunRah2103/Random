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
## Direction chevrons along the remaining route, in screen pixels.
const CHEVRON_SPACING_SCREEN := 62.0
const CHEVRON_SIZE_SCREEN := 4.5
const LABEL_SCREEN_FONT_SIZE := 11.0

const CASING_COLOR := Color(0.015, 0.025, 0.045, 0.72)
const DEFAULT_COLOR := Color(0.42, 0.72, 1.0, 0.92)
const ACTIVE_COLOR := Color(1.0, 0.84, 0.35, 0.96)
const TRAVELLED_COLOR := Color(0.62, 0.68, 0.78, 0.30)
const HOSPITAL_COLOR := Color(0.35, 0.86, 0.78)
const LABEL_COLOR := Color(0.92, 0.95, 1.0, 0.96)
const LABEL_PLATE_COLOR := Color(0.024, 0.035, 0.055, 0.84)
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


## Splits a polyline at [param ratio] (0..1) of its length into the travelled
## part and the remaining part. Both halves share the exact split point, so a
## route drawn as "dim behind, bright ahead" has no gap. Degenerate input returns
## the original points as the remaining half.
static func split_at_ratio(points: PackedVector2Array, ratio: float) -> Dictionary:
	var travelled := PackedVector2Array()
	var remaining := PackedVector2Array()
	if points.size() < 2:
		return {"travelled": travelled, "remaining": points}
	var total := polyline_length(points)
	var clamped := clampf(ratio, 0.0, 1.0)
	if total <= 0.0:
		return {"travelled": travelled, "remaining": points}
	var target := total * clamped
	var walked := 0.0
	travelled.append(points[0])
	for index in range(points.size() - 1):
		var a := points[index]
		var b := points[index + 1]
		var segment := a.distance_to(b)
		if segment <= 0.000001:
			continue
		if walked + segment < target:
			travelled.append(b)
			walked += segment
			continue
		if walked >= target:
			if remaining.is_empty():
				remaining.append(a)
			remaining.append(b)
			continue
		var local := (target - walked) / segment
		var split := a.lerp(b, local)
		travelled.append(split)
		remaining.append(split)
		remaining.append(b)
		walked += segment
	if remaining.is_empty():
		remaining.append(points[points.size() - 1])
	return {"travelled": travelled, "remaining": remaining}


## Positions and directions of direction chevrons spaced [param spacing] metres
## apart along a polyline, shifted by [param offset]. Used to show which way a
## dispatch route runs without a moving arrow.
static func chevron_positions(points: PackedVector2Array, spacing: float, offset: float = 0.0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if points.size() < 2 or spacing <= 0.0:
		return result
	var total := polyline_length(points)
	if total <= 0.0:
		return result
	var next_mark := fposmod(offset, spacing)
	var walked := 0.0
	for index in range(points.size() - 1):
		var a := points[index]
		var b := points[index + 1]
		var segment := a.distance_to(b)
		if segment <= 0.000001:
			continue
		var direction := (b - a) / segment
		while next_mark <= walked + segment and next_mark <= total:
			var local := (next_mark - walked) / segment
			result.append({"position": a.lerp(b, local), "direction": direction})
			next_mark += spacing
		walked += segment
	return result


## Compact ETA text for a route label: "" when unknown, "<1m" under a minute,
## "~8m" under an hour and "~1h05m" above.
static func format_eta(minutes: float) -> String:
	if not is_finite(minutes) or minutes < 0.0:
		return ""
	if minutes < 1.0:
		return "<1m"
	if minutes < 60.0:
		return "~%dm" % roundi(minutes)
	var hours := floori(minutes / 60.0)
	var rest := roundi(minutes) - hours * 60
	return "~%dh%02dm" % [hours, rest]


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
	var dash_offset := _dash_offset / _zoom
	for row in visible_routes(_routes, _view_rect):
		var points: PackedVector2Array = row.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var state := str(row.get("state", "")).strip_edges().to_lower()
		var color: Color = row.get("color", DEFAULT_COLOR)
		if bool(row.get("active", false)):
			color = ACTIVE_COLOR
		elif state == "transporting":
			color = HOSPITAL_COLOR
		var split := split_at_ratio(points, float(row.get("progress", 0.0)))
		var travelled: PackedVector2Array = split["travelled"]
		var remaining: PackedVector2Array = split["remaining"]
		# The part already driven stays as a quiet trace so the dispatcher can
		# read where the unit came from without competing with the live route.
		if travelled.size() >= 2:
			draw_polyline(travelled, TRAVELLED_COLOR, maxf(width * 0.7, 0.05), true)
		if remaining.size() >= 2:
			draw_polyline(remaining, CASING_COLOR, casing, true)
			draw_polyline(remaining, Color(color, 0.16), width * 3.4, true)
			for segment in dash_segments(remaining, dash, gap, dash_offset):
				if segment.size() >= 2:
					draw_polyline(segment, color.lightened(0.45), width, true)
			var chevron_size := CHEVRON_SIZE_SCREEN / _zoom
			for chevron in chevron_positions(remaining, CHEVRON_SPACING_SCREEN / _zoom, dash_offset):
				_draw_chevron(chevron["position"] as Vector2, chevron["direction"] as Vector2, chevron_size, Color(color, 0.85))
		_draw_destination(points, color, state == "transporting", str(row.get("label", "")))


## Small open arrowhead showing the direction of travel along a route.
func _draw_chevron(position: Vector2, direction: Vector2, size: float, color: Color) -> void:
	var side := Vector2(-direction.y, direction.x)
	var tip := position + direction * size
	var back := position - direction * size
	draw_polyline(
		PackedVector2Array([back + side * size, tip, back - side * size]),
		color,
		maxf(1.2 / _zoom, 0.2),
		true
	)


## Arrowhead and target ring at the end of a route. A hospital-bound route
## (transporting a casualty) draws a medical cross instead of an arrowhead, and
## an ETA label sits beside the destination when one is supplied.
func _draw_destination(points: PackedVector2Array, color: Color, hospital: bool = false, label: String = "") -> void:
	var end := points[points.size() - 1]
	var previous := points[points.size() - 2]
	for index in range(points.size() - 2, -1, -1):
		if points[index].distance_to(end) > 0.0001:
			previous = points[index]
			break
	var direction := (end - previous).normalized() if end.distance_to(previous) > 0.0001 else Vector2.RIGHT
	var side := Vector2(-direction.y, direction.x)
	var size := ARROW_SIZE_SCREEN / _zoom
	var width := maxf(ROUTE_WIDTH_SCREEN / _zoom, 0.05)
	if hospital:
		var arm := size * 0.72
		var thickness := maxf(width * 0.9, 0.3)
		draw_rect(Rect2(end + Vector2(-arm, -thickness * 0.5), Vector2(arm * 2.0, thickness)), HOSPITAL_COLOR)
		draw_rect(Rect2(end + Vector2(-thickness * 0.5, -arm), Vector2(thickness, arm * 2.0)), HOSPITAL_COLOR)
	else:
		var arrow := PackedVector2Array([
			end,
			end - direction * size + side * size * 0.55,
			end - direction * size - side * size * 0.55,
		])
		draw_colored_polygon(arrow, color)
	draw_arc(end, DESTINATION_RADIUS_SCREEN / _zoom, 0.0, TAU, 20, Color(color, 0.45), maxf(width * 0.8, 0.4), true)
	if not label.is_empty():
		_draw_destination_label(end + Vector2(size * 1.2, -size * 0.6), label, color)


## Small dark plate with the ETA so a route reads "8m" at a glance without
## opening the dispatch panel.
func _draw_destination_label(position: Vector2, text: String, color: Color) -> void:
	var font := ThemeDB.fallback_font
	if font == null:
		return
	var font_size := int(maxf(LABEL_SCREEN_FONT_SIZE / _zoom, 3.0))
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
	var pad := maxf(font_size * 0.22, 0.5)
	var rect := Rect2(position, text_size + Vector2(pad * 2.0, pad * 1.2))
	draw_rect(rect, LABEL_PLATE_COLOR)
	draw_rect(Rect2(rect.position, Vector2(maxf(1.4 / _zoom, 0.35), rect.size.y)), Color(color, 0.9))
	draw_string(
		font,
		position + Vector2(pad, font_size + pad * 0.15),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		font_size,
		LABEL_COLOR
	)


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()
