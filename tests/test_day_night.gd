extends RefCounted
## DayNightLayer tests: tint curve, lamp intensity, hour wrapping, night
## boundaries, layer state and lamp culling. The layer is a Node2D, so each
## test frees it but never adds it to the scene tree.

const EPSILON := 0.001


func test_tint_alpha_lowest_at_noon() -> String:
	var noon := DayNightLayer.tint_for_hour(12.0)
	if noon.a > EPSILON:
		return "expected a transparent tint at noon, got alpha %f" % noon.a
	for step in range(0, 97):
		var hour := step * 0.25
		var tint := DayNightLayer.tint_for_hour(hour)
		if tint.a < noon.a - EPSILON:
			return "tint at %02.2f is darker than at noon (%f < %f)" % [hour, tint.a, noon.a]
	return ""


func test_tint_alpha_highest_at_midnight() -> String:
	var midnight := DayNightLayer.tint_for_hour(0.0)
	if absf(midnight.a - 0.45) > 0.05:
		return "expected the midnight tint alpha near 0.45, got %f" % midnight.a
	for step in range(0, 97):
		var hour := step * 0.25
		var tint := DayNightLayer.tint_for_hour(hour)
		if tint.a > midnight.a + EPSILON:
			return "tint at %02.2f is brighter than at midnight (%f > %f)" % [hour, tint.a, midnight.a]
	return ""


func test_tint_channels_stay_valid() -> String:
	for step in range(0, 193):
		var hour := -12.0 + step * 0.25
		var tint := DayNightLayer.tint_for_hour(hour)
		for channel in [tint.r, tint.g, tint.b, tint.a]:
			if channel < -EPSILON or channel > 1.0 + EPSILON:
				return "tint at %02.2f has an out-of-range channel: %s" % [hour, tint]
	if not DayNightLayer.tint_for_hour(25.0).is_equal_approx(DayNightLayer.tint_for_hour(1.0)):
		return "tint should wrap at 24 hours"
	return ""


func test_tint_dawn_is_warm_and_dim() -> String:
	var dawn := DayNightLayer.tint_for_hour(6.5)
	var night := DayNightLayer.tint_for_hour(0.0)
	if dawn.a >= night.a:
		return "dawn should be dimmer than midnight"
	if dawn.r <= dawn.b:
		return "dawn tint should be warm (red above blue)"
	return ""


func test_lamp_intensity_peaks_at_night() -> String:
	if DayNightLayer.lamp_intensity(12.0) > EPSILON:
		return "lamps should be off at midday"
	var peak := DayNightLayer.lamp_intensity(22.0)
	if peak < 0.99:
		return "expected the lamp peak at 22:00, got %f" % peak
	for step in range(0, 97):
		var hour := step * 0.25
		if DayNightLayer.lamp_intensity(hour) > peak + EPSILON:
			return "lamp intensity at %02.2f exceeds the 22:00 peak" % hour
	if DayNightLayer.lamp_intensity(20.0) <= 0.0:
		return "lamps should be on in the evening"
	if DayNightLayer.lamp_intensity(2.0) >= peak:
		return "lamps should dim after midnight"
	return ""


func test_wrap_hour() -> String:
	var cases: Array = [
		[-1.0, 23.0], [25.0, 1.0], [24.0, 0.0], [-24.0, 0.0],
		[49.5, 1.5], [12.5, 12.5], [-0.25, 23.75],
	]
	for case in cases:
		var hour: float = case[0]
		var expected: float = case[1]
		var wrapped := DayNightLayer.wrap_hour(hour)
		if absf(wrapped - expected) > EPSILON:
			return "wrap_hour(%f) = %f, expected %f" % [hour, wrapped, expected]
	return ""


func test_is_night_boundaries() -> String:
	var cases: Array = [
		[21.999, false], [22.0, true], [23.5, true], [0.0, true],
		[5.999, true], [6.0, false], [12.0, false], [-1.0, true], [30.0, false],
	]
	for case in cases:
		var hour: float = case[0]
		var expected: bool = case[1]
		if DayNightLayer.is_night(hour) != expected:
			return "is_night(%f) should be %s" % [hour, expected]
	return ""


func test_set_hour_state() -> String:
	var layer := DayNightLayer.new()
	layer.set_hour(25.5)
	if absf(layer.hour() - 1.5) > EPSILON:
		layer.free()
		return "set_hour should wrap 25.5 to 1.5, got %f" % layer.hour()
	layer.set_hour(-0.5)
	if absf(layer.hour() - 23.5) > EPSILON:
		layer.free()
		return "set_hour should wrap -0.5 to 23.5, got %f" % layer.hour()
	layer.set_hour(23.0)
	layer.advance(2.0)
	if absf(layer.hour() - 1.0) > EPSILON:
		layer.free()
		return "advance(2) from 23:00 should reach 01:00, got %f" % layer.hour()
	layer.advance(-3.0)
	if absf(layer.hour() - 22.0) > EPSILON:
		layer.free()
		return "advance(-3) from 01:00 should reach 22:00, got %f" % layer.hour()
	layer.free()
	return ""


func test_view_rect_and_quality_state() -> String:
	var layer := DayNightLayer.new()
	var view := Rect2(10.0, 20.0, 300.0, 400.0)
	layer.set_view_rect(view)
	if layer.view_rect() != view:
		layer.free()
		return "layer did not store the view rect"
	layer.set_quality(99)
	if layer.quality() != DayNightLayer.MAX_QUALITY:
		layer.free()
		return "quality should clamp to MAX_QUALITY"
	layer.set_quality(-3)
	if layer.quality() != 0:
		layer.free()
		return "quality should clamp to 0"
	layer.set_city(null)
	if layer.get_city() != null or layer.lamp_count() != 0:
		layer.free()
		return "clearing the city should drop the cached lamps"
	layer.free()
	return ""


func test_lamp_culling_and_quality_cap() -> String:
	var city := CityMapData.generate_synthetic(3, Vector2(4000.0, 4000.0))
	var layer := DayNightLayer.new()
	layer.set_city(city)
	if layer.lamp_count() <= 0:
		layer.free()
		return "expected road-vertex lamps for a synthetic city"
	var full := Rect2(Vector2.ZERO, city.bounds.size)
	layer.set_quality(2)
	var high := layer.visible_lamps(full).size()
	if high <= 0 or high > DayNightLayer.LAMP_CAP_HIGH:
		layer.free()
		return "high quality lamp count out of range: %d" % high
	layer.set_quality(0)
	var low := layer.visible_lamps(full).size()
	if low <= 0 or low > DayNightLayer.LAMP_CAP_LOW:
		layer.free()
		return "low quality lamp count out of range: %d" % low
	if low > high:
		layer.free()
		return "low quality should not draw more lamps than high quality"
	if not layer.visible_lamps(Rect2(100000.0, 100000.0, 50.0, 50.0)).is_empty():
		layer.free()
		return "expected no lamps far outside the city"
	if not layer.visible_lamps(Rect2(Vector2.ZERO, Vector2.ZERO)).is_empty():
		layer.free()
		return "an empty view should cull every lamp"
	layer.free()
	return ""


func test_hour_bucket() -> String:
	if DayNightLayer.hour_bucket(0.0) != 0:
		return "midnight should start bucket 0"
	if DayNightLayer.hour_bucket(0.24) != 0:
		return "0.24 h should stay in bucket 0"
	if DayNightLayer.hour_bucket(0.25) != 1:
		return "0.25 h should start bucket 1"
	if DayNightLayer.hour_bucket(23.99) != 95:
		return "23.99 h should be the last bucket"
	if DayNightLayer.hour_bucket(-0.01) != 95:
		return "negative hours should wrap into the last bucket"
	if DayNightLayer.hour_bucket(24.1) != DayNightLayer.hour_bucket(0.1):
		return "hours past 24 should wrap"
	var buckets := {}
	for step in range(960):
		buckets[DayNightLayer.hour_bucket(float(step) * 0.025)] = true
	if buckets.size() != 96:
		return "expected 96 buckets in a day, got %d" % buckets.size()
	return ""


func test_circle_rim() -> String:
	var rim := DayNightLayer.circle_rim(10.0, 12)
	if rim.size() != 12:
		return "expected 12 rim points, got %d" % rim.size()
	for point in rim:
		if absf(point.length() - 10.0) > EPSILON:
			return "rim point %s is not on the 10 m circle" % point
	if not rim[0].is_equal_approx(Vector2(10.0, 0.0)):
		return "the first rim point should sit at angle 0, got %s" % rim[0]
	var collapsed := DayNightLayer.circle_rim(0.0, 12)
	for point in collapsed:
		if point != Vector2.ZERO:
			return "a zero radius should collapse to the origin"
	if DayNightLayer.circle_rim(5.0, 1).size() != 3:
		return "segments should clamp to at least 3"
	return ""


func test_glow_mesh_bakes_and_caches() -> String:
	var city := CityMapData.generate_synthetic(3, Vector2(4000.0, 4000.0))
	var layer := DayNightLayer.new()
	layer.set_city(city)
	layer.set_quality(2)
	var view := Rect2(Vector2.ZERO, city.bounds.size)
	layer.set_view_rect(view)
	layer.set_hour(23.0)
	var intensity := DayNightLayer.lamp_intensity(23.0)
	layer._rebuild_glow_mesh(view, intensity)
	if layer._glow_mesh == null:
		layer.free()
		return "expected a baked glow mesh at night"
	var arrays := layer._glow_mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var lamp_total := layer.visible_lamps(view).size()
	var expected := lamp_total * DayNightLayer.LAMP_GLOW_RATIOS.size() * DayNightLayer.GLOW_SEGMENTS * 3
	if vertices.size() != expected:
		layer.free()
		return "expected %d glow vertices for %d lamps, got %d" % [expected, lamp_total, vertices.size()]
	if colors.size() != vertices.size():
		layer.free()
		return "every glow vertex needs a colour"
	var last_ring := DayNightLayer.LAMP_GLOW_ALPHAS.size() - 1
	if DayNightLayer.glow_ring_color(0, intensity).a >= DayNightLayer.glow_ring_color(last_ring, intensity).a:
		layer.free()
		return "the outer ring should be fainter than the inner ring"
	if not DayNightLayer.glow_ring_color(0, intensity).is_equal_approx(
		Color(DayNightLayer.LAMP_COLOR, DayNightLayer.LAMP_GLOW_ALPHAS[0] * intensity)
	):
		layer.free()
		return "the first ring colour does not match the palette"
	if layer._needs_glow_rebuild(view):
		layer.free()
		return "a freshly baked mesh should be cached"
	layer.set_hour(23.2)
	if layer._needs_glow_rebuild(view):
		layer.free()
		return "an hour inside the same bucket should reuse the mesh"
	layer.set_hour(23.3)
	if not layer._needs_glow_rebuild(view):
		layer.free()
		return "crossing an hour bucket should invalidate the mesh"
	layer.set_hour(23.0)
	layer.set_view_rect(view.grow(10.0))
	if not layer._needs_glow_rebuild(view.grow(10.0)):
		layer.free()
		return "a view change should invalidate the mesh"
	layer.set_quality(1)
	if not layer._needs_glow_rebuild(view.grow(10.0)):
		layer.free()
		return "a quality change should invalidate the mesh"
	layer.set_city(CityMapData.generate_synthetic(4))
	if not layer._needs_glow_rebuild(view.grow(10.0)):
		layer.free()
		return "a city change should invalidate the mesh"
	layer.free()
	return ""
