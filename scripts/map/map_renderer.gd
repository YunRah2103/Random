class_name MapRenderer
extends Node2D
## Draws a CityMapData extract in world space (metres, y down).
##
## [method set_city] bakes the extract into two merged ArrayMeshes (roads and
## buildings) with [MapMeshBaker], so [method _draw] issues two draw_mesh()
## commands instead of thousands of canvas commands. The building spatial index
## is kept for [method building_candidates], and the visible rectangle still
## culls district labels.
##
## The road/building style tables live here for compatibility and are mirrored
## by MapMeshBaker; a test keeps both copies in sync.

## Width in metres and colour per road class. The lookup falls back to
## "residential" for unknown classes so OSM data can never break rendering.
const ROAD_STYLES: Dictionary = {
	"motorway": {"color": Color(0.98, 0.64, 0.32), "width": 26.0},
	"trunk": {"color": Color(0.95, 0.69, 0.38), "width": 22.0},
	"primary": {"color": Color(0.94, 0.78, 0.48), "width": 18.0},
	"secondary": {"color": Color(0.86, 0.75, 0.57), "width": 14.5},
	"tertiary": {"color": Color(0.78, 0.74, 0.62), "width": 11.5},
	"residential": {"color": Color(0.56, 0.62, 0.73), "width": 10.0},
	"unclassified": {"color": Color(0.52, 0.58, 0.69), "width": 11.0},
	"living_street": {"color": Color(0.48, 0.63, 0.55), "width": 7.5},
	"service": {"color": Color(0.40, 0.46, 0.56), "width": 6.0},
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
const CASING_EXTRA_WIDTH := 3.0

const BACKGROUND_COLOR := Color(0.055, 0.066, 0.090)
const CASING_COLOR := Color(0.012, 0.016, 0.026)
const BUILDING_FLAT_COLOR := Color(0.160, 0.180, 0.235)
const BUILDING_OUTLINE_COLOR := Color(0.300, 0.340, 0.420)
const BUILDING_PALETTE: Array[Color] = [
	Color(0.160, 0.180, 0.235),
	Color(0.175, 0.195, 0.250),
	Color(0.190, 0.210, 0.265),
	Color(0.150, 0.170, 0.220),
]
const LABEL_COLOR := Color(0.82, 0.87, 0.96, 0.90)
const LABEL_SHADOW_COLOR := Color(0.01, 0.015, 0.03, 0.85)
const LABEL_FONT_SIZE := 36
## Screen-space label height kept constant while zooming (world size adapts).
const LABEL_SCREEN_PIXELS := 15.0

## Road-name labels: only the big streets, only when zoomed in enough to read
## them, and spaced out so a dense city stays legible.
const ROAD_LABEL_MIN_ZOOM := 0.30
const ROAD_LABEL_SCREEN_PIXELS := 11.0
const ROAD_LABEL_MAX := 18
const ROAD_LABEL_SPACING_PX := 90.0
const ROAD_LABEL_COLOR := Color(0.74, 0.80, 0.90, 0.85)
const ROAD_LABEL_CLASSES: Array[String] = ["trunk", "primary", "secondary", "tertiary"]
const DISTRICT_AREA_COLOR := Color(0.30, 0.45, 0.80, 0.10)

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


## Re-bakes both layers for the current quality. Called on set_city() and when
## the quality changes (a rare, user-driven event), never per frame.
func _rebake_meshes() -> void:
	if _city == null:
		_building_mesh = null
		_road_mesh = null
		return
	_building_mesh = MapMeshBaker.build_buildings(_city, _quality)
	_road_mesh = MapMeshBaker.build_roads(_city, _quality)


func _draw() -> void:
	if _city == null:
		return
	var view := _view_rect
	_draw_background(view)
	_draw_meshes(view)
	_draw_district_labels(view)
	_draw_road_labels(view)


func _draw_background(view: Rect2) -> void:
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return
	draw_rect(view, BACKGROUND_COLOR)


## One draw_mesh() per baked layer replaces the per-road/per-building loops.
## The whole city mesh is submitted and the GPU clips it; per-view culling
## still applies to district labels and building_candidates().
func _draw_meshes(view: Rect2) -> void:
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return
	if _building_mesh != null and _building_mesh.get_surface_count() > 0:
		draw_mesh(_building_mesh, null)
	if _road_mesh != null and _road_mesh.get_surface_count() > 0:
		draw_mesh(_road_mesh, null)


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
		# A faint ring, not a filled disc, so roads stay readable underneath.
		var radius := float(district.get("radius", 0.0))
		if radius > 0.0:
			draw_arc(center, radius, 0.0, TAU, 48, DISTRICT_AREA_COLOR, maxf(2.0 / zoom, 0.5))
		var text := str(district["name"]).to_upper()
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var origin := center - Vector2(text_size.x * 0.5, 0.0)
		var halo := maxf(font_size * 0.06, 1.5)
		draw_string(
			font,
			origin + Vector2(halo, halo),
			text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			font_size,
			LABEL_SHADOW_COLOR
		)
		draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, LABEL_COLOR)


## Labels the major streets at their midpoint. Labels are de-duplicated by
## name and spaced in screen space, so dense downtowns stay readable; the
## whole pass only runs on camera changes, not every frame.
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
			var middle := points[points.size() / 2]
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
			var text_size := font.get_string_size(road_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			var origin := middle - Vector2(text_size.x * 0.5, -font_size * 0.35)
			draw_string(
				font,
				origin + Vector2(1.0 / zoom, 1.0 / zoom),
				road_name,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				font_size,
				LABEL_SHADOW_COLOR
			)
			draw_string(font, origin, road_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ROAD_LABEL_COLOR)
			drawn += 1
			if drawn >= ROAD_LABEL_MAX:
				return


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
