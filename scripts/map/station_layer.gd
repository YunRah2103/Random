class_name StationLayer
extends Node2D
## Service stations and hospitals drawn on the city map.
##
## Lives in world space (metres, y down) under a [MapCamera], above the route
## layer but below incident and unit markers. The integration code feeds it the
## camera's visible rectangle and zoom level plus one row per station and
## hospital, so a dispatcher can see where units start and where casualties are
## transported instead of guessing from a marker's position.
##
## Rows are plain dictionaries:
## [code]{kind: "station"|"hospital", id, position, service, name, patients, capacity}[/code].
## Unknown keys are ignored. Marker sizes are converted from screen pixels, so
## badges stay readable at every zoom level.

const SERVICE_COLORS: Dictionary = {
	"police": Color(77.0 / 255.0, 163.0 / 255.0, 255.0 / 255.0),
	"fire": Color(255.0 / 255.0, 107.0 / 255.0, 74.0 / 255.0),
	"ambulance": Color(61.0 / 255.0, 220.0 / 255.0, 151.0 / 255.0),
}
const DEFAULT_SERVICE_COLOR := Color(0.78, 0.82, 0.90)
const SERVICE_GLYPHS: Dictionary = {
	"police": "P",
	"fire": "F",
	"ambulance": "A",
}
const DEFAULT_SERVICE_GLYPH := "S"

## Target badge radius on screen (pixels), converted to world units per zoom.
## Stations sit slightly below unit markers so calls stay the top layer.
const MARKER_SCREEN_RADIUS := 7.0
const MIN_MARKER_RADIUS := 2.0
const MAX_MARKER_RADIUS := 90.0

## Name labels only appear once the map is zoomed in enough to read them.
const LABEL_MIN_ZOOM := 0.42
const LABEL_SCREEN_FONT_SIZE := 10.0
const MIN_LABEL_FONT_SIZE := 3.0
const MAX_LABEL_FONT_SIZE := 42.0
const LABEL_GAP_RATIO := 1.7

const BODY_COLOR := Color(0.055, 0.075, 0.115, 0.96)
const SHADOW_COLOR := Color(0.0, 0.0, 0.0, 0.42)
const HOSPITAL_COLOR := Color(0.88, 0.94, 0.97)
const HOSPITAL_CROSS_COLOR := Color(0.35, 0.86, 0.78)
const CAPACITY_LOW_COLOR := Color(0.33, 0.86, 0.62)
const CAPACITY_MID_COLOR := Color(1.0, 0.78, 0.30)
const CAPACITY_FULL_COLOR := Color(1.0, 0.36, 0.32)
const LABEL_COLOR := Color(0.86, 0.90, 0.96, 0.94)
const LABEL_SHADOW_COLOR := Color(0.01, 0.015, 0.03, 0.85)
const LABEL_PLATE_COLOR := Color(0.024, 0.035, 0.055, 0.78)

## Shield outline in marker-radius units, point up.
const STATION_BADGE: Array[Vector2] = [
	Vector2(0.0, -1.0), Vector2(0.82, -0.55), Vector2(0.72, 0.58),
	Vector2(0.0, 1.0), Vector2(-0.72, 0.58), Vector2(-0.82, -0.55),
]

var _rows: Array[Dictionary] = []
var _zoom := 1.0
var _view_rect := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)


## Replaces the displayed rows. Dictionaries are kept by reference.
func set_rows(rows: Array[Dictionary]) -> void:
	_rows.assign(rows)
	_request_redraw()


func rows() -> Array[Dictionary]:
	return _rows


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


## Badge colour per service; unknown services use a neutral fallback.
static func service_color(service: String) -> Color:
	return SERVICE_COLORS.get(service.strip_edges().to_lower(), DEFAULT_SERVICE_COLOR)


## Short glyph drawn inside a station badge ("P", "F", "A" or "S").
static func service_glyph(service: String) -> String:
	return str(SERVICE_GLYPHS.get(service.strip_edges().to_lower(), DEFAULT_SERVICE_GLYPH))


## Badge radius in world metres for a zoom level.
static func marker_radius(zoom: float) -> float:
	return clampf(MARKER_SCREEN_RADIUS / maxf(zoom, 0.0001), MIN_MARKER_RADIUS, MAX_MARKER_RADIUS)


## Font size in world units that stays ~10 screen pixels at any zoom.
static func label_font_size(zoom: float) -> float:
	return clampf(LABEL_SCREEN_FONT_SIZE / maxf(zoom, 0.0001), MIN_LABEL_FONT_SIZE, MAX_LABEL_FONT_SIZE)


## Hospital bed usage in 0..1; a non-positive capacity reads as full.
static func capacity_ratio(patients: int, capacity: int) -> float:
	if capacity <= 0:
		return 1.0
	return clampf(float(maxi(patients, 0)) / float(capacity), 0.0, 1.0)


## Capacity ring colour: green while free beds remain, amber when nearly full,
## red when the hospital is at capacity.
static func capacity_color(ratio: float) -> Color:
	var clamped := clampf(ratio, 0.0, 1.0)
	if clamped >= 1.0:
		return CAPACITY_FULL_COLOR
	if clamped >= 0.75:
		return CAPACITY_MID_COLOR
	return CAPACITY_LOW_COLOR


## Rows whose badge centre is inside the visible world rectangle.
static func visible_rows(rows: Array[Dictionary], view: Rect2) -> Array[Dictionary]:
	var visible: Array[Dictionary] = []
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return visible
	for row in rows:
		var raw: Variant = row.get("position", Vector2.ZERO)
		if raw is not Vector2:
			continue
		if view.has_point(raw):
			visible.append(row)
	return visible


func visible_row_count() -> int:
	return visible_rows(_rows, _view_rect).size()


func _draw() -> void:
	var radius := marker_radius(_zoom)
	var font := ThemeDB.fallback_font
	var font_size := int(maxf(label_font_size(_zoom), 3.0))
	for row in visible_rows(_rows, _view_rect):
		var position: Vector2 = row["position"]
		var kind := str(row.get("kind", "station")).strip_edges().to_lower()
		draw_circle(position + Vector2(0.0, radius * 0.18), radius * 1.12, SHADOW_COLOR)
		if kind == "hospital":
			_draw_hospital(row, position, radius)
		else:
			_draw_station(row, position, radius, font, font_size)
		if _zoom >= LABEL_MIN_ZOOM:
			_draw_label(row, position, radius, font, font_size)


func _draw_station(row: Dictionary, center: Vector2, radius: float, font: Font, font_size: int) -> void:
	var service := str(row.get("service", "police"))
	var color := service_color(service)
	var badge := PackedVector2Array()
	for point in STATION_BADGE:
		badge.append(center + point * radius)
	draw_colored_polygon(badge, color.darkened(0.62))
	var closed := PackedVector2Array(badge)
	closed.append(badge[0])
	draw_polyline(closed, Color(color, 0.95), maxf(1.0 / _zoom, 0.35), true)
	_draw_centred_text(font, center, service_glyph(service), font_size, Color(0.94, 0.97, 1.0, 0.98))


func _draw_hospital(row: Dictionary, center: Vector2, radius: float) -> void:
	var ratio := capacity_ratio(int(row.get("patients", 0)), int(row.get("capacity", 0)))
	var ring_color := capacity_color(ratio)
	draw_circle(center, radius, HOSPITAL_COLOR.darkened(0.78))
	draw_arc(center, radius, 0.0, TAU, 24, Color(HOSPITAL_COLOR, 0.55), maxf(1.0 / _zoom, 0.3), true)
	# Capacity ring fills clockwise from the top; a red ring means no free bed.
	if ratio > 0.0:
		draw_arc(center, radius * 1.28, -PI * 0.5, -PI * 0.5 + TAU * ratio, 24, ring_color, maxf(1.2 / _zoom, 0.4), true)
	var arm := radius * 0.56
	var thickness := maxf(radius * 0.32, 0.4)
	draw_rect(Rect2(center + Vector2(-arm, -thickness * 0.5), Vector2(arm * 2.0, thickness)), HOSPITAL_CROSS_COLOR)
	draw_rect(Rect2(center + Vector2(-thickness * 0.5, -arm), Vector2(thickness, arm * 2.0)), HOSPITAL_CROSS_COLOR)


## Name plate under the badge. Hospitals include the free-bed count so the
## transport decision is visible without opening a panel.
func _draw_label(row: Dictionary, center: Vector2, radius: float, font: Font, font_size: int) -> void:
	if font == null:
		return
	var text := str(row.get("name", "")).strip_edges()
	if text.is_empty():
		return
	if str(row.get("kind", "")).to_lower() == "hospital":
		var free := maxi(int(row.get("capacity", 0)) - int(row.get("patients", 0)), 0)
		text += "  %d/%d" % [free, int(row.get("capacity", 0))]
	var size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
	var baseline := center + Vector2(-size.x * 0.5, radius * LABEL_GAP_RATIO + font_size)
	var pad := maxf(font_size * 0.24, 0.5)
	var plate := Rect2(
		baseline + Vector2(-pad, -font_size - pad * 0.3),
		Vector2(size.x + pad * 2.0, font_size * 1.12 + pad * 0.6)
	)
	draw_rect(plate, LABEL_PLATE_COLOR)
	draw_rect(Rect2(plate.position, Vector2(maxf(1.3 / _zoom, 0.35), plate.size.y)), Color(HOSPITAL_CROSS_COLOR if str(row.get("kind", "")) == "hospital" else service_color(str(row.get("service", ""))), 0.8))
	draw_string(font, baseline + Vector2(1.0, 1.0) / _zoom, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, LABEL_SHADOW_COLOR)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, LABEL_COLOR)


func _draw_centred_text(font: Font, center: Vector2, text: String, font_size: int, color: Color) -> void:
	if font == null or text.is_empty():
		return
	var size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
	draw_string(
		font,
		center + Vector2(-size.x * 0.5, font_size * 0.36),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		font_size,
		color
	)


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()
