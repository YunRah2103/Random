class_name IncidentLayer
extends Node2D
## Pulsing incident markers drawn on top of the city map.
##
## Lives in world space under a [MapCamera]. The integration code feeds it the
## camera's visible rectangle and zoom level, the simulation's incident rows and
## a real-time delta. Marker sizes are converted from a target pixel radius so
## they stay readable at every zoom level, and the selected call gets a ring and
## its title next to the marker.
##
## Rows are plain dictionaries:
## [code]{id, position, severity, title, stage}[/code]. Unknown keys are ignored.

const SEVERITY_COLORS: Dictionary = {
	1: Color(1.0, 0.78, 0.30),
	2: Color(1.0, 0.55, 0.24),
	3: Color(1.0, 0.32, 0.30),
	4: Color(0.90, 0.35, 0.85),
}
const DEFAULT_SEVERITY_COLOR := Color(1.0, 0.62, 0.28)
const STAGE_COLORS: Dictionary = {
	"reported": Color(1.0, 0.78, 0.30),
	"dispatched": Color(0.35, 0.68, 1.0),
	"on_scene": Color(0.30, 0.90, 0.62),
	"failed": Color(0.62, 0.64, 0.70),
}
const SELECTED_COLOR := Color(1.0, 0.90, 0.55)
const LABEL_COLOR := Color(0.91, 0.94, 0.99, 0.95)
const LABEL_SHADOW_COLOR := Color(0.01, 0.015, 0.03, 0.85)

## Target marker radius on screen (pixels), converted to world units per zoom.
const MARKER_SCREEN_RADIUS := 15.0
const MIN_MARKER_RADIUS := 3.0
const MAX_MARKER_RADIUS := 90.0
const LABEL_SCREEN_FONT_SIZE := 13.0
const MIN_LABEL_FONT_SIZE := 4.0
const MAX_LABEL_FONT_SIZE := 48.0
const PULSE_SPEED := 2.4
const PULSE_MIN_ALPHA := 0.15
const PULSE_MAX_ALPHA := 0.75

var _incidents: Array[Dictionary] = []
var _selected_id := -1
var _zoom := 1.0
var _pulse_phase := 0.0
var _view_rect := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)


## Replaces the displayed rows. Dictionaries are kept by reference.
func set_incidents(rows: Array[Dictionary]) -> void:
	_incidents.assign(rows)
	_request_redraw()


func incidents() -> Array[Dictionary]:
	return _incidents


## Highlights one call (pass -1 to clear).
func set_selected(id: int) -> void:
	if _selected_id == id:
		return
	_selected_id = id
	_request_redraw()


func selected_id() -> int:
	return _selected_id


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


func advance(delta_seconds: float) -> void:
	if delta_seconds <= 0.0:
		return
	_pulse_phase = fposmod(_pulse_phase + delta_seconds * PULSE_SPEED, TAU)
	_request_redraw()


func pulse_phase() -> float:
	return _pulse_phase


## Marker fill per severity (clamped to the known palette).
static func severity_color(severity: int) -> Color:
	var key := clampi(severity, 1, 4)
	return SEVERITY_COLORS.get(key, DEFAULT_SEVERITY_COLOR)


## Ring colour for the call stage; unknown stages fall back to the severity.
static func stage_color(stage: String, severity: int) -> Color:
	var key := stage.strip_edges().to_lower()
	if STAGE_COLORS.has(key):
		return STAGE_COLORS[key]
	return severity_color(severity)


## Marker radius in world metres for a zoom level.
static func marker_radius(zoom: float) -> float:
	var safe_zoom := maxf(zoom, 0.0001)
	return clampf(MARKER_SCREEN_RADIUS / safe_zoom, MIN_MARKER_RADIUS, MAX_MARKER_RADIUS)


## Font size in world units that stays ~13 screen pixels at any zoom.
static func label_font_size(zoom: float) -> float:
	var safe_zoom := maxf(zoom, 0.0001)
	return clampf(LABEL_SCREEN_FONT_SIZE / safe_zoom, MIN_LABEL_FONT_SIZE, MAX_LABEL_FONT_SIZE)


## Halo alpha for a pulse phase in radians.
static func pulse_alpha(phase: float) -> float:
	var wave := (sin(phase) + 1.0) * 0.5
	return PULSE_MIN_ALPHA + (PULSE_MAX_ALPHA - PULSE_MIN_ALPHA) * wave


## Rows whose marker centre is inside the visible world rectangle.
static func visible_rows(rows: Array[Dictionary], view_rect: Rect2) -> Array[Dictionary]:
	var visible: Array[Dictionary] = []
	for row in rows:
		var raw: Variant = row.get("position", Vector2.ZERO)
		if raw is not Vector2:
			continue
		if view_rect.has_point(raw):
			visible.append(row)
	return visible


func visible_row_count() -> int:
	return visible_rows(_incidents, _view_rect).size()


func _draw() -> void:
	var radius := marker_radius(_zoom)
	var font := ThemeDB.fallback_font
	var font_size := int(maxf(label_font_size(_zoom), 4.0))
	for row in visible_rows(_incidents, _view_rect):
		var position: Vector2 = row["position"]
		var severity := int(row.get("severity", 1))
		var fill := severity_color(severity)
		var ring := stage_color(str(row.get("stage", "reported")), severity)
		var phase := _pulse_phase + float(int(row.get("id", 0)) % 7)
		var alpha := pulse_alpha(phase)
		draw_circle(position, radius * (1.5 + 0.35 * alpha), Color(ring, alpha * 0.30))
		draw_circle(position, radius, fill.darkened(0.35))
		draw_circle(position, radius * 0.55, Color(ring, 0.95))
		draw_circle(position, radius * 0.22, Color(1.0, 1.0, 1.0, 0.92))
		if int(row.get("id", -1)) == _selected_id:
			draw_arc(position, radius * 2.0, 0.0, TAU, 36, SELECTED_COLOR, maxf(1.5, 2.2 / _zoom), true)
			var title := str(row.get("title", "")).strip_edges()
			if not title.is_empty():
				var text_position := position + Vector2(radius * 2.5, radius * 0.6)
				draw_string(font, text_position + Vector2(1.0, 1.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_SHADOW_COLOR)
				draw_string(font, text_position, title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_COLOR)


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()
