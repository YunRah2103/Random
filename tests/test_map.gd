extends RefCounted
## Map module tests: camera transforms/clamping, road styling and the bundled
## Berlin extract. Each test returns "" on success or a failure message.

const CITY_PATH := "res://data/city/berlin-mitte.json"
const EPSILON := 0.001


## The shift's first view must be a readable working zoom, not the whole-city
## speck, while still respecting the fitted overview as the minimum zoom.
func test_focus_readable_zooms_in() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2500.0, 2500.0), Vector2(480.0, 900.0))
	var fit := camera.zoom_level()
	camera.focus_readable(0.45)
	if camera.zoom_level() <= fit:
		camera.free()
		return "focus_readable should zoom in from the fitted overview"
	if camera.zoom_level() < camera.min_zoom() - EPSILON:
		camera.free()
		return "focus_readable must not zoom out past the fit level"
	var centre := camera.screen_to_world(Vector2(240.0, 450.0))
	if centre.distance_to(Vector2(1250.0, 1250.0)) > 1.0:
		camera.free()
		return "focus_readable should centre on the city, got %s" % centre
	var zoomed := camera.zoom_level()
	camera.focus_readable(0.1)
	if camera.zoom_level() > zoomed + EPSILON:
		camera.free()
		return "a smaller target must not zoom back out"
	camera.free()
	return ""


func test_camera_transform_round_trip() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2500.0, 2500.0), Vector2(1280.0, 720.0))
	var samples: Array[Vector2] = [
		Vector2.ZERO,
		Vector2(1250.0, 1250.0),
		Vector2(2500.0, 2500.0),
		Vector2(321.5, 1999.9),
	]
	for world in samples:
		var back := camera.screen_to_world(camera.world_to_screen(world))
		if not back.is_equal_approx(world):
			camera.free()
			return "round trip failed for %s (got %s)" % [world, back]
	camera.zoom_at(Vector2(400.0, 300.0), 2.5)
	camera.pan(Vector2(-75.0, 40.0))
	for world in samples:
		var back_after := camera.screen_to_world(camera.world_to_screen(world))
		if not back_after.is_equal_approx(world):
			camera.free()
			return "round trip failed after zoom/pan for %s (got %s)" % [world, back_after]
	camera.free()
	return ""


func test_camera_zoom_clamping() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2500.0, 2500.0), Vector2(1280.0, 720.0))
	var anchor := Vector2(640.0, 360.0)
	var world_anchor := camera.screen_to_world(anchor)
	camera.zoom_at(anchor, 100000.0)
	if camera.zoom_level() > MapCamera.MAX_ZOOM + EPSILON:
		var over := "zoom exceeded MAX_ZOOM: %f" % camera.zoom_level()
		camera.free()
		return over
	var anchored := camera.world_to_screen(world_anchor)
	if not anchored.is_equal_approx(anchor):
		camera.free()
		return "zoom anchor drifted from %s to %s" % [anchor, anchored]
	camera.zoom_at(anchor, 0.0000001)
	if camera.zoom_level() < MapCamera.MIN_ZOOM - EPSILON:
		var under := "zoom went below MIN_ZOOM: %f" % camera.zoom_level()
		camera.free()
		return under
	if camera.zoom_level() < camera.min_zoom() - EPSILON:
		var below_fit := "zoom went below the fit level: %f < %f" % [
			camera.zoom_level(), camera.min_zoom()
		]
		camera.free()
		return below_fit
	camera.free()
	return ""


func test_camera_clamps_pan_to_bounds() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2500.0, 2500.0), Vector2(800.0, 600.0))
	camera.zoom_at(Vector2(400.0, 300.0), 2.0)
	camera.pan(Vector2(100000.0, 100000.0))
	var view := camera.visible_world_rect()
	if view.position.x < -EPSILON or view.position.y < -EPSILON:
		camera.free()
		return "pan allowed the view before the city origin: %s" % view
	if view.end.x > 2500.0 + EPSILON or view.end.y > 2500.0 + EPSILON:
		camera.free()
		return "pan allowed the view past the city end: %s" % view
	camera.pan(Vector2(-200000.0, -200000.0))
	view = camera.visible_world_rect()
	if view.position.x < -EPSILON or view.position.y < -EPSILON:
		camera.free()
		return "negative pan allowed the view before the city origin: %s" % view
	if view.end.x > 2500.0 + EPSILON or view.end.y > 2500.0 + EPSILON:
		camera.free()
		return "negative pan allowed the view past the city end: %s" % view
	camera.free()
	return ""


func test_road_style_lookup() -> String:
	var primary := MapRenderer.road_style("primary")
	var service := MapRenderer.road_style("service")
	if float(primary["width"]) <= float(service["width"]):
		return "primary roads should be wider than service roads"
	if primary["color"] == service["color"]:
		return "road classes should have distinct colours"
	var fallback := MapRenderer.road_style("hovercraft")
	var residential := MapRenderer.road_style("residential")
	if fallback["color"] != residential["color"]:
		return "unknown classes should fall back to the residential colour"
	if float(fallback["width"]) != float(residential["width"]):
		return "unknown classes should fall back to the residential width"
	if not MapRenderer.is_major_road("motorway") or MapRenderer.is_major_road("service"):
		return "major road classification is wrong"
	for road_class in MapRenderer.ROAD_STYLES:
		var style: Dictionary = MapRenderer.ROAD_STYLES[road_class]
		if float(style["width"]) <= 0.0:
			return "road class '%s' has no width" % road_class
	return ""


func test_renderer_accepts_city() -> String:
	var city := CityMapData.load_from_file(CITY_PATH)
	if city == null:
		return "could not load city for the renderer test"
	var renderer := MapRenderer.new()
	renderer.set_city(city)
	if renderer.get_city() != city:
		renderer.free()
		return "renderer did not keep the city reference"
	renderer.set_quality(2)
	if renderer.quality() != 2:
		renderer.free()
		return "renderer did not store the quality level"
	renderer.set_quality(99)
	if renderer.quality() != MapRenderer.MAX_QUALITY:
		renderer.free()
		return "quality should clamp to MAX_QUALITY"
	var view := Rect2(100.0, 200.0, 300.0, 400.0)
	renderer.set_view_rect(view)
	if renderer.view_rect() != view:
		renderer.free()
		return "renderer did not store the view rect"
	renderer.free()
	return ""


func test_load_bundled_city() -> String:
	if not FileAccess.file_exists(CITY_PATH):
		return "missing bundled city extract %s" % CITY_PATH
	var city := CityMapData.load_from_file(CITY_PATH)
	if city == null:
		return "could not parse %s" % CITY_PATH
	if city.roads.is_empty():
		return "extract has no roads"
	if city.buildings.is_empty():
		return "extract has no buildings"
	if city.bounds.size.x <= 0.0 or city.bounds.size.y <= 0.0:
		return "extract bounds are empty: %s" % city.bounds
	for road in city.roads:
		var points: PackedVector2Array = road["points"]
		if points.size() < 2:
			return "road '%s' has fewer than two points" % road["name"]
		if not MapRenderer.ROAD_STYLES.has(road["class"]):
			return "unknown road class '%s'" % road["class"]
	for district in city.districts:
		if str(district["name"]).is_empty():
			return "district without a name"
	return ""
