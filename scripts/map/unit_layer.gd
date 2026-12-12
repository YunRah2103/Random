class_name UnitLayer
extends Node2D
## Animated emergency-unit markers drawn on top of the city map.
##
## The layer lives in world space (metres, y down) under a [MapCamera], so the
## integration code feeds it the camera's visible rectangle and zoom level, the
## simulation's unit rows and a real-time delta every frame. Marker sizes are
## converted from a target pixel radius into world units, so they stay readable
## at every zoom level.
##
## Rows are plain dictionaries: [code]{id, position, service, state, name}[/code]
## plus an optional [code]heading[/code] in radians. Unknown keys are ignored, so
## [method Unit.to_dict] output can be passed straight through.

const SERVICE_COLORS: Dictionary = {
	"police": Color(77.0 / 255.0, 163.0 / 255.0, 255.0 / 255.0),
	"fire": Color(255.0 / 255.0, 107.0 / 255.0, 74.0 / 255.0),
	"ambulance": Color(61.0 / 255.0, 220.0 / 255.0, 151.0 / 255.0),
}
const DEFAULT_SERVICE_COLOR := Color(0.78, 0.82, 0.90)

const STATE_EN_ROUTE := "en_route"
const STATE_ON_SCENE := "on_scene"

## Target marker radius on screen (pixels), converted to world units per zoom.
const MARKER_SCREEN_RADIUS := 15.0
const MIN_MARKER_RADIUS := 2.0
const MAX_MARKER_RADIUS := 256.0
## Labels only appear once the map is zoomed in enough to keep them legible.
const LABEL_MIN_ZOOM := 0.25
const LABEL_SCREEN_FONT_SIZE := 12.0
const MIN_LABEL_FONT_SIZE := 3.0
const MAX_LABEL_FONT_SIZE := 48.0

## Siren phase advances this many radians per real second (about one flash per second).
const SIREN_SPEED := 6.0
const SIREN_MIN_ALPHA := 0.2
const SIREN_MAX_ALPHA := 1.0

const BODY_COLOR := Color(0.095, 0.115, 0.165, 0.96)
const OUTLINE_WIDTH_RATIO := 0.16
const HALO_SEGMENTS := 28
const SELECTED_COLOR := Color(1.0, 0.84, 0.35)
const LABEL_COLOR := Color(0.82, 0.87, 0.95, 0.92)
const LABEL_SHADOW_COLOR := Color(0.01, 0.015, 0.03, 0.80)
const SHADOW_COLOR := Color(0.0, 0.0, 0.0, 0.38)
const VEHICLE_OUTLINE_COLOR := Color(0.015, 0.022, 0.035, 0.92)

## Vehicle silhouettes in marker-radius units, +X forward. They are rotated by
## the unit heading at draw time, so the same shape works at every zoom.
const POLICE_BODY: Array[Vector2] = [
	Vector2(-1.10, -0.46), Vector2(-0.55, -0.62), Vector2(0.60, -0.62),
	Vector2(1.05, -0.34), Vector2(1.15, 0.0), Vector2(1.05, 0.34),
	Vector2(0.60, 0.62), Vector2(-0.55, 0.62), Vector2(-1.10, 0.46),
]
const POLICE_CABIN: Array[Vector2] = [
	Vector2(-0.46, -0.42), Vector2(0.34, -0.42), Vector2(0.56, 0.0),
	Vector2(0.34, 0.42), Vector2(-0.46, 0.42), Vector2(-0.64, 0.0),
]
const FIRE_BODY: Array[Vector2] = [
	Vector2(-1.35, -0.55), Vector2(1.00, -0.55), Vector2(1.25, -0.30),
	Vector2(1.25, 0.30), Vector2(1.00, 0.55), Vector2(-1.35, 0.55),
]
const FIRE_CABIN: Array[Vector2] = [
	Vector2(0.62, -0.50), Vector2(1.12, -0.28), Vector2(1.12, 0.28),
	Vector2(0.62, 0.50),
]
const AMBULANCE_BODY: Array[Vector2] = [
	Vector2(-1.15, -0.50), Vector2(0.80, -0.50), Vector2(1.15, -0.26),
	Vector2(1.15, 0.26), Vector2(0.80, 0.50), Vector2(-1.15, 0.50),
]
const AMBULANCE_CABIN: Array[Vector2] = [
	Vector2(0.52, -0.44), Vector2(1.02, -0.22), Vector2(1.02, 0.22),
	Vector2(0.52, 0.44),
]

const POLICE_BODY_COLOR := Color(0.10, 0.20, 0.36)
const POLICE_CABIN_COLOR := Color(0.16, 0.28, 0.46)
const FIRE_BODY_COLOR := Color(0.62, 0.14, 0.10)
const FIRE_CABIN_COLOR := Color(0.74, 0.20, 0.13)
const AMBULANCE_BODY_COLOR := Color(0.80, 0.86, 0.84)
const AMBULANCE_CABIN_COLOR := Color(0.90, 0.94, 0.92)
const LADDER_COLOR := Color(0.88, 0.88, 0.82)
const WINDOW_COLOR := Color(0.055, 0.075, 0.11, 0.92)

var _units: Array[Dictionary] = []
var _selected_id := -1
var _zoom := 1.0
var _siren_phase := 0.0
var _animation_time := 0.0
var _view_rect := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)


## Replaces the displayed rows. Dictionaries are kept by reference, so feeding
## simulation output every frame does not duplicate the unit data.
func set_units(rows: Array[Dictionary]) -> void:
	_units.assign(rows)
	_request_redraw()


func units() -> Array[Dictionary]:
	return _units


## Highlights one unit (pass -1 to clear). The id is matched per row.
func set_selected(id: int) -> void:
	if _selected_id == id:
		return
	_selected_id = id
	_request_redraw()


func selected_id() -> int:
	return _selected_id


## Updates the camera zoom used for marker sizing and label visibility.
func set_zoom_level(zoom: float) -> void:
	var clamped := maxf(zoom, 0.0001)
	if is_equal_approx(clamped, _zoom):
		return
	_zoom = clamped
	_request_redraw()


func zoom_level() -> float:
	return _zoom


## Updates the world-space culling rectangle, normally
## [code]MapCamera.visible_world_rect()[/code].
func set_view_rect(rect: Rect2) -> void:
	if _view_rect == rect:
		return
	_view_rect = rect
	_request_redraw()


func view_rect() -> Rect2:
	return _view_rect


## Advances the siren flash and animation clock. The phase wraps to 0..TAU so it
## never grows without bound.
func advance(delta_seconds: float) -> void:
	if delta_seconds <= 0.0:
		return
	_animation_time += delta_seconds
	_siren_phase = fposmod(_siren_phase + delta_seconds * SIREN_SPEED, TAU)
	_request_redraw()


func siren_phase() -> float:
	return _siren_phase


func animation_time() -> float:
	return _animation_time


## Marker colour per service; unknown services use a neutral fallback.
static func service_color(service: String) -> Color:
	var color: Color = SERVICE_COLORS.get(service.strip_edges().to_lower(), DEFAULT_SERVICE_COLOR)
	return color


## Marker radius in world metres for a zoom level, clamped so markers stay
## visible when zoomed far out and do not swallow the map when zoomed in.
static func marker_radius(zoom: float) -> float:
	var safe_zoom := maxf(zoom, 0.0001)
	return clampf(MARKER_SCREEN_RADIUS / safe_zoom, MIN_MARKER_RADIUS, MAX_MARKER_RADIUS)


## Halo alpha for a siren phase in radians: smooth bright/dim alternation.
static func siren_alpha(phase: float) -> float:
	var wave := (sin(phase) + 1.0) * 0.5
	return SIREN_MIN_ALPHA + (SIREN_MAX_ALPHA - SIREN_MIN_ALPHA) * wave * wave


## Two points along +X marking the heading tick, scaled from the marker radius.
static func heading_tick(radius: float) -> PackedVector2Array:
	var safe_radius := maxf(radius, 0.0)
	return PackedVector2Array([
		Vector2(safe_radius * 0.85, 0.0),
		Vector2(safe_radius * 1.45, 0.0),
	])


## Longest local extent of a service silhouette in marker-radius units. Fire
## trucks are the longest, police cars the shortest, so the shapes read apart
## even at phone zoom.
static func vehicle_length(service: String) -> float:
	match service.strip_edges().to_lower():
		"fire":
			return 2.70
		"ambulance":
			return 2.30
		_:
			return 2.25


## Body, cabin and emergency-light colours for a service, used by the vehicle
## art and by tests that keep the three services visually distinct.
static func vehicle_palette(service: String) -> Dictionary:
	match service.strip_edges().to_lower():
		"fire":
			return {"body": FIRE_BODY_COLOR, "cabin": FIRE_CABIN_COLOR, "light": Color(1.0, 0.72, 0.25)}
		"ambulance":
			return {"body": AMBULANCE_BODY_COLOR, "cabin": AMBULANCE_CABIN_COLOR, "light": Color(0.55, 1.0, 0.78)}
		_:
			return {"body": POLICE_BODY_COLOR, "cabin": POLICE_CABIN_COLOR, "light": Color(0.30, 0.64, 1.0)}


## Rows whose marker bounds intersect [param view], in world space.
func visible_rows(view: Rect2) -> Array[Dictionary]:
	var visible: Array[Dictionary] = []
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return visible
	var margin := marker_radius(_zoom) * 2.0
	for row in _units:
		var center := _row_position(row)
		var bounds := Rect2(
			center - Vector2(margin, margin),
			Vector2(margin, margin) * 2.0
		)
		if view.intersects(bounds):
			visible.append(row)
	return visible


func _draw() -> void:
	var radius := marker_radius(_zoom)
	var tick := heading_tick(radius)
	var font := ThemeDB.fallback_font
	var show_labels := _zoom >= LABEL_MIN_ZOOM and font != null
	var font_size := clampf(LABEL_SCREEN_FONT_SIZE / _zoom, MIN_LABEL_FONT_SIZE, MAX_LABEL_FONT_SIZE)
	for row in visible_rows(_view_rect):
		_draw_unit(row, radius, tick, font, show_labels, font_size)


func _draw_unit(
	row: Dictionary,
	radius: float,
	_tick: PackedVector2Array,
	font: Font,
	show_label: bool,
	font_size: float
) -> void:
	var center := _row_position(row)
	var service := str(row.get("service", "")).strip_edges().to_lower()
	var color := service_color(service)
	var state := str(row.get("state", ""))
	var selected := int(row.get("id", -1)) == _selected_id
	var heading := _row_heading(row)
	if is_nan(heading):
		# No path direction yet: park the vehicle pointing north (map up).
		heading = -PI * 0.5

	if state == STATE_EN_ROUTE or state == STATE_ON_SCENE:
		var bright := siren_alpha(_siren_phase)
		var dim := siren_alpha(_siren_phase + PI)
		draw_circle(
			center,
			radius * (1.75 + 0.35 * bright),
			_alpha_color(color, 0.10 + 0.20 * bright)
		)
		draw_circle(
			center,
			radius * (1.25 + 0.20 * dim),
			_alpha_color(color, 0.08 + 0.16 * dim)
		)

	# Ground shadow keeps the vehicle readable on light and dark map patches.
	draw_circle(center + Vector2(radius * 0.20, radius * 0.24), radius * 0.98, SHADOW_COLOR)

	match service:
		"fire":
			_draw_fire_vehicle(center, heading, radius)
		"ambulance":
			_draw_ambulance_vehicle(center, heading, radius)
		_:
			_draw_police_vehicle(center, heading, radius)

	if selected:
		draw_arc(
			center,
			radius * 1.85,
			0.0,
			TAU,
			HALO_SEGMENTS,
			SELECTED_COLOR,
			maxf(radius * 0.12, 1.0),
			true
		)

	if show_label and font != null:
		var label := str(row.get("name", row.get("unit_name", "")))
		if not label.is_empty():
			var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
			var origin := center + Vector2(-text_size.x * 0.5, -radius * 1.8 - font_size * 0.3)
			var shadow_offset := Vector2(font_size, font_size) * 0.08
			draw_string(
				font,
				origin + shadow_offset,
				label,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1.0,
				font_size,
				LABEL_SHADOW_COLOR
			)
			draw_string(
				font,
				origin,
				label,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1.0,
				font_size,
				SELECTED_COLOR if selected else LABEL_COLOR
			)


func _draw_police_vehicle(center: Vector2, heading: float, radius: float) -> void:
	_draw_body(center, heading, radius, POLICE_BODY, POLICE_BODY_COLOR)
	_draw_body(center, heading, radius * 0.92, POLICE_CABIN, POLICE_CABIN_COLOR)
	# White door stripe and windscreen.
	_draw_local_quad(center, heading, radius, Rect2(-0.30, -0.60, 0.16, 1.20), Color(0.90, 0.93, 0.96, 0.90))
	_draw_local_quad(center, heading, radius, Rect2(0.36, -0.34, 0.16, 0.68), WINDOW_COLOR)
	_draw_lightbar(center, heading, radius, Color(1.0, 0.30, 0.36), Color(0.30, 0.64, 1.0))


func _draw_fire_vehicle(center: Vector2, heading: float, radius: float) -> void:
	_draw_body(center, heading, radius, FIRE_BODY, FIRE_BODY_COLOR)
	_draw_body(center, heading, radius * 0.9, FIRE_CABIN, FIRE_CABIN_COLOR)
	# Roof ladder running the length of the truck.
	_draw_local_quad(center, heading, radius, Rect2(-1.20, -0.20, 2.10, 0.12), LADDER_COLOR)
	_draw_local_quad(center, heading, radius, Rect2(-1.20, 0.08, 2.10, 0.12), LADDER_COLOR)
	for rung in range(6):
		var x := -1.10 + float(rung) * 0.38
		_draw_local_quad(center, heading, radius, Rect2(x, -0.20, 0.07, 0.40), LADDER_COLOR)
	_draw_local_quad(center, heading, radius, Rect2(0.70, -0.26, 0.14, 0.52), WINDOW_COLOR)
	_draw_lightbar(center, heading, radius * 0.92, Color(1.0, 0.72, 0.25), Color(1.0, 0.36, 0.20), 0.72)


func _draw_ambulance_vehicle(center: Vector2, heading: float, radius: float) -> void:
	_draw_body(center, heading, radius, AMBULANCE_BODY, AMBULANCE_BODY_COLOR)
	_draw_body(center, heading, radius * 0.9, AMBULANCE_CABIN, AMBULANCE_CABIN_COLOR)
	# Teal emergency stripe plus a medical cross on the roof.
	_draw_local_quad(center, heading, radius, Rect2(-1.05, -0.56, 1.65, 0.20), service_color("ambulance"))
	_draw_local_quad(center, heading, radius, Rect2(-1.05, 0.36, 1.65, 0.20), service_color("ambulance"))
	_draw_local_quad(center, heading, radius, Rect2(-0.44, -0.26, 0.52, 0.16), service_color("ambulance"))
	_draw_local_quad(center, heading, radius, Rect2(-0.26, -0.44, 0.16, 0.52), service_color("ambulance"))
	_draw_local_quad(center, heading, radius, Rect2(0.66, -0.22, 0.14, 0.44), WINDOW_COLOR)
	_draw_lightbar(center, heading, radius * 0.92, Color(0.55, 1.0, 0.78), Color(1.0, 1.0, 1.0), 0.72)


## Filled, outlined vehicle part from a local-space polygon.
func _draw_body(center: Vector2, heading: float, radius: float, local: Array[Vector2], fill: Color) -> void:
	var points := _local_polygon(center, heading, radius, local)
	if points.size() < 3:
		return
	draw_colored_polygon(points, fill)
	var closed := PackedVector2Array(points)
	closed.append(points[0])
	draw_polyline(closed, VEHICLE_OUTLINE_COLOR, maxf(radius * 0.10, 0.5), true)


## Alternating emergency light bar: two halves that flash out of phase.
func _draw_lightbar(
	center: Vector2,
	heading: float,
	radius: float,
	left_color: Color,
	right_color: Color,
	height: float = 1.0
) -> void:
	var bright := siren_alpha(_siren_phase)
	var dim := siren_alpha(_siren_phase + PI)
	var flip := sin(_siren_phase) >= 0.0
	var half := 0.52 * height
	var top := -half
	_draw_local_quad(
		center, heading, radius,
		Rect2(-0.02, top, 0.20, half),
		_alpha_color(left_color, bright if flip else dim)
	)
	_draw_local_quad(
		center, heading, radius,
		Rect2(-0.02, 0.0, 0.20, half),
		_alpha_color(right_color, dim if flip else bright)
	)


func _local_polygon(center: Vector2, heading: float, radius: float, local: Array[Vector2]) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point in local:
		points.append(center + point.rotated(heading) * radius)
	return points


func _draw_local_quad(center: Vector2, heading: float, radius: float, rect: Rect2, color: Color) -> void:
	var corners := [
		rect.position,
		rect.position + Vector2(rect.size.x, 0.0),
		rect.position + rect.size,
		rect.position + Vector2(0.0, rect.size.y),
	]
	var points := PackedVector2Array()
	for corner in corners:
		points.append(center + (corner as Vector2).rotated(heading) * radius)
	draw_colored_polygon(points, color)


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()


static func _alpha_color(base: Color, alpha: float) -> Color:
	return Color(base.r, base.g, base.b, clampf(alpha, 0.0, 1.0))


static func _row_position(row: Dictionary) -> Vector2:
	var raw: Variant = row.get("position", Vector2.ZERO)
	if raw is Vector2:
		return raw
	if raw is Array and raw.size() >= 2:
		return Vector2(float(raw[0]), float(raw[1]))
	return Vector2.ZERO


static func _row_heading(row: Dictionary) -> float:
	var raw: Variant = row.get("heading", NAN)
	if raw is Vector2:
		return (raw as Vector2).angle()
	if raw is float or raw is int:
		return float(raw)
	return NAN
