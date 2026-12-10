class_name MapRenderer
extends Node2D
## Draws a CityMapData extract in world space (metres, y down).
##
## Styles and per-feature bounding boxes are precomputed in [method set_city],
## so [method _draw] only walks the cached arrays, culls against the visible
## world rectangle and issues canvas commands. Nothing is allocated per frame
## except the small temporary arrays Godot itself needs for a draw call.

## Width in metres and colour per road class. The lookup falls back to
## "residential" for unknown classes so OSM data can never break rendering.
const ROAD_STYLES: Dictionary = {
	"motorway": {"color": Color(0.91, 0.51, 0.23), "width": 24.0},
	"trunk": {"color": Color(0.91, 0.59, 0.29), "width": 21.0},
	"primary": {"color": Color(0.91, 0.70, 0.36), "width": 17.0},
	"secondary": {"color": Color(0.85, 0.69, 0.42), "width": 14.0},
	"tertiary": {"color": Color(0.79, 0.71, 0.47), "width": 11.5},
	"residential": {"color": Color(0.56, 0.61, 0.70), "width": 8.0},
	"unclassified": {"color": Color(0.52, 0.57, 0.66), "width": 9.0},
	"living_street": {"color": Color(0.50, 0.63, 0.54), "width": 6.5},
	"service": {"color": Color(0.37, 0.42, 0.50), "width": 4.5},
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

const BACKGROUND_COLOR := Color(0.035, 0.045, 0.065)
const CASING_COLOR := Color(0.012, 0.016, 0.026)
const BUILDING_FLAT_COLOR := Color(0.095, 0.11, 0.15)
const BUILDING_OUTLINE_COLOR := Color(0.16, 0.18, 0.24)
const BUILDING_PALETTE: Array[Color] = [
	Color(0.100, 0.118, 0.160),
	Color(0.110, 0.130, 0.175),
	Color(0.120, 0.140, 0.190),
	Color(0.090, 0.106, 0.145),
]
const LABEL_COLOR := Color(0.72, 0.78, 0.90, 0.40)
const LABEL_SHADOW_COLOR := Color(0.01, 0.015, 0.03, 0.75)
const LABEL_FONT_SIZE := 36

## World rectangle currently visible; fed by CityView from the camera.
var _view_rect := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)
var _city: CityMapData = null
var _quality := 1

# Cached draw data rebuilt by set_city().
var _roads: Array[Dictionary] = []
var _road_bounds: Array[Rect2] = []
var _building_bounds: Array[Rect2] = []
var _building_colors: Array[Color] = []
var _building_valid: Array[bool] = []
var _building_index: SpatialIndex = null
var _building_radius: float = 0.0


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
	_roads.clear()
	_road_bounds.clear()
	_building_bounds.clear()
	_building_colors.clear()
	_building_valid.clear()
	if _city == null:
		return
	var buckets: Dictionary = {}
	for road in _city.roads:
		var road_class := str(road.get("class", DEFAULT_ROAD_CLASS))
		var priority := _road_priority(road_class)
		var bucket: Array = buckets.get(priority, [])
		bucket.append(road)
		buckets[priority] = bucket
	var priorities: Array = buckets.keys()
	priorities.sort()
	for priority in priorities:
		for road in buckets[priority]:
			_cache_road(road)
	_building_index = SpatialIndex.new(128.0)
	_building_radius = 0.0
	for index in range(_city.buildings.size()):
		var polygon: PackedVector2Array = _city.buildings[index]
		var polygon_bounds := _polygon_bounds(polygon)
		_building_bounds.append(polygon_bounds.grow(1.0))
		_building_colors.append(BUILDING_PALETTE[index % BUILDING_PALETTE.size()])
		# Self-intersecting or degenerate outlines make the canvas triangulation fail.
		var valid := polygon.size() >= 3 and not Geometry2D.triangulate_polygon(polygon).is_empty()
		_building_valid.append(valid)
		if valid:
			_building_index.insert(index, polygon_bounds.get_center())
			_building_radius = maxf(_building_radius, polygon_bounds.size.length() * 0.5)


func _cache_road(road: Dictionary) -> void:
	var road_class := str(road.get("class", DEFAULT_ROAD_CLASS))
	var style: Dictionary = road_style(road_class)
	var points: PackedVector2Array = road["points"]
	_roads.append({
		"points": points,
		"color": style["color"],
		"width": float(style["width"]),
		"major": is_major_road(road_class),
	})
	_road_bounds.append(_polyline_bounds(points).grow(1.0))


static func _road_priority(road_class: String) -> int:
	var index := ROAD_DRAW_ORDER.find(road_class)
	return index if index >= 0 else 0


func _draw() -> void:
	if _city == null:
		return
	var view := _view_rect
	_draw_background(view)
	_draw_buildings(view)
	_draw_roads(view)
	_draw_district_labels(view)


func _draw_background(view: Rect2) -> void:
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return
	draw_rect(view, BACKGROUND_COLOR)


func _draw_buildings(view: Rect2) -> void:
	var high_quality := _quality >= 2
	for index in building_candidates(view):
		if not _building_valid[index]:
			continue
		if not _building_bounds[index].intersects(view):
			continue
		var polygon: PackedVector2Array = _city.buildings[index]
		draw_colored_polygon(polygon, _building_colors[index] if _quality > 0 else BUILDING_FLAT_COLOR)
		if high_quality and polygon.size() >= 3:
			var outline := polygon
			outline.append(polygon[0])
			draw_polyline(outline, BUILDING_OUTLINE_COLOR, 1.0, true)


## Building indices whose bounding box may overlap `view`, via the spatial index.
func building_candidates(view: Rect2) -> Array[int]:
	if _building_index == null:
		return []
	return _building_index.query_rect(view.grow(_building_radius))


func _draw_roads(view: Rect2) -> void:
	var antialiased := _quality > 0
	if _quality > 0:
		for index in range(_roads.size()):
			if not _road_bounds[index].intersects(view):
				continue
			var road: Dictionary = _roads[index]
			if _quality == 1 and not bool(road["major"]):
				continue
			var casing_points: PackedVector2Array = road["points"]
			draw_polyline(
				casing_points,
				CASING_COLOR,
				float(road["width"]) + CASING_EXTRA_WIDTH,
				antialiased
			)
	for index in range(_roads.size()):
		if not _road_bounds[index].intersects(view):
			continue
		var road: Dictionary = _roads[index]
		var points: PackedVector2Array = road["points"]
		draw_polyline(points, road["color"], float(road["width"]), antialiased)


func _draw_district_labels(view: Rect2) -> void:
	if _city.districts.is_empty():
		return
	var font := ThemeDB.fallback_font
	if font == null:
		return
	for district in _city.districts:
		var center: Vector2 = district["center"]
		if not view.has_point(center):
			continue
		var text := str(district["name"])
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FONT_SIZE)
		var origin := center - Vector2(text_size.x * 0.5, 0.0)
		if _quality >= 2:
			draw_string(
				font,
				origin + Vector2(1.5, 1.5),
				text,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				LABEL_FONT_SIZE,
				LABEL_SHADOW_COLOR
			)
		draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FONT_SIZE, LABEL_COLOR)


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
