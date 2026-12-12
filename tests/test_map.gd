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


## The optional water/park layers survive a parse -> serialise round trip.
func test_city_round_trip_with_areas_and_rivers() -> String:
	var city := CityMapData.generate_synthetic(3, Vector2(600.0, 500.0))
	if city.areas.is_empty():
		return "the synthetic city should include areas"
	if city.rivers.is_empty():
		return "the synthetic city should include a river"
	var restored := CityMapData.from_dict(city.to_dict())
	if restored.areas.size() != city.areas.size():
		return "areas changed on round trip: %d vs %d" % [restored.areas.size(), city.areas.size()]
	if restored.rivers.size() != city.rivers.size():
		return "rivers changed on round trip: %d vs %d" % [restored.rivers.size(), city.rivers.size()]
	if str(restored.areas[0]["kind"]) != str(city.areas[0]["kind"]):
		return "area kind changed on round trip"
	if not restored.rivers[0]["points"][0].is_equal_approx(city.rivers[0]["points"][0]):
		return "river geometry changed on round trip"
	if not is_equal_approx(float(restored.rivers[0]["width"]), float(city.rivers[0]["width"])):
		return "river width changed on round trip"
	return ""


## Older extracts have no areas/rivers; they must parse and stay lean.
func test_legacy_city_without_optional_layers() -> String:
	var legacy := CityMapData.from_dict({
		"id": "legacy",
		"display_name": "Legacy",
		"bounds": {"x": 0, "y": 0, "w": 100, "h": 100},
		"roads": [],
		"buildings": [],
		"districts": [],
	})
	if not legacy.areas.is_empty() or not legacy.rivers.is_empty():
		return "a legacy extract should parse with empty optional layers"
	var payload := legacy.to_dict()
	if payload.has("areas") or payload.has("rivers"):
		return "an extract without optional layers should not serialise them"
	return ""


func test_area_style_lookup() -> String:
	var water := MapRenderer.area_style("water")
	var park := MapRenderer.area_style("park")
	if water["color"] == park["color"]:
		return "water and park should have distinct colours"
	if MapRenderer.area_style("hovercraft") != MapRenderer.area_style(MapRenderer.DEFAULT_AREA_KIND):
		return "unknown area kinds should fall back to the default style"
	return ""


## The map must read in layers: background darkest, then buildings, minor
## roads and finally arterial roads. A regression that flattens the palette
## (the "ugly blob" complaint) fails here instead of only in a screenshot.
func test_cartography_luminance_hierarchy() -> String:
	var background := MapRenderer.relative_luminance(MapRenderer.BACKGROUND_COLOR)
	var building := MapRenderer.relative_luminance(MapRenderer.BUILDING_FLAT_COLOR)
	var minor := MapRenderer.relative_luminance(MapRenderer.road_style("residential")["color"])
	var tertiary := MapRenderer.relative_luminance(MapRenderer.road_style("tertiary")["color"])
	var primary := MapRenderer.relative_luminance(MapRenderer.road_style("primary")["color"])
	var motorway := MapRenderer.relative_luminance(MapRenderer.road_style("motorway")["color"])
	if not (background < building):
		return "buildings should be brighter than the background (%f vs %f)" % [building, background]
	if not (building < minor):
		return "minor roads should be brighter than buildings (%f vs %f)" % [minor, building]
	if not (minor < tertiary and tertiary < primary and primary < motorway):
		return "road classes should brighten with importance: %f %f %f %f" % [minor, tertiary, primary, motorway]
	if motorway - background < 0.25:
		return "the arterial network should stand well clear of the background, contrast %f" % (motorway - background)
	var water := MapRenderer.relative_luminance(MapRenderer.area_style("water")["color"])
	var park := MapRenderer.relative_luminance(MapRenderer.area_style("park")["color"])
	if water <= park:
		return "water should read brighter than green areas (%f vs %f)" % [water, park]
	return ""


## River labels sit at the halfway point of the course, by length.
func test_polyline_midpoint() -> String:
	var line := PackedVector2Array([Vector2.ZERO, Vector2(100.0, 0.0)])
	if not MapRenderer._polyline_midpoint(line).is_equal_approx(Vector2(50.0, 0.0)):
		return "midpoint of a straight line should be its centre, got %s" % MapRenderer._polyline_midpoint(line)
	var bent := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(10.0, 0.0), Vector2(10.0, 10.0), Vector2(20.0, 10.0),
	])
	if not MapRenderer._polyline_midpoint(bent).is_equal_approx(Vector2(10.0, 5.0)):
		return "midpoint should walk by length, got %s" % MapRenderer._polyline_midpoint(bent)
	if not MapRenderer._polyline_midpoint(PackedVector2Array()).is_equal_approx(Vector2.ZERO):
		return "an empty polyline has no midpoint"
	var single := PackedVector2Array([Vector2(4.0, 7.0)])
	if not MapRenderer._polyline_midpoint(single).is_equal_approx(Vector2(4.0, 7.0)):
		return "a single point is its own midpoint"
	return ""


## Software rasterisers get normal quality; real GPUs get the full detail.
func test_quality_for_adapter() -> String:
	if MapRenderer.quality_for_adapter("llvmpipe (LLVM 21.1.8, 256 bits)") != 1:
		return "llvmpipe should select normal quality"
	if MapRenderer.quality_for_adapter("SwiftShader") != 1:
		return "SwiftShader should select normal quality"
	if MapRenderer.quality_for_adapter("Software Rasterizer") != 1:
		return "generic software renderers should select normal quality"
	if MapRenderer.quality_for_adapter("NVIDIA GeForce RTX 3060") != MapRenderer.MAX_QUALITY:
		return "a hardware GPU should keep full quality"
	if MapRenderer.quality_for_adapter("") != MapRenderer.MAX_QUALITY:
		return "an unknown adapter should keep full quality"
	return ""
