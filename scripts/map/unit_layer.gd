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
const MARKER_SCREEN_RADIUS := 8.0
const MIN_MARKER_RADIUS := 2.0
const MAX_MARKER_RADIUS := 128.0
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

## Screen-space spacing used to fan overlapping vehicles apart, and the
## finger/mouse radius that counts as touching a vehicle.
const CLUSTER_SPACING_SCREEN := 14.0
const HIT_RADIUS_SCREEN_TOUCH := 28.0
const HIT_RADIUS_SCREEN_MOUSE := 16.0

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

## Status vocabulary: a colour, a short label and a pip glyph per unit state.
## Ready units glow green, moving units pulse in the police blue, on-scene
## units go amber, hospital transports teal and returning/resting units muted.
const STATE_STYLES: Dictionary = {
	"idle": {"color": Color(0.42, 0.92, 0.62), "label": "READY", "glyph": "dot", "pulse": false},
	"en_route": {"color": Color(0.35, 0.68, 1.0), "label": "EN ROUTE", "glyph": "arrow", "pulse": true},
	"on_scene": {"color": Color(1.0, 0.78, 0.30), "label": "ON SCENE", "glyph": "ring", "pulse": false},
	"transporting": {"color": Color(0.35, 0.86, 0.78), "label": "TRANSPORT", "glyph": "cross", "pulse": false},
	"returning": {"color": Color(0.62, 0.68, 0.80), "label": "RETURNING", "glyph": "home", "pulse": false},
	"resting": {"color": Color(0.48, 0.52, 0.62), "label": "RESTING", "glyph": "moon", "pulse": false},
}
const DEFAULT_STATE_STYLE := {"color": Color(0.62, 0.68, 0.80), "label": "", "glyph": "dot", "pulse": false}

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


## Status style for a unit state: colour, short label, pip glyph and whether the
## ring pulses. Unknown states fall back to a neutral style with the state name.
static func state_style(state: String) -> Dictionary:
	var key := state.strip_edges().to_lower()
	if STATE_STYLES.has(key):
		return STATE_STYLES[key]
	var fallback: Dictionary = DEFAULT_STATE_STYLE.duplicate()
	fallback["label"] = key.replace("_", " ").to_upper()
	return fallback


## Heading to draw a unit with: the row's heading in radians when it is a
## number or a direction vector, otherwise 0 (north/east-aligned art).
static func heading_for_row(row: Dictionary) -> float:
	var raw: Variant = row.get("heading", NAN)
	var angle := NAN
	if raw is Vector2:
		angle = (raw as Vector2).angle()
	elif raw is float or raw is int:
		angle = float(raw)
	if not is_finite(angle):
		return 0.0
	return angle


## Closed capsule outline around [param center]: a rectangle of half-height
## [param half_width] with semicircular caps whose centres sit [param half_length]
## either side. Used as the unit marker plate so the silhouette reads as one
## rounded badge instead of a hard tag.
static func capsule_outline(center: Vector2, half_length: float, half_width: float, arc_segments: int = 6) -> PackedVector2Array:
	var points := PackedVector2Array()
	var length := maxf(half_length, 0.0)
	var width := maxf(half_width, 0.0)
	var segments := maxi(arc_segments, 2)
	for index in range(segments + 1):
		var angle := -PI * 0.5 + PI * float(index) / float(segments)
		points.append(center + Vector2(cos(angle) * width + length, sin(angle) * width))
	for index in range(segments + 1):
		var angle := PI * 0.5 + PI * float(index) / float(segments)
		points.append(center + Vector2(cos(angle) * width - length, sin(angle) * width))
	return points


## Fan-out offsets (world metres) for [param count] markers stacked on one
## point, arranged on a ring so every vehicle keeps its own touch target.
## The ring radius grows with the count to keep the circumference usable.
static func cluster_offsets(count: int, zoom: float, spacing_px: float = CLUSTER_SPACING_SCREEN) -> Array[Vector2]:
	var offsets: Array[Vector2] = []
	if count <= 0:
		return offsets
	if count == 1:
		offsets.append(Vector2.ZERO)
		return offsets
	var safe_zoom := maxf(zoom, 0.0001)
	# Ring radius so the chord between neighbours is at least `spacing_px`.
	var radius_px := maxf(spacing_px * 0.5, spacing_px / (2.0 * sin(PI / float(count))))
	var radius := radius_px / safe_zoom
	for index in count:
		var angle := TAU * float(index) / float(count) - PI * 0.5
		offsets.append(Vector2.from_angle(angle) * radius)
	return offsets


## Display position per unit id after fanning overlapping markers apart.
## Three units parked on the same spot get three distinct, individually
## tappable positions instead of one unselectable pile.
static func cluster_display_positions(
	rows: Array[Dictionary],
	zoom: float,
	spacing_px: float = CLUSTER_SPACING_SCREEN
) -> Dictionary:
	var positions := {}
	var groups: Array[Dictionary] = []
	var safe_zoom := maxf(zoom, 0.0001)
	var threshold := spacing_px / safe_zoom
	for row in rows:
		var id := int(row.get("id", -1))
		if id < 0:
			continue
		var point := _row_position(row)
		var joined := false
		for group in groups:
			if point.distance_to(group["center"] as Vector2) <= threshold:
				(group["ids"] as Array).append(id)
				joined = true
				break
		if not joined:
			groups.append({"center": point, "ids": [id]})
	for group in groups:
		var ids: Array = group["ids"]
		var offsets := cluster_offsets(ids.size(), zoom, spacing_px)
		for index in ids.size():
			positions[ids[index]] = (group["center"] as Vector2) + offsets[index]
	return positions


## World-space touch radius for a zoom level (bigger for fingers than mice).
static func hit_radius(zoom: float, touch: bool = true) -> float:
	var pixels := HIT_RADIUS_SCREEN_TOUCH if touch else HIT_RADIUS_SCREEN_MOUSE
	return pixels / maxf(zoom, 0.0001)


## Nearest unit id to [param world] within [param max_distance] metres.
## Ties break toward the lower id so a tap between two markers is stable.
static func nearest_unit(
	rows: Array[Dictionary],
	display_positions: Dictionary,
	world: Vector2,
	max_distance: float
) -> int:
	var best := -1
	var best_distance := maxf(max_distance, 0.0)
	for row in rows:
		var id := int(row.get("id", -1))
		if id < 0:
			continue
		var point: Vector2 = display_positions.get(id, _row_position(row))
		var distance := point.distance_to(world)
		if distance < best_distance or (best >= 0 and is_equal_approx(distance, best_distance) and id < best):
			best = id
			best_distance = distance
	return best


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
	var show_labels := font != null
	var font_size := clampf(LABEL_SCREEN_FONT_SIZE / _zoom, MIN_LABEL_FONT_SIZE, MAX_LABEL_FONT_SIZE)
	for row in visible_rows(_view_rect):
		_draw_unit(row, radius, tick, font, show_labels, font_size)


func _draw_unit(row: Dictionary, radius: float, _tick: PackedVector2Array, font: Font, _show_label: bool, font_size: float) -> void:
	var center := _row_position(row)
	var service := str(row.get("service", "police"))
	var color := service_color(service)
	var state := str(row.get("state", ""))
	var style := state_style(state)
	var status_color: Color = style["color"]
	var selected := int(row.get("id", -1)) == _selected_id
	var heading := heading_for_row(row)
	var stroke := maxf(1.0 / _zoom, 0.2)
	var plate := capsule_outline(center, radius * 0.58, radius * 0.98, 6)
	# Drop shadow, dark body and a service-coloured rim: the vehicle silhouette
	# stays readable while the badge keeps a consistent footprint.
	var shadow := PackedVector2Array()
	for point in plate:
		shadow.append(point + Vector2(0.0, stroke * 2.0))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.45))
	draw_colored_polygon(plate, color.darkened(0.70))
	var closed := PackedVector2Array(plate)
	closed.append(plate[0])
	draw_polyline(closed, color.lightened(0.18), stroke, true)
	match service:
		"fire":
			_draw_fire_vehicle(center, heading, radius * 0.82)
		"ambulance":
			_draw_ambulance_vehicle(center, heading, radius * 0.82)
		_:
			_draw_police_vehicle(center, heading, radius * 0.82)
	# Status ring: pulsing while moving, solid on scene, muted when idle.
	var ring_alpha := 0.55
	if bool(style["pulse"]):
		ring_alpha = 0.35 + 0.65 * siren_alpha(_siren_phase)
	draw_arc(center, radius * 1.34, 0.0, TAU, 28, Color(status_color, ring_alpha * 0.8), maxf(stroke * 1.6, 0.4), true)
	_draw_state_pip(center + Vector2(radius * 1.02, radius * 0.62), radius * 0.42, status_color, str(style["glyph"]))
	if selected:
		draw_arc(center, radius * 1.58, 0.0, TAU, 32, SELECTED_COLOR, maxf(1.6 / _zoom, 0.5), true)
	if selected and font != null:
		var state_label := str(style["label"])
		var label := str(row.get("name", "Unit"))
		if not state_label.is_empty():
			label += "  " + state_label
		var fs := int(maxf(8.0, font_size))
		var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x
		var origin := center + Vector2(-width * 0.5, -radius * 1.75 - 5.0 / _zoom)
		draw_string(font, origin, label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs, SELECTED_COLOR)


## Tiny status pip at the lower-right of a marker: a filled dot for ready
## units, an arrow for moving, a ring for on scene, a cross for hospital runs,
## a roof for returning and a crescent for resting.
func _draw_state_pip(center: Vector2, radius: float, color: Color, glyph: String) -> void:
	draw_circle(center, radius, Color(0.03, 0.04, 0.06, 0.92))
	draw_arc(center, radius, 0.0, TAU, 14, Color(color, 0.9), maxf(radius * 0.22, 0.2), true)
	var r := radius * 0.58
	match glyph:
		"arrow":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(r, 0.0),
				center + Vector2(-r * 0.7, r * 0.8),
				center + Vector2(-r * 0.7, -r * 0.8),
			]), color)
		"ring":
			draw_arc(center, r * 0.8, 0.0, TAU, 12, color, maxf(r * 0.32, 0.2), true)
		"cross":
			var thickness := maxf(r * 0.42, 0.2)
			draw_rect(Rect2(center + Vector2(-r, -thickness * 0.5), Vector2(r * 2.0, thickness)), color)
			draw_rect(Rect2(center + Vector2(-thickness * 0.5, -r), Vector2(thickness, r * 2.0)), color)
		"home":
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(0.0, -r),
				center + Vector2(r, 0.0),
				center + Vector2(r * 0.55, 0.0),
				center + Vector2(r * 0.55, r * 0.8),
				center + Vector2(-r * 0.55, r * 0.8),
				center + Vector2(-r * 0.55, 0.0),
				center + Vector2(-r, 0.0),
			]), color)
		"moon":
			draw_circle(center, r, color)
			draw_circle(center + Vector2(r * 0.55, -r * 0.35), r * 0.82, Color(0.03, 0.04, 0.06, 0.92))
		_:
			draw_circle(center, r * 0.78, color)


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
