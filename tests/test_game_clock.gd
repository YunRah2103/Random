extends RefCounted


func test_clock_starts_in_the_morning() -> String:
	var clock := GameClock.new()
	if clock.hour() != 8:
		return "expected 08:00 start, got %02d:%02d" % [clock.hour(), clock.minute()]
	if clock.day() != 1:
		return "expected day 1"
	return ""


func test_advance_respects_speed_and_pause() -> String:
	var clock := GameClock.new()
	var start := clock.total_minutes
	clock.advance(10.0)
	if not is_equal_approx(clock.total_minutes - start, 2.5):
		return "10 s at 1x should be 2.5 game minutes"
	clock.set_speed(4.0)
	clock.advance(10.0)
	if not is_equal_approx(clock.total_minutes - start, 12.5):
		return "10 s at 4x should add 10 more minutes"
	clock.toggle_pause()
	var before := clock.total_minutes
	clock.advance(10.0)
	if clock.total_minutes != before:
		return "paused clock should not advance"
	return ""


func test_day_rollover_and_formatting() -> String:
	var clock := GameClock.new()
	clock.total_minutes = 1439.0
	clock.advance(8.0)
	if clock.day() != 2:
		return "expected the day to roll over"
	if clock.time_string() != "Day 2  00:01":
		return "unexpected time string '%s'" % clock.time_string()
	return ""


func test_night_detection() -> String:
	var clock := GameClock.new()
	clock.total_minutes = 2.0 * 60.0
	if not clock.is_night():
		return "02:00 should be night"
	clock.total_minutes = 12.0 * 60.0
	if clock.is_night():
		return "12:00 should not be night"
	return ""
