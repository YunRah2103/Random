extends RefCounted


func _simulate(system: TrafficSystem, minutes: float, hour: int, is_weekend: bool = false, step: float = 15.0) -> void:
	var remaining := minutes
	while remaining > 0.0:
		var slice := minf(step, remaining)
		system.update(slice, hour, is_weekend)
		remaining -= slice


func _same_state(first: TrafficSystem, second: TrafficSystem) -> bool:
	if first.weather != second.weather:
		return false
	if not is_equal_approx(first.weather_intensity, second.weather_intensity):
		return false
	for road_class in TrafficSystem.ROAD_CLASSES:
		if not is_equal_approx(first.congestion_for(road_class), second.congestion_for(road_class)):
			return false
	var a := first.to_dict()
	var b := second.to_dict()
	if int(a["rng_seed"]) != int(b["rng_seed"]) or int(a["rng_state"]) != int(b["rng_state"]):
		return false
	for key in ["weather_timer", "weather_duration", "target_intensity"]:
		if not is_equal_approx(float(a[key]), float(b[key])):
			return false
	return true


func test_rush_hour_is_slower_than_night() -> String:
	var rush := TrafficSystem.new(1)
	var night := TrafficSystem.new(1)
	_simulate(rush, 120.0, 8)
	_simulate(night, 120.0, 3)
	for road_class in TrafficSystem.ROAD_CLASSES:
		if rush.congestion_for(road_class) <= night.congestion_for(road_class):
			return "%s should be more congested at 08:00 than at 03:00" % road_class
		if rush.speed_multiplier(road_class) >= night.speed_multiplier(road_class):
			return "%s should be slower at 08:00 than at 03:00" % road_class
	return ""


func test_weekend_traffic_is_lighter() -> String:
	var weekday := TrafficSystem.new(9)
	var weekend := TrafficSystem.new(9)
	_simulate(weekday, 120.0, 8)
	_simulate(weekend, 120.0, 8, true)
	if weekend.congestion_for("primary") >= weekday.congestion_for("primary"):
		return "weekend rush hour should be lighter than a weekday"
	return ""


func test_weather_reduces_speed_and_clamps() -> String:
	var traffic := TrafficSystem.new(3)
	if not is_equal_approx(traffic.speed_multiplier("primary"), 1.0):
		return "clear weather with no congestion should be full speed"
	traffic.set_weather(TrafficSystem.Weather.RAIN, 1.0)
	if traffic.weather_label() != "Rain":
		return "unexpected weather label '%s'" % traffic.weather_label()
	if not is_equal_approx(traffic.speed_multiplier("primary"), 0.9):
		return "rain at full intensity should cost 10%%, got %f" % traffic.speed_multiplier("primary")
	traffic.set_weather(TrafficSystem.Weather.FOG, 1.0)
	if not is_equal_approx(traffic.speed_multiplier("primary"), 0.8):
		return "fog at full intensity should cost 20%"
	traffic.set_weather(TrafficSystem.Weather.STORM, 0.5)
	if not is_equal_approx(traffic.speed_multiplier("primary"), 1.0 - 0.35 * 0.5):
		return "storm penalty should scale with intensity"
	traffic.set_weather(TrafficSystem.Weather.STORM, 4.0)
	if not is_equal_approx(traffic.weather_intensity, 1.0):
		return "intensity should clamp to 1.0"
	traffic.set_weather(TrafficSystem.Weather.RAIN, -2.0)
	if not is_equal_approx(traffic.weather_intensity, 0.0):
		return "intensity should clamp to 0.0"
	# Worst case: rush-hour motorway congestion plus a full storm hits the floor.
	var jammed := TrafficSystem.new(5)
	_simulate(jammed, 600.0, 8)
	jammed.set_weather(TrafficSystem.Weather.STORM, 1.0)
	var worst := jammed.speed_multiplier("motorway")
	if worst < TrafficSystem.MIN_SPEED_MULTIPLIER or worst > TrafficSystem.MAX_SPEED_MULTIPLIER:
		return "worst-case multiplier %f outside the documented range" % worst
	return ""


func test_seeded_weather_is_deterministic() -> String:
	var first := TrafficSystem.new(42)
	var second := TrafficSystem.new(42)
	for hour in range(24):
		first.update(60.0, hour)
		second.update(60.0, hour)
	if not _same_state(first, second):
		return "two systems with the same seed should stay identical"
	var restored := TrafficSystem.from_dict(first.to_dict())
	for hour in range(24):
		first.update(60.0, hour)
		restored.update(60.0, hour)
	if not _same_state(first, restored):
		return "restored RNG state should reproduce the same weather sequence"
	return ""


func test_congestion_stays_in_range_over_a_day() -> String:
	var traffic := TrafficSystem.new(7)
	for is_weekend in [false, true]:
		for minute in range(0, 1440, 15):
			var hour: int = minute / 60
			traffic.update(15.0, hour, is_weekend)
			for road_class in TrafficSystem.ROAD_CLASSES:
				var congestion := traffic.congestion_for(road_class)
				if congestion < 0.0 or congestion > 1.0:
					return "%s congestion %f out of range at %02d:%02d" % [road_class, congestion, hour, minute % 60]
				var multiplier := traffic.speed_multiplier(road_class)
				if multiplier < TrafficSystem.MIN_SPEED_MULTIPLIER or multiplier > TrafficSystem.MAX_SPEED_MULTIPLIER:
					return "%s multiplier %f out of range at %02d:%02d" % [road_class, multiplier, hour, minute % 60]
	return ""


func test_dict_round_trip() -> String:
	var original := TrafficSystem.new(11)
	for hour in range(6, 20):
		original.update(45.0, hour)
	original.set_weather(TrafficSystem.Weather.FOG, 0.6)
	var restored := TrafficSystem.from_dict(original.to_dict())
	if restored.weather != original.weather:
		return "round-trip lost the weather state"
	if not is_equal_approx(restored.weather_intensity, original.weather_intensity):
		return "round-trip lost the weather intensity"
	for road_class in TrafficSystem.ROAD_CLASSES:
		if not is_equal_approx(restored.congestion_for(road_class), original.congestion_for(road_class)):
			return "round-trip lost congestion for %s" % road_class
	for i in 10:
		original.update(30.0, 20 + i % 4)
		restored.update(30.0, 20 + i % 4)
		if restored.weather != original.weather:
			return "restored system diverged after update %d" % i
		if not is_equal_approx(restored.weather_intensity, original.weather_intensity):
			return "restored intensity diverged after update %d" % i
	if not _same_state(original, restored):
		return "continued simulation should stay identical after a round-trip"
	return ""
