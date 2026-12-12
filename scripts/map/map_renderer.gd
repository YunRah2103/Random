class_name MapRenderer
extends Node2D
## Draws a CityMapData extract in world space (metres, y down).
##
## [method set_city] bakes the extract into merged ArrayMeshes (parks, water,
## buildings and roads) with [MapMeshBaker], so [method _draw] issues a handful
## of draw_mesh() commands instead of thousands of canvas commands. The building
## spatial index is kept for [method building_candidates], and the visible
## rectangle still culls labels.
##
## The road/building/area style tables live here for compatibility and are
## mirrored by MapMeshBaker; a test keeps both copies in sync.

## Width in metres and colour per road class. The lookup falls back to
## "residential" for unknown classes so OSM data can never break rendering.
## Minor roads stay dark and desaturated; each major class steps brighter so the
## arterial network reads first even under the night tint.
const ROAD_STYLES: Dictionary = {
	"motorway": {"color": Color(0.38, 0.56, 0.63), "width": 26.0},
	"trunk": {"color": Color(0.34, 0.50, 0.58), "width": 22.0},
	"primary": {"color": Color(0.30, 0.44, 0.53), "width": 18.0},
	"secondary": {"color": Color(0.25, 0.38, 0.47), "width": 14.5},
	"tertiary": {"color": Color(0.21, 0.32, 0.41), "width": 11.5},
	"residential": {"color": Color(0.17, 0.26, 0.35), "width": 10.0},
	"unclassified": {"color": Color(0.16, 0.24, 0.32), "width": 11.0},
	"living_street": {"color": Color(0.15, 0.22, 0.30), "width": 7.5},
	"service": {"color": Color(0.13, 0.19, 0.27), "width": 6.0},
}
const DEFAULT_ROAD_CLASS := "residential"
const MAJOR_ROAD_CLASSES: Array[String] = ["motorway", "trunk", "primary", "secondary", "tertiary"]
## Painting order: minor roads first so majors stay readable on top.
const ROAD_DRAW_ORDER: Array[String] = [
	"service",
	"living_street",
	"unclassified",
	"residential",
	"tertiary",
	"secondary",
	"primary",
	"trunk",
	"motorway",
]
const MAX_QUALITY := 2
## Adapter-name hints for software rasterisers. They get normal quality (1):
## the high-quality triangle fill is the frame-time bottleneck there, while a
## real GPU renders the full detail comfortably.
const SOFTWARE_ADAPTER_HINTS: Array[String] = ["llvmpipe", "softpipe", "swiftshader", "software", "lavapipe"]
const CASING_EXTRA_WIDTH := 3.0

const BACKGROUND_COLOR := Color(0.031, 0.052, 0.086)
const CASING_COLOR := Color(0.008, 0.012, 0.020)
const BUILDING_FLAT_COLOR := Color(0.082, 0.102, 0.145)
const BUILDING_OUTLINE_COLOR := Color(0.14, 0.18, 0.24)
const BUILDING_PALETTE: Array[Color] = [
	Color(0.086, 0.106, 0.150),
	Color(0.094, 0.118, 0.160),
	Color(0.076, 0.096, 0.138),
	Color(0.102, 0.128, 0.172),
]
## Optional cartography area styles (mirrors MapMeshBaker.AREA_STYLES).
const AREA_STYLES: Dictionary = {
	"water": {"color": Color(0.060, 0.220, 0.320), "outline": Color(0.100, 0.340, 0.450)},
	"park": {"color": Color(0.075, 0.220, 0.140), "outline": Color(0.120, 0.330, 0.200)},
	"garden": {"color": Color(0.090, 0.245, 0.155), "outline": Color(0.140, 0.360, 0.220)},
	"grass": {"color": Color(0.065, 0.200, 0.125), "outline": Color(0.105, 0.300, 0.180)},
	"forest": {"color": Color(0.050, 0.170, 0.100), "outline": Color(0.085, 0.265, 0.155)},
	"meadow": {"color": Color(0.105, 0.225, 0.130), "outline": Color(0.150, 0.315, 0.180)},
}
const DEFAULT_AREA_KIND := "park"

const LABEL_COLOR := Color(0.82, 0.87, 0.96, 0.90)
const LABEL_SHADOW_COLOR := Color(0.01, 0.015, 0.03, 0.85)
const LABEL_PLATE_COLOR := Color(0.024, 0.035, 0.055, 0.72)
const LABEL_FONT_SIZE := 36
## Screen-space label height kept constant while zooming (world size adapts).
const LABEL_SCREEN_PIXELS := 16.0

## Road-name labels: only the big streets, only when zoomed in enough to read
## them, and spaced out so a dense city stays legible.
const ROAD_LABEL_MIN_ZOOM := 0.26
const ROAD_LABEL_SCREEN_PIXELS := 12.0
const ROAD_LABEL_MAX := 22
const ROAD_LABEL_SPACING_PX := 110.0
const ROAD_LABEL_COLOR := Color(0.76, 0.80, 0.87, 0.90)
const ROAD_LABEL_CLASSES: Array[String] = ["trunk", "primary", "secondary", "tertiary"]

const DISTRICT_RING_COLOR := Color(0.44, 0.60, 0.94, 0.16)
const DISTRICT_LABEL_COLOR := Color(0.72, 0.80, 0.95, 0.92)

const AREA_LABEL_MIN_ZOOM := 0.20
const AREA_LABEL_SCREEN_PIXELS := 12.0
const AREA_LABEL_SPACING_PX := 130.0
const PARK_LABEL_COLOR := Color(0.56, 0.84, 0.62, 0.92)
const WATER_LABEL_COLOR := Color(0.52, 0.78, 0.94, 0.92)

## World rectangle currently visible; fed by CityView from the camera.
var _view_rect := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)
var _city: CityMapData = null
var _quality := 1

# Metadata and meshes rebuilt by set_city(). The building bounds/index stay
# available for building_candidates() even though drawing uses the baked mesh.
var _building_bounds: Array[Rect2] = []
var _building_index: SpatialIndex = null
var _building_radius: float = 0.0
var _building_mesh: ArrayMesh = null
var _road_mesh: ArrayMesh = null
var _park_mesh: ArrayMesh = null
var _water_mesh: ArrayMesh = null


## Replaces the displayed extract and rebuilds the draw cache.
func set_city(city: CityMapData) -> void:
	if _city == city:
		return
	_city = city
	_rebuild_cache()
	_request_redraw()


func get_city() -> CityMapData:
	return _city


## 0 = low (flat, no casing), 1 = normal (casing on major roads), 2 = high.
func set_quality(level: int) -> void:
	var clamped := clampi(level, 0, MAX_QUALITY)
	if clamped == _quality:
		return
	_quality = clamped
	_rebake_meshes()
	_request_redraw()


func quality() -> int:
	return _quality


## Updates the culling rectangle (world space) without touching the data.
func set_view_rect(rect: Rect2) -> void:
	if _view_rect == rect:
		return
	_view_rect = rect
	_request_redraw()


func view_rect() -> Rect2:
	return _view_rect


## Style for an OSM road class; unknown classes use the residential style.
static func road_style(road_class: String) -> Dictionary:
	return ROAD_STYLES.get(road_class, ROAD_STYLES[DEFAULT_ROAD_CLASS])


static func is_major_road(road_class: String) -> bool:
	return MAJOR_ROAD_CLASSES.has(road_class)


## Perceived brightness of a colour (Rec. 709 weights). Used to keep the
## cartography hierarchy ordered: background < buildings < minor roads <
## arterial roads, also under the translucent night tint.
static func relative_luminance(color: Color) -> float:
	return 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b


## Map quality to use for a rendering adapter name: full detail on hardware,
## normal quality on software rasterisers (llvmpipe, SwiftShader, ...).
static func quality_for_adapter(adapter_name: String) -> int:
	var adapter := adapter_name.to_lower()
	for hint in SOFTWARE_ADAPTER_HINTS:
		if adapter.contains(hint):
			return 1
	return MAX_QUALITY


## Style for a cartography area kind; unknown kinds use the park style.
static func area_style(kind: String) -> Dictionary:
	return AREA_STYLES.get(kind, AREA_STYLES[DEFAULT_AREA_KIND])


## Road-name label colour for a road class, used by the rotated label pass.
static func road_label_color(road_class: String) -> Color:
	if is_major_road(road_class):
		return ROAD_LABEL_COLOR.lightened(0.08)
	return ROAD_LABEL_COLOR


func _rebuild_cache() -> void:
	_building_bounds.clear()
	_building_index = null
	_building_radius = 0.0
	if _city == null:
		_rebake_meshes()
		return
	_building_index = SpatialIndex.new(128.0)
	for index in range(_city.buildings.size()):
		var polygon: PackedVector2Array = _city.buildings[index]
		var polygon_bounds := _polygon_bounds(polygon)
		_building_bounds.append(polygon_bounds.grow(1.0))
		# Self-intersecting or degenerate outlines make the canvas triangulation fail.
		var valid := polygon.size() >= 3 and not Geometry2D.triangulate_polygon(polygon).is_empty()
		if valid:
			_building_index.insert(index, polygon_bounds.get_center())
			_building_radius = maxf(_building_radius, polygon_bounds.size.length() * 0.5)
	_rebake_meshes()


## Re-bakes every layer for the current quality. Called on set_city() and when
## the quality changes (a rare, user-driven event), never per frame.
func _rebake_meshes() -> void:
	if _city == null:
		_building_mesh = null
		_road_mesh = null
		_park_mesh = null
		_water_mesh = null
		return
	_park_mesh = MapMeshBaker.build_parks(_city, _quality)
	_water_mesh = MapMeshBaker.build_water(_city, _quality)
	_building_mesh = MapMeshBaker.build_buildings(_city, _quality)
	_road_mesh = MapMeshBaker.build_roads(_city, _quality)


func _draw() -> void:
	if _city == null:
		return
	var view := _view_rect
	_draw_background(view)
	_draw_meshes(view)
	_draw_district_labels(view)
	_draw_area_labels(view)
	_draw_road_labels(view)


func _draw_background(view: Rect2) -> void:
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return
	draw_rect(view, BACKGROUND_COLOR)


## One draw_mesh() per baked layer replaces the per-road/per-building loops.
## The whole city mesh is submitted and the GPU clips it; per-view culling
## still applies to labels and building_candidates().
func _draw_meshes(view: Rect2) -> void:
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return
	for mesh in [_park_mesh, _water_mesh, _building_mesh, _road_mesh]:
		var baked := mesh as ArrayMesh
		if baked != null and baked.get_surface_count() > 0:
			draw_mesh(baked, null)


## Building indices whose bounding box may overlap `view`, via the spatial index.
func building_candidates(view: Rect2) -> Array[int]:
	if _building_index == null:
		return []
	return _building_index.query_rect(view.grow(_building_radius))


func _draw_district_labels(view: Rect2) -> void:
	if _city.districts.is_empty():
		return
	var font := ThemeDB.fallback_font
	if font == null:
		return
	var font_size := _label_font_size()
	var zoom := _zoom()
	for district in _city.districts:
		var center: Vector2 = district["center"]
		if not view.has_point(center):
			continue
		# A faint boundary hint at the district extent without painting a flat
		# wash over the roads and buildings.
		var radius := float(district.get("radius", 0.0))
		if radius > 0.0:
			draw_arc(center, radius, 0.0, TAU, 72, DISTRICT_RING_COLOR, maxf(1.5 / zoom, 0.4))
		var text := str(district["name"]).to_upper()
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var baseline := center + Vector2(-text_size.x * 0.5, font_size * 0.35)
		_draw_label_plate(baseline, text_size, font_size, 0.18, DISTRICT_LABEL_COLOR)
		draw_string(font, baseline + Vector2(1.0, 1.0) / zoom, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_SHADOW_COLOR)
		draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, DISTRICT_LABEL_COLOR)


## Labels named parks, woods and water bodies at a readable screen size. The
## label sits at the polygon centre and is de-duplicated by name.
func _draw_area_labels(view: Rect2) -> void:
	if _city.areas.is_empty():
		return
	var zoom := _zoom()
	if zoom < AREA_LABEL_MIN_ZOOM:
		return
	var font := ThemeDB.fallback_font
	if font == null:
		return
	var font_size := clampi(roundi(AREA_LABEL_SCREEN_PIXELS / zoom), 6, 120)
	var spacing_world := AREA_LABEL_SPACING_PX / zoom
	var placed: Array[Vector2] = []
	var seen := {}
	for area in _city.areas:
		var name := str(area.get("name", "")).strip_edges()
		if name.is_empty() or seen.has(name):
			continue
		var points: PackedVector2Array = area.get("points", PackedVector2Array())
		if points.size() < 3:
			continue
		var center := _polygon_bounds(points).get_center()
		if not view.has_point(center):
			continue
		var blocked := false
		for other in placed:
			if center.distance_to(other) < spacing_world:
				blocked = true
				break
		if blocked:
			continue
		seen[name] = true
		placed.append(center)
		var kind := str(area.get("kind", DEFAULT_AREA_KIND))
		var color := WATER_LABEL_COLOR if kind == "water" else PARK_LABEL_COLOR
		var text_size := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var baseline := center + Vector2(-text_size.x * 0.5, font_size * 0.35)
		_draw_label_plate(baseline, text_size, font_size, 0.16, color, 0.55)
		draw_string(font, baseline + Vector2(1.0, 1.0) / zoom, name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_SHADOW_COLOR)
		draw_string(font, baseline, name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
	# Rivers get the same treatment, labelled at the midpoint of their course.
	for river in _city.rivers:
		var river_name := str(river.get("name", "")).strip_edges()
		if river_name.is_empty() or seen.has(river_name):
			continue
		var course: PackedVector2Array = river.get("points", PackedVector2Array())
		if course.size() < 2:
			continue
		var middle := _polyline_midpoint(course)
		if not view.has_point(middle):
			continue
		seen[river_name] = true
		var river_size := font.get_string_size(river_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var river_baseline := middle + Vector2(-river_size.x * 0.5, font_size * 0.35)
		_draw_label_plate(river_baseline, river_size, font_size, 0.16, WATER_LABEL_COLOR, 0.55)
		draw_string(font, river_baseline + Vector2(1.0, 1.0) / zoom, river_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_SHADOW_COLOR)
		draw_string(font, river_baseline, river_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, WATER_LABEL_COLOR)


## Point halfway along a polyline by accumulated length.
static func _polyline_midpoint(points: PackedVector2Array) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	if points.size() == 1:
		return points[0]
	var total := 0.0
	for index in range(points.size() - 1):
		total += points[index].distance_to(points[index + 1])
	var target := total * 0.5
	var travelled := 0.0
	for index in range(points.size() - 1):
		var start := points[index]
		var end := points[index + 1]
		var segment := start.distance_to(end)
		if segment <= 0.0001:
			continue
		if travelled + segment >= target:
			return start.lerp(end, (target - travelled) / segment)
		travelled += segment
	return points[points.size() - 1]


## Labels the major streets along their direction. Labels are de-duplicated by
## name and spaced in screen space, so dense downtowns stay readable; the whole
## pass only runs on redraws, not every frame.
func _draw_road_labels(view: Rect2) -> void:
	if _city.roads.is_empty():
		return
	var zoom := _zoom()
	if zoom < ROAD_LABEL_MIN_ZOOM:
		return
	var font := ThemeDB.fallback_font
	if font == null:
		return
	var font_size := clampi(roundi(ROAD_LABEL_SCREEN_PIXELS / zoom), 8, 160)
	var spacing_world := ROAD_LABEL_SPACING_PX / zoom
	var placed: Array[Vector2] = []
	var seen := {}
	var drawn := 0
	for road_class in ROAD_LABEL_CLASSES:
		for road in _city.roads:
			if str(road.get("class", "")) != road_class:
				continue
			var road_name := str(road.get("name", "")).strip_edges()
			if road_name.is_empty() or seen.has(road_name):
				continue
			var points: PackedVector2Array = road["points"]
			if points.size() < 2:
				continue
			var anchor := _label_anchor(points)
			var middle: Vector2 = anchor["position"]
			if not view.has_point(middle):
				continue
			var blocked := false
			for other in placed:
				if middle.distance_to(other) < spacing_world:
					blocked = true
					break
			if blocked:
				continue
			seen[road_name] = true
			placed.append(middle)
			var angle: float = anchor["angle"]
			# Keep text upright: flip labels that would read upside down.
			if angle > PI * 0.5 or angle < -PI * 0.5:
				angle += PI
			var text_size := font.get_string_size(road_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			draw_set_transform(middle, angle, Vector2.ONE)
			_draw_label_plate(Vector2(-text_size.x * 0.5, font_size * 0.35), text_size, font_size, 0.16, ROAD_LABEL_COLOR, 0.50)
			draw_string(font, Vector2(-text_size.x * 0.5, font_size * 0.35) + Vector2(1.0, 1.0) / zoom, road_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_SHADOW_COLOR)
			draw_string(font, Vector2(-text_size.x * 0.5, font_size * 0.35), road_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, road_label_color(road_class))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			drawn += 1
			if drawn >= ROAD_LABEL_MAX:
				return


## Position and direction of the most representative segment: the one closest
## to the middle of the polyline by accumulated length.
static func _label_anchor(points: PackedVector2Array) -> Dictionary:
	var total := 0.0
	for index in range(points.size() - 1):
		total += points[index].distance_to(points[index + 1])
	var target := total * 0.5
	var travelled := 0.0
	var best := {"position": points[0], "angle": 0.0}
	for index in range(points.size() - 1):
		var start := points[index]
		var end := points[index + 1]
		var segment := start.distance_to(end)
		if segment <= 0.0001:
			continue
		if travelled + segment >= target:
			var local := (target - travelled) / segment
			best = {"position": start.lerp(end, local), "angle": (end - start).angle()}
			return best
		travelled += segment
		best = {"position": end, "angle": (end - start).angle()}
	return best


## Translucent rounded plate behind label text so names stay readable over
## dense road/building geometry.
func _draw_label_plate(
		baseline: Vector2,
		text_size: Vector2,
		font_size: int,
		padding_ratio: float,
		accent: Color,
		alpha: float = 0.72
) -> void:
	var pad := maxf(font_size * padding_ratio, 1.0)
	var rect := Rect2(
		baseline + Vector2(-pad, -font_size - pad * 0.4),
		Vector2(text_size.x + pad * 2.0, font_size * 1.15 + pad * 0.8)
	)
	var plate := LABEL_PLATE_COLOR
	plate.a *= alpha
	draw_rect(rect, plate)
	draw_rect(Rect2(rect.position, Vector2(maxf(1.5 / _zoom(), 0.4), rect.size.y)), Color(accent, 0.55))


func _zoom() -> float:
	var camera := get_parent() as MapCamera
	if camera == null:
		return 1.0
	return maxf(camera.zoom_level(), 0.0001)


## Keeps district labels at a readable screen size at every zoom level by
## converting the constant screen-space height into world metres.
func _label_font_size() -> int:
	return clampi(roundi(LABEL_SCREEN_PIXELS / _zoom()), 20, 240)


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()


static func _polyline_bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var min_x := points[0].x
	var min_y := points[0].y
	var max_x := min_x
	var max_y := min_y
	for index in range(1, points.size()):
		var point := points[index]
		min_x = minf(min_x, point.x)
		min_y = minf(min_y, point.y)
		max_x = maxf(max_x, point.x)
		max_y = maxf(max_y, point.y)
	return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)


static func _polygon_bounds(points: PackedVector2Array) -> Rect2:
	return _polyline_bounds(points)
