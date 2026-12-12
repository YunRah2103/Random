class_name MapMeshBaker
extends RefCounted
## Bakes a [CityMapData] extract into a few merged [ArrayMesh]es.
##
## A real extract has thousands of roads and buildings. Drawn as individual
## canvas commands that costs tens of milliseconds per frame even when nothing
## changes; baking the same geometry into one mesh per layer turns the replay
## into two [method CanvasItem.draw_mesh] commands and lets the GPU rasterise
## the triangles instead.
##
## Every builder is static and side-effect free: it only reads the city and
## returns an [ArrayMesh] with one triangle surface (or an empty mesh with no
## surfaces when there is nothing to bake). Style tables mirror [MapRenderer]'s
## so the baked map keeps the same look; a test keeps the copies in sync.

const DEFAULT_ROAD_CLASS := "residential"
const MAJOR_ROAD_CLASSES: Array[String] = ["motorway", "trunk", "primary", "secondary", "tertiary"]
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

## Width in metres and colour per road class. Mirrors MapRenderer.ROAD_STYLES.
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

const CASING_COLOR := Color(0.008, 0.012, 0.020)
const CASING_EXTRA_WIDTH := 3.0

## Optional cartography area styles, mirrored by MapRenderer. Water and green
## areas are baked into their own meshes so they draw under buildings/roads.
const AREA_STYLES: Dictionary = {
	"water": {"color": Color(0.060, 0.220, 0.320), "outline": Color(0.100, 0.340, 0.450)},
	"park": {"color": Color(0.075, 0.220, 0.140), "outline": Color(0.120, 0.330, 0.200)},
	"garden": {"color": Color(0.090, 0.245, 0.155), "outline": Color(0.140, 0.360, 0.220)},
	"grass": {"color": Color(0.065, 0.200, 0.125), "outline": Color(0.105, 0.300, 0.180)},
	"forest": {"color": Color(0.050, 0.170, 0.100), "outline": Color(0.085, 0.265, 0.155)},
	"meadow": {"color": Color(0.105, 0.225, 0.130), "outline": Color(0.150, 0.315, 0.180)},
}
const DEFAULT_AREA_KIND := "park"
## Kinds drawn on the green layer; every other known kind is water.
const PARK_AREA_KINDS: Array[String] = ["park", "garden", "grass", "forest", "meadow"]
const RIVER_BANK_COLOR := Color(0.085, 0.290, 0.400)
const RIVER_COLOR := Color(0.060, 0.220, 0.320)
const RIVER_BANK_EXTRA_WIDTH := 6.0

const BUILDING_FLAT_COLOR := Color(0.082, 0.102, 0.145)
const BUILDING_OUTLINE_COLOR := Color(0.14, 0.18, 0.24)
const BUILDING_PALETTE: Array[Color] = [
	Color(0.086, 0.106, 0.150),
	Color(0.094, 0.118, 0.160),
	Color(0.076, 0.096, 0.138),
	Color(0.102, 0.128, 0.172),
]
const BUILDING_OUTLINE_WIDTH := 1.0

## Triangles with a smaller area than this are treated as degenerate.
const MIN_TRIANGLE_AREA := 0.0001


## Style for an OSM road class; unknown classes use the residential style.
static func road_style(road_class: String) -> Dictionary:
	return ROAD_STYLES.get(road_class, ROAD_STYLES[DEFAULT_ROAD_CLASS])


static func is_major_road(road_class: String) -> bool:
	return MAJOR_ROAD_CLASSES.has(road_class)


## Style for a cartography area kind; unknown kinds use the park style.
static func area_style(kind: String) -> Dictionary:
	return AREA_STYLES.get(kind, AREA_STYLES[DEFAULT_AREA_KIND])


## True when an area kind belongs on the green (park/forest/grass) layer.
static func is_park_kind(kind: String) -> bool:
	return PARK_AREA_KINDS.has(kind)


## Bakes every green area polygon into one surface. Quality 0 keeps a single
## flat tone, quality 2 adds a thin outline around each polygon.
static func build_parks(city: CityMapData, quality: int = 1) -> ArrayMesh:
	return _build_area_layer(city, quality, true)


## Bakes water polygons and widened river centrelines into one surface. Rivers
## get a darker bank quad underneath the water fill so they read as a channel.
static func build_water(city: CityMapData, quality: int = 1) -> ArrayMesh:
	var vertices: Array[Vector2] = []
	var colors: Array[Color] = []
	if city != null:
		var outlined := quality >= 2
		for river in city.rivers:
			var points: PackedVector2Array = river.get("points", PackedVector2Array())
			var width := maxf(float(river.get("width", 30.0)), 1.0)
			_append_road(vertices, colors, points, width + RIVER_BANK_EXTRA_WIDTH, RIVER_BANK_COLOR)
		for river in city.rivers:
			var points: PackedVector2Array = river.get("points", PackedVector2Array())
			var width := maxf(float(river.get("width", 30.0)), 1.0)
			_append_road(vertices, colors, points, width, RIVER_COLOR)
		_append_area_polygons(city, vertices, colors, outlined, false)
	return _to_mesh(vertices, colors)


static func _build_area_layer(city: CityMapData, quality: int, parks: bool) -> ArrayMesh:
	var vertices: Array[Vector2] = []
	var colors: Array[Color] = []
	if city != null:
		var outlined := quality >= 2
		_append_area_polygons(city, vertices, colors, outlined, parks)
	return _to_mesh(vertices, colors)


## Appends the filled (and optionally outlined) area polygons of one layer.
static func _append_area_polygons(
		city: CityMapData,
		vertices: Array[Vector2],
		colors: Array[Color],
		outlined: bool,
		parks: bool
) -> void:
	for area in city.areas:
		var kind := str(area.get("kind", DEFAULT_AREA_KIND))
		if is_park_kind(kind) != parks:
			continue
		var polygon: PackedVector2Array = area.get("points", PackedVector2Array())
		var triangles := polygon_triangles(polygon)
		if triangles.is_empty():
			continue
		var style := area_style(kind)
		var fill: Color = style["color"]
		for corner in range(0, triangles.size(), 3):
			_append_triangle(
				vertices, colors,
				polygon[triangles[corner]],
				polygon[triangles[corner + 1]],
				polygon[triangles[corner + 2]],
				fill
			)
		if outlined:
			var outline: Color = style["outline"]
			for index in polygon.size():
				_append_quad(vertices, colors, road_quad(polygon[index], polygon[(index + 1) % polygon.size()], 1.5), outline)


## Bakes every valid building polygon into one surface with per-vertex colours
## from [constant BUILDING_PALETTE]. Self-intersecting or degenerate outlines
## are skipped. [param quality] mirrors [MapRenderer]'s levels: 0 uses a single
## flat colour, 2 also bakes a thin outline around every building.
static func build_buildings(city: CityMapData, quality: int = 1) -> ArrayMesh:
	var vertices: Array[Vector2] = []
	var colors: Array[Color] = []
	if city != null:
		var flat := quality <= 0
		var outlined := quality >= 2
		for index in range(city.buildings.size()):
			var polygon: PackedVector2Array = city.buildings[index]
			var triangles := polygon_triangles(polygon)
			if triangles.is_empty():
				continue
			var palette_color := BUILDING_PALETTE[index % BUILDING_PALETTE.size()]
			var color: Color = BUILDING_FLAT_COLOR if flat else palette_color
			for corner in range(0, triangles.size(), 3):
				_append_triangle(
					vertices,
					colors,
					polygon[triangles[corner]],
					polygon[triangles[corner + 1]],
					polygon[triangles[corner + 2]],
					color
				)
			if outlined:
				_append_outline(vertices, colors, polygon)
	return _to_mesh(vertices, colors)


## Bakes every road segment into one surface. Each segment becomes a quad of
## the road's width coloured by class. A wider dark casing is appended first
## for major roads (for every road at [param quality] 2) so it renders
## underneath the road fill, matching the renderer's painting order.
static func build_roads(city: CityMapData, quality: int = 1) -> ArrayMesh:
	var vertices: Array[Vector2] = []
	var colors: Array[Color] = []
	if city != null:
		var ordered := _ordered_roads(city.roads)
		var casing_level := clampi(quality, 0, 2)
		if casing_level > 0:
			for road in ordered:
				var road_class := str(road.get("class", DEFAULT_ROAD_CLASS))
				if casing_level == 1 and not is_major_road(road_class):
					continue
				var style := road_style(road_class)
				var points: PackedVector2Array = road["points"]
				_append_road(vertices, colors, points, float(style["width"]) + CASING_EXTRA_WIDTH, CASING_COLOR)
		for road in ordered:
			var road_class := str(road.get("class", DEFAULT_ROAD_CLASS))
			var style := road_style(road_class)
			var points: PackedVector2Array = road["points"]
			_append_road(vertices, colors, points, float(style["width"]), style["color"])
		# A thin brighter median on major roads at high quality makes the
		# hierarchy legible from the default play zoom.
		if casing_level >= 2:
			for road in ordered:
				var road_class := str(road.get("class", DEFAULT_ROAD_CLASS))
				if not is_major_road(road_class):
					continue
				var style := road_style(road_class)
				var points: PackedVector2Array = road["points"]
				var colour: Color = style["color"]
				_append_road(
					vertices,
					colors,
					points,
					maxf(float(style["width"]) * 0.16, 0.9),
					colour.lightened(0.38)
				)
	return _to_mesh(vertices, colors)


## Four corners of a road segment quad, ordered along the segment:
## [code][a + n, b + n, b - n, a - n][/code] where n is half the width.
## Returns an empty array for a zero-length segment or a non-positive width.
static func road_quad(a: Vector2, b: Vector2, width: float) -> PackedVector2Array:
	var delta := b - a
	if width <= 0.0 or delta.length_squared() <= 0.000001:
		return PackedVector2Array()
	var normal := Vector2(-delta.y, delta.x).normalized() * (width * 0.5)
	return PackedVector2Array([a + normal, b + normal, b - normal, a - normal])


## Triangulates a closed polygon and drops degenerate triangles.
## Returns an empty array when the polygon cannot be triangulated (fewer than
## three points, self-intersecting, or all triangles collapsed to zero area).
static func polygon_triangles(polygon: PackedVector2Array) -> PackedInt32Array:
	var result := PackedInt32Array()
	if polygon.size() < 3:
		return result
	var raw := Geometry2D.triangulate_polygon(polygon)
	if raw.is_empty() or not _is_simple(polygon):
		return result
	for index in range(0, raw.size() - 2, 3):
		var a := polygon[raw[index]]
		var b := polygon[raw[index + 1]]
		var c := polygon[raw[index + 2]]
		if absf((b - a).cross(c - a)) <= MIN_TRIANGLE_AREA:
			continue
		result.append(raw[index])
		result.append(raw[index + 1])
		result.append(raw[index + 2])
	return result


## Number of triangles stored in [param mesh], across all its surfaces.
static func count_triangles(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for surface in range(mesh.get_surface_count()):
		if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var indices := mesh.surface_get_array_index_len(surface)
		if indices > 0:
			total += floori(indices / 3.0)
		else:
			total += floori(mesh.surface_get_array_len(surface) / 3.0)
	return total


## True when no two non-adjacent edges of the polygon cross or touch away from
## a shared endpoint. Zero-length edges (repeated points) are ignored.
static func _is_simple(polygon: PackedVector2Array) -> bool:
	var count := polygon.size()
	for i in count:
		var a1 := polygon[i]
		var a2 := polygon[(i + 1) % count]
		if a1.is_equal_approx(a2):
			continue
		for j in range(i + 1, count):
			if (j + 1) % count == i or j == (i + 1) % count:
				continue
			var b1 := polygon[j]
			var b2 := polygon[(j + 1) % count]
			if b1.is_equal_approx(b2):
				continue
			var hit: Variant = Geometry2D.segment_intersects_segment(a1, a2, b1, b2)
			if hit == null:
				continue
			var point: Vector2 = hit
			if point.is_equal_approx(a1) or point.is_equal_approx(a2) \
					or point.is_equal_approx(b1) or point.is_equal_approx(b2):
				continue
			return false
	return true


## Roads sorted minor-first so major roads stay readable on top. The sort is
## stable (bucketed by priority) so bakes are deterministic.
static func _ordered_roads(roads: Array[Dictionary]) -> Array[Dictionary]:
	var buckets: Dictionary = {}
	for road in roads:
		var priority := _road_priority(str(road.get("class", DEFAULT_ROAD_CLASS)))
		var bucket: Array = buckets.get(priority, [])
		bucket.append(road)
		buckets[priority] = bucket
	var ordered: Array[Dictionary] = []
	var priorities: Array = buckets.keys()
	priorities.sort()
	for priority in priorities:
		var bucket: Array = buckets[priority]
		for road in bucket:
			ordered.append(road)
	return ordered


static func _road_priority(road_class: String) -> int:
	var index := ROAD_DRAW_ORDER.find(road_class)
	return index if index >= 0 else 0


static func _append_road(
		vertices: Array[Vector2],
		colors: Array[Color],
		points: PackedVector2Array,
		width: float,
		color: Color
) -> void:
	if points.size() < 2 or width <= 0.0:
		return
	var half := width * 0.5
	for index in range(points.size() - 1):
		var a := points[index]
		var b := points[index + 1]
		var delta := b - a
		if delta.length_squared() <= 0.000001:
			continue
		var direction := delta.normalized()
		# Extend both ends by half a width so consecutive segment quads overlap
		# at the join instead of leaving a wedge-shaped gap.
		_append_quad(
			vertices,
			colors,
			road_quad(a - direction * half, b + direction * half, width),
			color
		)


static func _append_outline(
		vertices: Array[Vector2],
		colors: Array[Color],
		polygon: PackedVector2Array
) -> void:
	var count := polygon.size()
	if count < 2:
		return
	for index in count:
		var a := polygon[index]
		var b := polygon[(index + 1) % count]
		_append_quad(vertices, colors, road_quad(a, b, BUILDING_OUTLINE_WIDTH), BUILDING_OUTLINE_COLOR)


static func _append_quad(
		vertices: Array[Vector2],
		colors: Array[Color],
		quad: PackedVector2Array,
		color: Color
) -> void:
	if quad.size() != 4:
		return
	_append_triangle(vertices, colors, quad[0], quad[1], quad[2], color)
	_append_triangle(vertices, colors, quad[0], quad[2], quad[3], color)


static func _append_triangle(
		vertices: Array[Vector2],
		colors: Array[Color],
		a: Vector2,
		b: Vector2,
		c: Vector2,
		color: Color
) -> void:
	if absf((b - a).cross(c - a)) <= MIN_TRIANGLE_AREA:
		return
	vertices.append(a)
	vertices.append(b)
	vertices.append(c)
	colors.append(color)
	colors.append(color)
	colors.append(color)


## Commits the accumulated 2D triangles as one surface. Canvas items consume
## PackedVector2Array vertices natively, so no Vector3 padding is needed.
static func _to_mesh(vertices: Array[Vector2], colors: Array[Color]) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if vertices.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector2Array(vertices)
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(colors)
	mesh.add_surface_from_arrays(
		Mesh.PRIMITIVE_TRIANGLES,
		arrays,
		[],
		{},
		Mesh.ARRAY_FLAG_USE_2D_VERTICES
	)
	return mesh
