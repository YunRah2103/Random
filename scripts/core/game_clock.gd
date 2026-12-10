class_name GameClock
extends RefCounted
## Simulated time for one shift. All simulation systems advance from this clock.

signal time_changed(total_minutes: float)

const MINUTES_PER_DAY := 1440.0
## Game minutes that pass per real second at speed 1.0 (one hour per 4 minutes).
const MINUTES_PER_REAL_SECOND := 0.25
const SPEEDS: Array[float] = [1.0, 2.0, 4.0, 8.0]

var total_minutes: float = 8.0 * 60.0
var speed: float = 1.0
var paused: bool = false


func advance(real_seconds: float) -> float:
	if paused or real_seconds <= 0.0:
		return 0.0
	var simulated := real_seconds * MINUTES_PER_REAL_SECOND * speed
	total_minutes += simulated
	time_changed.emit(total_minutes)
	return simulated


func set_speed(value: float) -> void:
	speed = clampf(value, 0.0, SPEEDS[SPEEDS.size() - 1])
	paused = is_zero_approx(speed)


func toggle_pause() -> void:
	paused = not paused


func day() -> int:
	return int(total_minutes / MINUTES_PER_DAY) + 1


func hour() -> int:
	return int(fmod(total_minutes, MINUTES_PER_DAY) / 60.0)


func minute() -> int:
	return int(fmod(total_minutes, 60.0))


func time_string() -> String:
	return "Day %d  %02d:%02d" % [day(), hour(), minute()]


func is_night() -> bool:
	var h := hour()
	return h < 6 or h >= 22
