extends RefCounted
## WeatherLayer tests: per-quality particle caps, intensity scaling, stable
## hashed seeds, wrapped drop positions, fog haze, sparse lightning and state
## setters. The layer is a Node2D, so each test frees it but never adds it to
## the scene tree.

const EPSILON := 0.001


func test_particle_counts_scale_with_intensity() -> String:
	var weathers: Array[int] = [
		TrafficSystem.Weather.RAIN,
		TrafficSystem.Weather.FOG,
		TrafficSystem.Weather.STORM,
	]
	for quality in range(WeatherLayer.MAX_QUALITY + 1):
		for weather in weathers:
			var previous := -1
			for step in range(0, 11):
				var count := WeatherLayer.particle_count(weather, step * 0.1, quality)
				if count < previous:
					return "count should not drop with intensity for weather %d at quality %d (%d < %d)" % [
						weather, quality, count, previous
					]
				previous = count
			if WeatherLayer.particle_count(weather, 0.0, quality) != 0:
				return "weather %d should draw nothing at zero intensity" % weather
			var cap := WeatherLayer.RAIN_CAPS[quality]
			if weather == TrafficSystem.Weather.FOG:
				cap = WeatherLayer.FOG_BAND_CAPS[quality]
			if WeatherLayer.particle_count(weather, 1.0, quality) > cap:
				return "weather %d exceeds its cap at quality %d" % [weather, quality]
		if WeatherLayer.particle_count(TrafficSystem.Weather.CLEAR, 1.0, quality) != 0:
			return "clear weather must draw no particles"
	if WeatherLayer.particle_count(TrafficSystem.Weather.STORM, 0.5, 2) < WeatherLayer.particle_count(TrafficSystem.Weather.RAIN, 0.5, 2):
		return "a storm should be at least as dense as rain"
	return ""


func test_particle_counts_clamp_by_quality() -> String:
	var weathers: Array[int] = [
		TrafficSystem.Weather.RAIN,
		TrafficSystem.Weather.FOG,
		TrafficSystem.Weather.STORM,
	]
	for weather in weathers:
		var low := WeatherLayer.particle_count(weather, 1.0, 0)
		var normal := WeatherLayer.particle_count(weather, 1.0, 1)
		var high := WeatherLayer.particle_count(weather, 1.0, 2)
		if low > normal or normal > high:
			return "count should not shrink with quality for weather %d: %d %d %d" % [
				weather, low, normal, high
			]
		if WeatherLayer.particle_count(weather, 1.0, -3) != low:
			return "quality below 0 should clamp to low for weather %d" % weather
		if WeatherLayer.particle_count(weather, 1.0, 9) != high:
			return "quality above MAX_QUALITY should clamp to high for weather %d" % weather
		if WeatherLayer.particle_count(weather, 2.0, 1) != WeatherLayer.particle_count(weather, 1.0, 1):
			return "intensity above 1 should clamp for weather %d" % weather
		if WeatherLayer.particle_count(weather, -1.0, 1) != 0:
			return "negative intensity should clamp to 0 for weather %d" % weather
	if WeatherLayer.particle_count(42, 1.0, 2) != 0:
		return "unknown weather should draw nothing"
	return ""


func test_drop_seeds_are_stable_and_in_range() -> String:
	var seen: Dictionary = {}
	for index in range(-8, 128):
		var value := WeatherLayer.drop_seed(index)
		if not is_finite(value) or value < 0.0 or value > 1.0:
			return "drop_seed(%d) out of range: %f" % [index, value]
		if WeatherLayer.drop_seed(index) != value:
			return "drop_seed(%d) is not stable" % index
	for index in range(64):
		var value := WeatherLayer.drop_seed(index)
		if seen.has(value):
			return "drop_seed collides for indices %d and %d" % [seen[value], index]
		seen[value] = index
	return ""


func test_drop_positions_stay_inside_view() -> String:
	var view := Rect2(120.0, -40.0, 900.0, 500.0)
	for index in range(12):
		var value := WeatherLayer.drop_seed(index)
		for step in range(121):
			var time := -5.0 + step * 0.37
			var drop := WeatherLayer.drop_position(value, view, time, 240.0)
			if drop.x < view.position.x - EPSILON or drop.x > view.end.x + EPSILON:
				return "drop x %f left the view at time %f" % [drop.x, time]
			if drop.y < view.position.y - EPSILON or drop.y > view.end.y + EPSILON:
				return "drop y %f left the view at time %f" % [drop.y, time]
	var speed := 240.0
	var period := view.size.y / speed
	var first := WeatherLayer.drop_position(0.37, view, 0.0, speed)
	var wrapped := WeatherLayer.drop_position(0.37, view, period, speed)
	if absf(first.y - wrapped.y) > EPSILON:
		return "drop y should wrap after one view height of fall (%f vs %f)" % [first.y, wrapped.y]
	var empty := Rect2(10.0, 20.0, 0.0, 0.0)
	if WeatherLayer.drop_position(0.5, empty, 1.0, 10.0) != empty.position:
		return "a degenerate view should collapse to its origin"
	return ""


func test_fog_alpha_clear_and_intensity() -> String:
	for step in range(0, 11):
		if WeatherLayer.fog_alpha(TrafficSystem.Weather.CLEAR, step * 0.1) != 0.0:
			return "clear weather must have no fog haze"
	var weathers: Array[int] = [
		TrafficSystem.Weather.RAIN,
		TrafficSystem.Weather.FOG,
		TrafficSystem.Weather.STORM,
	]
	for weather in weathers:
		var previous := -1.0
		for step in range(0, 11):
			var alpha := WeatherLayer.fog_alpha(weather, step * 0.1)
			if alpha < -EPSILON or alpha > 1.0 + EPSILON:
				return "fog alpha out of range for weather %d: %f" % [weather, alpha]
			if alpha < previous - EPSILON:
				return "fog alpha should rise with intensity for weather %d (%f < %f)" % [
					weather, alpha, previous
				]
			previous = alpha
	if WeatherLayer.fog_alpha(TrafficSystem.Weather.FOG, 1.0) <= WeatherLayer.fog_alpha(TrafficSystem.Weather.RAIN, 1.0):
		return "fog should be denser than rain haze"
	if not is_equal_approx(WeatherLayer.fog_alpha(TrafficSystem.Weather.FOG, 5.0), WeatherLayer.fog_alpha(TrafficSystem.Weather.FOG, 1.0)):
		return "fog alpha should clamp intensity"
	return ""


func test_lightning_alpha_sparse_spikes() -> String:
	var spikes := 0
	var samples := 0
	var peak := 0.0
	for seed_value in [0.0, 0.3, 0.85]:
		for step in range(3000):
			var time := step * 0.01
			var alpha := WeatherLayer.lightning_alpha(time, seed_value)
			if alpha < -EPSILON or alpha > 1.0 + EPSILON:
				return "lightning alpha out of range: %f" % alpha
			if alpha > 0.0001:
				spikes += 1
			peak = maxf(peak, alpha)
			samples += 1
		var repeated := WeatherLayer.lightning_alpha(1.234, seed_value)
		if repeated != WeatherLayer.lightning_alpha(1.234, seed_value):
			return "lightning_alpha should be deterministic"
	if peak < 0.5:
		return "expected a bright lightning spike, peak was %f" % peak
	if spikes <= 0:
		return "expected some lightning activity"
	var ratio := float(spikes) / float(samples)
	if ratio > 0.15:
		return "lightning should be brief, lit %.1f%% of the time" % (ratio * 100.0)
	return ""


func test_is_precipitating_flags() -> String:
	if WeatherLayer.is_precipitating(TrafficSystem.Weather.CLEAR):
		return "clear is not precipitation"
	if WeatherLayer.is_precipitating(TrafficSystem.Weather.FOG):
		return "fog is not precipitation"
	if not WeatherLayer.is_precipitating(TrafficSystem.Weather.RAIN):
		return "rain is precipitation"
	if not WeatherLayer.is_precipitating(TrafficSystem.Weather.STORM):
		return "storm is precipitation"
	return ""


func test_state_setters() -> String:
	var layer := WeatherLayer.new()
	layer.set_weather(TrafficSystem.Weather.RAIN, 0.5)
	if layer.weather() != TrafficSystem.Weather.RAIN or absf(layer.intensity() - 0.5) > EPSILON:
		layer.free()
		return "set_weather did not store rain at half intensity"
	layer.set_weather(99, 3.0)
	if layer.weather() != TrafficSystem.Weather.STORM or absf(layer.intensity() - 1.0) > EPSILON:
		layer.free()
		return "set_weather should clamp weather and intensity"
	layer.set_weather(-4, -1.0)
	if layer.weather() != TrafficSystem.Weather.CLEAR or absf(layer.intensity()) > EPSILON:
		layer.free()
		return "set_weather should clamp negatives to clear"
	layer.set_quality(99)
	if layer.quality() != WeatherLayer.MAX_QUALITY:
		layer.free()
		return "quality should clamp to MAX_QUALITY"
	layer.set_quality(-2)
	if layer.quality() != 0:
		layer.free()
		return "quality should clamp to 0"
	var view := Rect2(5.0, 6.0, 700.0, 400.0)
	layer.set_view_rect(view)
	if layer.view_rect() != view:
		layer.free()
		return "layer did not store the view rect"
	var before := layer.time()
	layer.advance(0.75)
	if absf(layer.time() - (before + 0.75)) > EPSILON:
		layer.free()
		return "advance should accumulate the delta"
	layer.advance(-0.25)
	if absf(layer.time() - (before + 0.5)) > EPSILON:
		layer.free()
		return "advance should accept negative deltas"
	layer.advance(0.0)
	if absf(layer.time() - (before + 0.5)) > EPSILON:
		layer.free()
		return "advance(0) should be a no-op"
	layer.advance(NAN)
	if absf(layer.time() - (before + 0.5)) > EPSILON:
		layer.free()
		return "advance should ignore non-finite deltas"
	layer.free()
	return ""
