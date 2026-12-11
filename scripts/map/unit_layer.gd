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
const MARKER_SCREEN_RADIUS := 10.0
const MIN_MARKER_RADIUS := 2.0
const MAX_MARKER_RADIUS := 64.0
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
	tick: PackedVector2Array,
	font: Font,
	show_label: bool,
	font_size: float
) -> void:
	var center := _row_position(row)
	var color := service_color(str(row.get("service", "")))
	var state := str(row.get("state", ""))
	var selected := int(row.get("id", -1)) == _selected_id

	if state == STATE_EN_ROUTE or state == STATE_ON_SCENE:
		var bright := siren_alpha(_siren_phase)
		var dim := siren_alpha(_siren_phase + PI)
		draw_circle(
			center,
			radius * (1.60 + 0.35 * bright),
			_alpha_color(color, 0.10 + 0.20 * bright)
		)
		draw_circle(
			center,
			radius * (1.15 + 0.20 * dim),
			_alpha_color(color, 0.08 + 0.16 * dim)
		)

	draw_circle(center, radius, BODY_COLOR)
	draw_arc(center, radius, 0.0, TAU, HALO_SEGMENTS, color, maxf(radius * OUTLINE_WIDTH_RATIO, 1.0), true)
	draw_rect(
		Rect2(
			center - Vector2(radius * 0.62, radius * 0.28),
			Vector2(radius * 1.24, radius * 0.56)
		),
		color
	)

	if selected:
		draw_arc(
			center,
			radius * 1.5,
			0.0,
			TAU,
			HALO_SEGMENTS,
			SELECTED_COLOR,
			maxf(radius * 0.12, 1.0),
			true
		)

	var heading := _row_heading(row)
	if not is_nan(heading) and tick.size() >= 2:
		var cos_heading := cos(heading)
		var sin_heading := sin(heading)
		var start := center + Vector2(tick[0].x * cos_heading, tick[0].x * sin_heading)
		var end := center + Vector2(tick[1].x * cos_heading, tick[1].x * sin_heading)
		draw_line(start, end, color.lightened(0.15), maxf(radius * 0.20, 1.0), true)

	if show_label and font != null:
		var label := str(row.get("name", row.get("unit_name", "")))
		if not label.is_empty():
			var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
			var origin := center + Vector2(-text_size.x * 0.5, -radius * 1.6 - font_size * 0.3)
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
