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
const LABEL_PLATE_COLOR := Color(0.024, 0.035, 0.055, 0.82)
const GLYPH_COLOR := Color(1.0, 1.0, 1.0, 0.94)
## Known incident kinds drawn as a glyph inside the marker.
const KIND_GLYPHS: Array[String] = ["crime", "medical", "collision", "fire", "disaster", "protest", "major"]

## Target marker radius on screen (pixels), converted to world units per zoom.
const MARKER_SCREEN_RADIUS := 11.0
const MIN_MARKER_RADIUS := 3.0
const MAX_MARKER_RADIUS := 90.0
const LABEL_SCREEN_FONT_SIZE := 13.0
const MIN_LABEL_FONT_SIZE := 4.0
const MAX_LABEL_FONT_SIZE := 48.0
const PULSE_SPEED := 2.4
const PULSE_MIN_ALPHA := 0.15
const PULSE_MAX_ALPHA := 0.75
## At most four assignment pips are drawn around one marker.
const MAX_ASSIGNED_PIPS := 4
const ASSIGNED_PIP_RATIO := 0.20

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


## Positions of the assignment pips around a marker, one per responding unit
## (capped at [constant MAX_ASSIGNED_PIPS]). Pips sit on the lower arc so they
## never cover the severity glyph.
static func assigned_pip_positions(center: Vector2, radius: float, count: int) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	var shown := clampi(count, 0, MAX_ASSIGNED_PIPS)
	if shown <= 0:
		return positions
	var pip_radius := radius * 1.30
	for index in shown:
		var angle := PI * 0.5 + (float(index) - float(shown - 1) * 0.5) * 0.42
		positions.append(center + Vector2(cos(angle), sin(angle)) * pip_radius)
	return positions


## Human-readable stage tag for the selected-call label.
static func stage_label(stage: String) -> String:
	match stage.strip_edges().to_lower():
		"reported":
			return "REPORTED"
		"dispatched":
			return "UNITS EN ROUTE"
		"on_scene":
			return "UNITS ON SCENE"
		"resolved":
			return "RESOLVED"
		"failed":
			return "FAILED"
		_:
			return stage.strip_edges().to_upper()


## Normalised glyph key for an incident kind; unknown kinds fall back to the
## generic call marker.
static func kind_glyph(kind: String) -> String:
	var key := kind.strip_edges().to_lower()
	if KIND_GLYPHS.has(key):
		return key
	match key:
		"accident", "traffic":
			return "collision"
		"rescue", "hazmat":
			return "disaster"
		"riot", "crowd":
			return "protest"
		"shooting", "robbery", "assault":
			return "crime"
		"injury", "cardiac", "sick":
			return "medical"
		_:
			return ""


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
		# Expanding ping ring behind the marker.
		var ping := fposmod(phase, TAU) / TAU
		draw_arc(position, radius * (1.1 + ping * 0.55), 0.0, TAU, 28, Color(ring, (1.0 - ping) * 0.40), maxf(1.0, radius * 0.08), true)
		draw_circle(position, radius * (1.1 + 0.12 * alpha), Color(ring, alpha * 0.30))
		draw_circle(position, radius, fill.darkened(0.35))
		draw_arc(position, radius, 0.0, TAU, 28, Color(ring, 0.95), maxf(1.0, radius * 0.12), true)
		draw_circle(position, radius * 0.58, Color(ring, 0.95))
		_draw_glyph(kind_glyph(str(row.get("kind", ""))), position, radius)
		var pips := assigned_pip_positions(position, radius, int(row.get("assigned", 0)))
		for index in pips.size():
			draw_circle(pips[index], radius * ASSIGNED_PIP_RATIO, Color(0.03, 0.04, 0.06, 0.9))
			draw_circle(pips[index], radius * ASSIGNED_PIP_RATIO * 0.62, ring)
		if int(row.get("id", -1)) == _selected_id:
			draw_arc(position, radius * 1.32, 0.0, TAU, 36, SELECTED_COLOR, maxf(1.5, 2.2 / _zoom), true)
			draw_arc(position, radius * 1.55, 0.0, TAU, 36, Color(SELECTED_COLOR, 0.35), maxf(1.0, 1.2 / _zoom), true)
			var title := str(row.get("title", "")).strip_edges()
			if not title.is_empty():
				_draw_title_plate(position + Vector2(radius * 2.2, radius * 0.9), title, font, font_size)
			var stage := stage_label(str(row.get("stage", "")))
			if not stage.is_empty():
				_draw_stage_plate(position + Vector2(radius * 2.2, radius * 0.9 + font_size * 1.45), stage, font, font_size, ring)


## White pictogram inside the marker disc, sized in marker-radius units.
func _draw_glyph(kind: String, center: Vector2, radius: float) -> void:
	var r := radius * 0.34
	match kind:
		"crime":
			var shield := PackedVector2Array([
				center + Vector2(0.0, -r), center + Vector2(r * 0.9, -r * 0.55),
				center + Vector2(r * 0.7, r * 0.55), center + Vector2(0.0, r),
				center + Vector2(-r * 0.7, r * 0.55), center + Vector2(-r * 0.9, -r * 0.55),
			])
			draw_colored_polygon(shield, GLYPH_COLOR)
		"medical":
			draw_rect(Rect2(center + Vector2(-r * 0.28, -r), Vector2(r * 0.56, r * 2.0)), GLYPH_COLOR)
			draw_rect(Rect2(center + Vector2(-r, -r * 0.28), Vector2(r * 2.0, r * 0.56)), GLYPH_COLOR)
		"collision":
			draw_line(center + Vector2(-r * 0.8, -r * 0.8), center + Vector2(r * 0.8, r * 0.8), GLYPH_COLOR, maxf(r * 0.42, 1.0), true)
			draw_line(center + Vector2(r * 0.8, -r * 0.8), center + Vector2(-r * 0.8, r * 0.8), GLYPH_COLOR, maxf(r * 0.42, 1.0), true)
		"fire":
			var flame := PackedVector2Array([
				center + Vector2(0.0, -r * 1.05), center + Vector2(r * 0.72, r * 0.10),
				center + Vector2(r * 0.30, r * 0.85), center + Vector2(0.0, r * 0.45),
				center + Vector2(-r * 0.30, r * 0.85), center + Vector2(-r * 0.72, r * 0.10),
			])
			draw_colored_polygon(flame, GLYPH_COLOR)
		"disaster":
			var triangle := PackedVector2Array([
				center + Vector2(0.0, -r), center + Vector2(r, r * 0.85), center + Vector2(-r, r * 0.85),
			])
			draw_colored_polygon(triangle, GLYPH_COLOR)
			draw_line(center + Vector2(0.0, -r * 0.45), center + Vector2(0.0, r * 0.30), Color(0.12, 0.08, 0.04), maxf(r * 0.22, 1.0), true)
			draw_circle(center + Vector2(0.0, r * 0.58), maxf(r * 0.15, 0.8), Color(0.12, 0.08, 0.04))
		"protest":
			for index in 3:
				draw_circle(center + Vector2((float(index) - 1.0) * r * 0.70, r * 0.45), maxf(r * 0.24, 1.0), GLYPH_COLOR)
			draw_arc(center + Vector2(0.0, r * 0.45), r * 0.85, PI, TAU, 12, GLYPH_COLOR, maxf(r * 0.20, 1.0), true)
		"major":
			var star := PackedVector2Array()
			for index in 10:
				var angle := -PI * 0.5 + TAU * float(index) / 10.0
				var arm := r if index % 2 == 0 else r * 0.44
				star.append(center + Vector2(cos(angle), sin(angle)) * arm)
			draw_colored_polygon(star, GLYPH_COLOR)
		_:
			# Unknown nature: a question mark tells the player the call still
			# needs investigating instead of pretending to know the service.
			draw_arc(center + Vector2(0.0, -r * 0.25), r * 0.55, PI * 0.15, PI * 1.15, 12, GLYPH_COLOR, maxf(r * 0.28, 1.0), true)
			draw_circle(center + Vector2(0.0, r * 0.62), maxf(r * 0.16, 0.8), GLYPH_COLOR)


## Dark plate with a severity-coloured edge behind a selected call title.
func _draw_title_plate(baseline: Vector2, title: String, font: Font, font_size: int) -> void:
	if font == null:
		return
	var text_size := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var pad := maxf(font_size * 0.28, 1.0)
	var rect := Rect2(
		baseline + Vector2(-pad, -font_size - pad * 0.35),
		Vector2(text_size.x + pad * 2.0, font_size * 1.15 + pad * 0.7)
	)
	draw_rect(rect, LABEL_PLATE_COLOR)
	draw_rect(Rect2(rect.position, Vector2(maxf(1.5 / _zoom, 0.5), rect.size.y)), SELECTED_COLOR)
	draw_string(font, baseline + Vector2(1.0, 1.0) / _zoom, title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_SHADOW_COLOR)
	draw_string(font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_COLOR)


## Smaller plate below the title with the call stage, e.g. UNITS EN ROUTE.
func _draw_stage_plate(baseline: Vector2, stage: String, font: Font, font_size: int, accent: Color) -> void:
	if font == null or stage.is_empty():
		return
	var small := maxi(int(font_size * 0.78), 4)
	var text_size := font.get_string_size(stage, HORIZONTAL_ALIGNMENT_LEFT, -1, small)
	var pad := maxf(small * 0.24, 1.0)
	var rect := Rect2(
		baseline + Vector2(-pad, -small - pad * 0.35),
		Vector2(text_size.x + pad * 2.0, small * 1.15 + pad * 0.7)
	)
	draw_rect(rect, LABEL_PLATE_COLOR)
	draw_rect(Rect2(rect.position, Vector2(maxf(1.4 / _zoom, 0.4), rect.size.y)), accent)
	draw_string(font, baseline + Vector2(1.0, 1.0) / _zoom, stage, HORIZONTAL_ALIGNMENT_LEFT, -1, small, LABEL_SHADOW_COLOR)
	draw_string(font, baseline, stage, HORIZONTAL_ALIGNMENT_LEFT, -1, small, accent.lightened(0.35))


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()
