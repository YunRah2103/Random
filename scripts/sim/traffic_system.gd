class_name TrafficSystem
extends RefCounted
## Dynamic traffic congestion and weather for the simulator.
##
## Pure logic: no scene tree and no engine time. Each simulation tick the lead
## calls [method update] with the game clock's hour, then asks
## [method speed_multiplier] for the road class a unit is driving on and scales
## that unit's speed. Weather changes are driven by an internal seeded
## [RandomNumberGenerator], so a replay with the same seed behaves identically.

enum Weather { CLEAR, RAIN, FOG, STORM }

const ROAD_CLASSES: Array[String] = [
	"motorway", "trunk", "primary", "secondary",
	"tertiary", "residential", "service", "default",
]

## How much a road class can congest at the busiest hour (0 = never jams).
const CLASS_CONGESTION_WEIGHT := {
	"motorway": 0.70,
	"trunk": 0.68,
	"primary": 0.65,
	"secondary": 0.55,
	"tertiary": 0.45,
	"residential": 0.30,
	"service": 0.20,
	"default": 0.40,
}

## Relative traffic demand per hour of day (index 0 = 00:00). Rush hours are
## 07-09 and 16-19; the small hours are free-flowing.
const HOUR_DEMAND: Array[float] = [
	0.05, 0.05, 0.05, 0.05, 0.08, 0.15,
	0.35, 0.85, 1.00, 0.90, 0.55, 0.45,
	0.45, 0.45, 0.50, 0.60, 0.85, 1.00,
	0.95, 0.80, 0.55, 0.35, 0.20, 0.10,
]

const WEEKEND_DEMAND_SCALE := 0.6
## Minutes for congestion to close half the distance to its target level.
const CONGESTION_HALF_LIFE_MINUTES := 20.0
## Congestion at level 1.0 removes this share of speed.
const MAX_CONGESTION_PENALTY := 0.7
const MIN_SPEED_MULTIPLIER := 0.35
const MAX_SPEED_MULTIPLIER := 1.0

const WEATHER_NAMES: Array[String] = ["Clear", "Rain", "Fog", "Storm"]
## Speed penalty at full intensity, indexed by [enum Weather].
const WEATHER_SPEED_PENALTY: Array[float] = [0.0, 0.10, 0.20, 0.35]
const WEATHER_MIN_DURATION_MINUTES := 90.0
const WEATHER_MAX_DURATION_MINUTES := 300.0
const WEATHER_INTENSITY_HALF_LIFE_MINUTES := 15.0
const MAX_WEATHER_TRANSITIONS_PER_UPDATE := 8

## Current weather state ([enum Weather]) and its strength (0..1).
var weather: int = Weather.CLEAR
var weather_intensity: float = 0.0

var _rng := RandomNumberGenerator.new()
## Congestion level per road class: 0 free-flowing, 1 gridlocked.
var _congestion: Dictionary = {}
var _target_intensity: float = 0.0
var _weather_timer: float = 0.0
var _weather_duration: float = WEATHER_MAX_DURATION_MINUTES


func _init(rng_seed: int = 0) -> void:
	_rng.seed = rng_seed
	for road_class in ROAD_CLASSES:
		_congestion[road_class] = 0.0
	_weather_duration = _rng.randf_range(WEATHER_MIN_DURATION_MINUTES, WEATHER_MAX_DURATION_MINUTES)


## Advances congestion and weather by `delta_minutes` of simulated time.
## `hour` is the clock hour (0-23, wrapped); `is_weekend` lightens traffic.
func update(delta_minutes: float, hour: int, is_weekend: bool = false) -> void:
	if delta_minutes <= 0.0:
		return
	_update_congestion(delta_minutes, hour, is_weekend)
	_update_weather(delta_minutes)


## Speed factor in [constant MIN_SPEED_MULTIPLIER, 1.0] for a road class,
## combining congestion with the current weather penalty.
func speed_multiplier(road_class: String) -> float:
	var congestion_factor := 1.0 - MAX_CONGESTION_PENALTY * clampf(congestion_for(road_class), 0.0, 1.0)
	var index := clampi(weather, Weather.CLEAR, WEATHER_SPEED_PENALTY.size() - 1)
	var weather_factor := 1.0 - WEATHER_SPEED_PENALTY[index] * clampf(weather_intensity, 0.0, 1.0)
	return clampf(congestion_factor * weather_factor, MIN_SPEED_MULTIPLIER, MAX_SPEED_MULTIPLIER)


## Display name of the current weather state.
func weather_label() -> String:
	return WEATHER_NAMES[clampi(weather, Weather.CLEAR, WEATHER_NAMES.size() - 1)]


## Forces a weather state, e.g. from a scenario or a debug command.
func set_weather(new_weather: int, intensity: float) -> void:
	weather = clampi(new_weather, Weather.CLEAR, Weather.STORM)
	weather_intensity = clampf(intensity, 0.0, 1.0)
	_target_intensity = weather_intensity
	_weather_timer = 0.0


## Congestion level (0..1) for a road class; unknown classes share "default".
func congestion_for(road_class: String) -> float:
	if _congestion.has(road_class):
		return clampf(float(_congestion[road_class]), 0.0, 1.0)
	return clampf(float(_congestion.get("default", 0.0)), 0.0, 1.0)


func to_dict() -> Dictionary:
	var congestion := {}
	for road_class in ROAD_CLASSES:
		congestion[road_class] = float(_congestion[road_class])
	return {
		"weather": weather,
		"intensity": weather_intensity,
		"target_intensity": _target_intensity,
		"weather_timer": _weather_timer,
		"weather_duration": _weather_duration,
		"congestion": congestion,
		"rng_seed": _rng.seed,
		"rng_state": _rng.state,
	}


static func from_dict(data: Dictionary) -> TrafficSystem:
	var traffic := TrafficSystem.new(int(data.get("rng_seed", 0)))
	traffic.weather = clampi(int(data.get("weather", Weather.CLEAR)), Weather.CLEAR, Weather.STORM)
	traffic.weather_intensity = clampf(float(data.get("intensity", 0.0)), 0.0, 1.0)
	traffic._target_intensity = clampf(float(data.get("target_intensity", traffic.weather_intensity)), 0.0, 1.0)
	traffic._weather_timer = maxf(0.0, float(data.get("weather_timer", 0.0)))
	traffic._weather_duration = maxf(1.0, float(data.get("weather_duration", WEATHER_MAX_DURATION_MINUTES)))
	var congestion: Dictionary = data.get("congestion", {})
	for road_class in ROAD_CLASSES:
		traffic._congestion[road_class] = clampf(float(congestion.get(road_class, 0.0)), 0.0, 1.0)
	if data.has("rng_state"):
		traffic._rng.state = int(data["rng_state"])
	return traffic


func _update_congestion(delta_minutes: float, hour: int, is_weekend: bool) -> void:
	var demand := HOUR_DEMAND[posmod(hour, 24)]
	if is_weekend:
		demand *= WEEKEND_DEMAND_SCALE
	var blend := 1.0 - pow(0.5, delta_minutes / CONGESTION_HALF_LIFE_MINUTES)
	for road_class in ROAD_CLASSES:
		var weight := float(CLASS_CONGESTION_WEIGHT.get(road_class, 0.4))
		var target := clampf(weight * demand, 0.0, 1.0)
		_congestion[road_class] = lerpf(float(_congestion[road_class]), target, blend)


func _update_weather(delta_minutes: float) -> void:
	_weather_timer += delta_minutes
	var transitions := 0
	while _weather_timer >= _weather_duration and transitions < MAX_WEATHER_TRANSITIONS_PER_UPDATE:
		_weather_timer -= _weather_duration
		_roll_weather()
		transitions += 1
	if transitions == MAX_WEATHER_TRANSITIONS_PER_UPDATE:
		# Long catch-up ticks: drop the backlog instead of looping forever.
		_weather_timer = 0.0
	var blend := 1.0 - pow(0.5, delta_minutes / WEATHER_INTENSITY_HALF_LIFE_MINUTES)
	weather_intensity = lerpf(weather_intensity, _target_intensity, blend)


func _roll_weather() -> void:
	var roll := _rng.randf()
	if roll < 0.45:
		weather = Weather.CLEAR
	elif roll < 0.72:
		weather = Weather.RAIN
	elif roll < 0.90:
		weather = Weather.FOG
	else:
		weather = Weather.STORM
	match weather:
		Weather.CLEAR:
			_target_intensity = 0.0
		Weather.RAIN:
			_target_intensity = _rng.randf_range(0.35, 0.8)
		Weather.FOG:
			_target_intensity = _rng.randf_range(0.3, 0.7)
		Weather.STORM:
			_target_intensity = _rng.randf_range(0.7, 1.0)
	_weather_duration = _rng.randf_range(WEATHER_MIN_DURATION_MINUTES, WEATHER_MAX_DURATION_MINUTES)
