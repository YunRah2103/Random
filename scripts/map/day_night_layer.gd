class_name DayNightLayer
extends Node2D
## Day/night tint and street-light overlay drawn above the city map.
##
## The layer lives in world space (metres, y down) under a [MapCamera], as a
## sibling of [MapRenderer] added after it and before unit/UI layers, so the
## tint darkens the map without dimming markers or the HUD:
## [codeblock]
## camera.add_child(map_renderer)
## camera.add_child(day_night_layer)
## camera.add_child(unit_layer)
## [/codeblock]
##
## Integration feeds it the clock hour ([method set_hour] or [method advance]),
## the camera's visible rectangle ([method set_view_rect]), the loaded city
## ([method set_city]) and the render quality ([method set_quality]). The tint
## curve, lamp intensity, night test and hour wrapping are static pure helpers,
## so they can be unit tested without a scene tree.
##
## Lamp glows are baked into a cached mesh keyed by the visible rectangle and a
## coarse hour bucket, so a static view costs one tint rectangle plus one mesh
## draw call instead of four circles per lamp.

const HOURS_PER_DAY := 24.0
const MAX_QUALITY := 2

## Night spans [22:00, 06:00), matching [method GameClock.is_night].
const NIGHT_START := 22.0
const NIGHT_END := 6.0

## Street lights fade in after dusk, peak at 22:00 and are out by dawn.
const LAMP_DUSK_START := 18.0
const LAMP_PEAK_HOUR := 22.0
const LAMP_DAWN_END := 6.5

## Tint colours: deep blue at night, warm amber around dawn/dusk and fully
## transparent at midday.
const TINT_NIGHT := Color(0.05, 0.08, 0.24, 0.45)
const TINT_DAWN := Color(0.95, 0.55, 0.20, 0.15)
const TINT_DAY := Color(1.0, 1.0, 1.0, 0.0)

## Piecewise-linear tint keyframes over one day. Neighbours are interpolated and
## the 24:00 entry repeats 00:00, so the curve wraps seamlessly.
const TINT_KEYFRAMES: Array[Dictionary] = [
	{"hour": 0.0, "color": TINT_NIGHT},
	{"hour": 5.0, "color": TINT_NIGHT},
	{"hour": 6.5, "color": TINT_DAWN},
	{"hour": 8.5, "color": TINT_DAY},
	{"hour": 16.5, "color": TINT_DAY},
	{"hour": 18.0, "color": TINT_DAWN},
	{"hour": 20.0, "color": TINT_NIGHT},
	{"hour": 24.0, "color": TINT_NIGHT},
]

## Lamp budget per quality level (0 low, 1 normal, 2 high).
const LAMP_CAP_LOW := 80
const LAMP_CAP_NORMAL := 160
const LAMP_CAP_HIGH := 250

## Warm glow: radius in metres and concentric falloff rings (radius ratio, alpha).
const LAMP_RADIUS := 12.0
const LAMP_COLOR := Color(1.0, 0.78, 0.38)
const LAMP_GLOW_RATIOS: Array[float] = [1.0, 0.7, 0.45, 0.22]
const LAMP_GLOW_ALPHAS: Array[float] = [0.03, 0.06, 0.12, 0.26]

## Coarse hour bucket for the baked glow cache: the alpha change inside a
## quarter hour is imperceptible, so the mesh is reused until the bucket moves.
const HOUR_BUCKET := 0.25
## Triangle-fan resolution used when baking one glow ring.
const GLOW_SEGMENTS := 12

var _hour := 12.0
var _view_rect := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)
var _city: CityMapData = null
var _quality := 1
var _lamps := PackedVector2Array()
## Bumped whenever the lamp cache changes, invalidating the baked glow mesh.
var _lamp_revision := 0
var _glow_mesh: ArrayMesh = null
var _glow_valid := false
var _glow_rims: Array[PackedVector2Array] = []
var _glow_view := Rect2()
var _glow_bucket := -1
var _glow_quality := -1
var _glow_lamp_revision := -1


## Sets the clock hour. Values outside 0-24 wrap around.
func set_hour(hour: float) -> void:
	var wrapped := wrap_hour(hour)
	if is_equal_approx(wrapped, _hour):
		return
	_hour = wrapped
	_request_redraw()


func hour() -> float:
	return _hour


## Advances the clock by [param delta_hours] (negative values rewind time).
func advance(delta_hours: float) -> void:
	if not is_finite(delta_hours) or is_zero_approx(delta_hours):
		return
	set_hour(_hour + delta_hours)


## Updates the world-space culling rectangle, normally
## [code]MapCamera.visible_world_rect()[/code].
func set_view_rect(rect: Rect2) -> void:
	if _view_rect == rect:
		return
	_view_rect = rect
	_request_redraw()


func view_rect() -> Rect2:
	return _view_rect


## Replaces the city whose road vertices become street lights. Pass null to
## clear the overlay's lamp cache.
func set_city(city: CityMapData) -> void:
	if _city == city:
		return
	_city = city
	_rebuild_lamps()
	_request_redraw()


func get_city() -> CityMapData:
	return _city


## 0 = low, 1 = normal, 2 = high; out-of-range values are clamped.
func set_quality(level: int) -> void:
	var clamped := clampi(level, 0, MAX_QUALITY)
	if clamped == _quality:
		return
	_quality = clamped
	_request_redraw()


func quality() -> int:
	return _quality


## Number of cached street-light positions, before the per-quality cap.
func lamp_count() -> int:
	return _lamps.size()


## Wraps any hour value (including negatives and values past 24) into 0..24.
static func wrap_hour(hour: float) -> float:
	if not is_finite(hour):
		return 0.0
	return fposmod(hour, HOURS_PER_DAY)


## True during the night window [22:00, 06:00).
static func is_night(hour: float) -> bool:
	var h := wrap_hour(hour)
	return h < NIGHT_END or h >= NIGHT_START


## Translucent overlay colour for an hour of day: deep blue at night, warm
## amber at dawn/dusk and transparent at midday. Alpha never leaves 0..1.
static func tint_for_hour(hour: float) -> Color:
	var h := wrap_hour(hour)
	var previous: Dictionary = TINT_KEYFRAMES[0]
	for frame in TINT_KEYFRAMES:
		var frame_hour := float(frame["hour"])
		if h <= frame_hour:
			var previous_hour := float(previous["hour"])
			var span := frame_hour - previous_hour
			var from_color: Color = previous["color"]
			if span <= 0.0:
				return from_color
			var to_color: Color = frame["color"]
			return from_color.lerp(to_color, (h - previous_hour) / span)
		previous = frame
	return TINT_NIGHT


## Street-light strength for an hour of day: 0 in daylight, ramping up after
## dusk and peaking at 22:00, then fading out towards dawn.
static func lamp_intensity(hour: float) -> float:
	var h := wrap_hour(hour)
	if h >= LAMP_DAWN_END and h <= LAMP_DUSK_START:
		return 0.0
	if h > LAMP_DUSK_START:
		return smoothstep(LAMP_DUSK_START, LAMP_PEAK_HOUR, h)
	return 1.0 - smoothstep(0.0, LAMP_DAWN_END, h)


## Maximum number of lamp glows drawn for a quality level.
static func lamp_cap(level: int) -> int:
	match clampi(level, 0, MAX_QUALITY):
		0:
			return LAMP_CAP_LOW
		1:
			return LAMP_CAP_NORMAL
		_:
			return LAMP_CAP_HIGH


## Coarse hour bucket (0..95) used to cache the baked glow mesh.
static func hour_bucket(hour: float) -> int:
	var bucket_count := int(round(HOURS_PER_DAY / HOUR_BUCKET))
	return int(floor(wrap_hour(hour) / HOUR_BUCKET)) % bucket_count


## Rim points of a circle triangle fan: [param segments] points, counter-clockwise
## from angle 0. The segment count is clamped to at least 3 and a non-positive
## radius collapses every point to the origin.
## Colour of one glow ring; ring 0 is the widest and faintest.
static func glow_ring_color(ring: int, intensity: float) -> Color:
	var index := clampi(ring, 0, LAMP_GLOW_ALPHAS.size() - 1)
	return Color(LAMP_COLOR, LAMP_GLOW_ALPHAS[index] * clampf(intensity, 0.0, 1.0))


static func circle_rim(radius: float, segments: int) -> PackedVector2Array:
	var count := maxi(segments, 3)
	var rim := PackedVector2Array()
	rim.resize(count)
	if radius <= 0.0:
		rim.fill(Vector2.ZERO)
		return rim
	for index in range(count):
		var angle := TAU * float(index) / float(count)
		rim[index] = Vector2(cos(angle), sin(angle)) * radius
	return rim


## Lamp positions inside [param view] (grown by the glow radius), evenly
## stride-sampled down to the quality cap so the whole view stays lit.
func visible_lamps(view: Rect2) -> PackedVector2Array:
	var result := PackedVector2Array()
	if _lamps.is_empty() or view.size.x <= 0.0 or view.size.y <= 0.0:
		return result
	var cull := view.grow(LAMP_RADIUS)
	var candidates := PackedInt32Array()
	for index in range(_lamps.size()):
		if cull.has_point(_lamps[index]):
			candidates.append(index)
	if candidates.is_empty():
		return result
	var count := mini(lamp_cap(_quality), candidates.size())
	var stride := float(candidates.size()) / float(count)
	result.resize(count)
	for slot in range(count):
		result[slot] = _lamps[candidates[mini(int(slot * stride), candidates.size() - 1)]]
	return result


func _draw() -> void:
	var view := _view_rect
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return
	var tint := tint_for_hour(_hour)
	if tint.a > 0.001:
		draw_rect(view, tint)
	var intensity := lamp_intensity(_hour)
	if intensity <= 0.001:
		return
	if _needs_glow_rebuild(view):
		_rebuild_glow_mesh(view, intensity)
	if _glow_mesh != null:
		draw_mesh(_glow_mesh, null)


func _needs_glow_rebuild(view: Rect2) -> bool:
	return not _glow_valid \
		or _glow_view != view \
		or _glow_bucket != hour_bucket(_hour) \
		or _glow_quality != _quality \
		or _glow_lamp_revision != _lamp_revision


## Bakes every visible lamp glow into one [ArrayMesh]; a single
## [method CanvasItem.draw_mesh] then replaces four [method CanvasItem.draw_circle]
## calls per lamp. The mesh is keyed by view rectangle, quality, lamp revision
## and hour bucket, so it is only rebuilt when one of those changes.
func _rebuild_glow_mesh(view: Rect2, intensity: float) -> void:
	_glow_valid = true
	_glow_view = view
	_glow_bucket = hour_bucket(_hour)
	_glow_quality = _quality
	_glow_lamp_revision = _lamp_revision
	_glow_mesh = null
	var lamps := visible_lamps(view)
	if lamps.is_empty():
		return
	_ensure_glow_rims()
	var ring_colors: Array[PackedColorArray] = []
	for ring in range(LAMP_GLOW_RATIOS.size()):
		var block := PackedColorArray()
		block.resize(_glow_rims[ring].size() * 3)
		block.fill(glow_ring_color(ring, intensity))
		ring_colors.append(block)
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for lamp in lamps:
		for ring in range(_glow_rims.size()):
			var rim := _glow_rims[ring]
			var segments := rim.size()
			for index in range(segments):
				var next := (index + 1) % segments
				vertices.append(Vector3(lamp.x, lamp.y, 0.0))
				vertices.append(Vector3(lamp.x + rim[index].x, lamp.y + rim[index].y, 0.0))
				vertices.append(Vector3(lamp.x + rim[next].x, lamp.y + rim[next].y, 0.0))
			colors.append_array(ring_colors[ring])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_glow_mesh = mesh


func _ensure_glow_rims() -> void:
	if not _glow_rims.is_empty():
		return
	for ring in range(LAMP_GLOW_RATIOS.size()):
		_glow_rims.append(circle_rim(LAMP_RADIUS * LAMP_GLOW_RATIOS[ring], GLOW_SEGMENTS))


func _rebuild_lamps() -> void:
	_lamp_revision += 1
	_lamps.clear()
	if _city == null:
		return
	var seen: Dictionary = {}
	for road in _city.roads:
		var points: PackedVector2Array = road.get("points", PackedVector2Array())
		for point in points:
			# Snap to a metre grid so shared road endpoints only get one lamp.
			var key := Vector2i(roundi(point.x), roundi(point.y))
			if seen.has(key):
				continue
			seen[key] = true
			_lamps.append(point)


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()
