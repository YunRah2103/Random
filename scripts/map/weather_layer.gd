class_name WeatherLayer
extends Node2D
## Animated weather overlay drawn above the city map.
##
## The layer lives in world space (metres, y down) under a [MapCamera], as a
## sibling of [MapRenderer] added after it (and after [DayNightLayer]) so rain,
## fog and lightning cover the map without dimming the HUD:
## [codeblock]
## camera.add_child(map_renderer)
## camera.add_child(day_night_layer)
## camera.add_child(weather_layer)
## [/codeblock]
##
## Integration feeds it the simulation weather ([method set_weather], normally
## [code]TrafficSystem.weather[/code] and [code]TrafficSystem.weather_intensity[/code]),
## the camera's visible rectangle ([method set_view_rect]), the render quality
## ([method set_quality]) and a real-time delta ([method advance]).
##
## Every particle is derived from a stable hash of its index
## ([method drop_seed]) instead of shared RNG state, so a run always looks the
## same and tests can assert exact positions. Counts are capped per quality and
## drawing allocates nothing per frame.

const MAX_QUALITY := 2

## Rain streak budget per quality level (low, normal, high).
const RAIN_CAPS: Array[int] = [120, 240, 400]
## Fog band budget per quality level (low, normal, high).
const FOG_BAND_CAPS: Array[int] = [6, 10, 16]

## Horizontal drift per metre of fall: the rain slant.
const WIND_SLOPE := 0.35
## Fraction of the view height the rain crosses per second.
const RAIN_FALL_SPEED := 0.9
const STORM_FALL_SPEED := 1.4
## Streak length as a fraction of the view height.
const RAIN_STREAK_RATIO := 0.018
const STORM_STREAK_RATIO := 0.03
const RAIN_LINE_WIDTH := 1.0
const STORM_LINE_WIDTH := 1.5
## Storm rain is denser than plain rain at the same intensity.
const STORM_DENSITY_SCALE := 1.25

const RAIN_COLOR := Color(0.64, 0.76, 0.92, 0.5)
const STORM_RAIN_COLOR := Color(0.7, 0.8, 0.95, 0.68)
const FOG_COLOR := Color(0.8, 0.84, 0.9)
## Band alpha at full intensity per weather.
const FOG_BASE_ALPHA := 0.32
const RAIN_HAZE_ALPHA := 0.08
const STORM_HAZE_ALPHA := 0.1
const FOG_BAND_MIN_RATIO := 0.05
const FOG_BAND_MAX_RATIO := 0.16
## Fog drift as a fraction of the view height per second.
const FOG_DRIFT_SPEED := 0.01

const LIGHTNING_COLOR := Color(0.95, 0.97, 1.0)
const LIGHTNING_MAX_ALPHA := 0.55
## A flash happens once per period; the period grows with the seed.
const LIGHTNING_PERIOD := 3.5
const LIGHTNING_PERIOD_SPREAD := 2.5
const LIGHTNING_FLASH_DURATION := 0.18

var _weather := TrafficSystem.Weather.CLEAR
var _intensity := 0.0
var _quality := 1
var _view_rect := Rect2(-100000.0, -100000.0, 200000.0, 200000.0)
var _time := 0.0


## Sets the weather state ([enum TrafficSystem.Weather]) and its strength.
## Out-of-range values are clamped; non-finite intensities become clear.
func set_weather(weather: int, intensity: float) -> void:
	var clamped_weather := clampi(weather, TrafficSystem.Weather.CLEAR, TrafficSystem.Weather.STORM)
	var clamped_intensity := clampf(intensity, 0.0, 1.0) if is_finite(intensity) else 0.0
	if clamped_weather == _weather and is_equal_approx(clamped_intensity, _intensity):
		return
	_weather = clamped_weather
	_intensity = clamped_intensity
	_request_redraw()


func weather() -> int:
	return _weather


func intensity() -> float:
	return _intensity


## Updates the world-space culling rectangle, normally
## [code]MapCamera.visible_world_rect()[/code].
func set_view_rect(rect: Rect2) -> void:
	if _view_rect == rect:
		return
	_view_rect = rect
	_request_redraw()


func view_rect() -> Rect2:
	return _view_rect


## 0 = low, 1 = normal, 2 = high; out-of-range values are clamped.
func set_quality(level: int) -> void:
	var clamped := clampi(level, 0, MAX_QUALITY)
	if clamped == _quality:
		return
	_quality = clamped
	_request_redraw()


func quality() -> int:
	return _quality


## Advances the animation clock by [param delta_seconds] of real time.
func advance(delta_seconds: float) -> void:
	if not is_finite(delta_seconds) or is_zero_approx(delta_seconds):
		return
	_time += delta_seconds
	_request_redraw()


func time() -> float:
	return _time


## Number of rain streaks (RAIN, STORM) or fog bands (FOG) drawn this frame.
## Grows with intensity and is clamped by the per-quality caps; CLEAR is 0.
static func particle_count(weather: int, intensity: float, quality: int) -> int:
	var level := clampi(quality, 0, MAX_QUALITY)
	var strength := clampf(intensity, 0.0, 1.0) if is_finite(intensity) else 0.0
	if weather == TrafficSystem.Weather.RAIN or weather == TrafficSystem.Weather.STORM:
		var rain_cap := RAIN_CAPS[level]
		var density_scale := STORM_DENSITY_SCALE if weather == TrafficSystem.Weather.STORM else 1.0
		return clampi(roundi(float(rain_cap) * strength * density_scale), 0, rain_cap)
	if weather == TrafficSystem.Weather.FOG:
		var fog_cap := FOG_BAND_CAPS[level]
		return clampi(roundi(float(fog_cap) * strength), 0, fog_cap)
	return 0


## Stable 0..1 hash for particle [param index]. Independent of any shared RNG
## state, so the same index always yields the same seed.
static func drop_seed(index: int) -> float:
	var value := index * 374761393 + 668265263
	value = (value ^ (value >> 13)) * 1274126177
	value = value ^ (value >> 16)
	return float(value & 0x7fffffff) / float(0x7fffffff)


## Position of a particle inside [param view] after [param time] seconds of
## falling at [param speed]: a slanted trajectory that wraps on both axes, so
## the result is always within the view rectangle.
static func drop_position(seed: float, view: Rect2, time: float, speed: float) -> Vector2:
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return view.position
	var s := seed if is_finite(seed) else 0.0
	var t := time if is_finite(time) else 0.0
	var v := speed if is_finite(speed) else 0.0
	var x_fraction := fposmod(s * 17.0 + 0.31, 1.0)
	var y_fraction := fposmod(s * 29.0 + 0.73, 1.0)
	var fall := t * v
	var x := fposmod(x_fraction * view.size.x + fall * WIND_SLOPE, view.size.x)
	var y := fposmod(y_fraction * view.size.y + fall, view.size.y)
	return view.position + Vector2(x, y)


## Translucent haze alpha for a weather state: 0 when clear and rising
## linearly with intensity for rain, fog and storms.
static func fog_alpha(weather: int, intensity: float) -> float:
	var strength := clampf(intensity, 0.0, 1.0) if is_finite(intensity) else 0.0
	if weather == TrafficSystem.Weather.RAIN:
		return RAIN_HAZE_ALPHA * strength
	if weather == TrafficSystem.Weather.FOG:
		return FOG_BASE_ALPHA * strength
	if weather == TrafficSystem.Weather.STORM:
		return STORM_HAZE_ALPHA * strength
	return 0.0


## Lightning flash alpha: 0 most of the time, a brief spike once per
## seed-varied period. Deterministic in [param time] and [param seed].
static func lightning_alpha(time: float, seed: float) -> float:
	if not is_finite(time):
		return 0.0
	var s := clampf(seed, 0.0, 1.0) if is_finite(seed) else 0.0
	var period := LIGHTNING_PERIOD + LIGHTNING_PERIOD_SPREAD * s
	var phase := fposmod(time + s * period, period)
	if phase >= LIGHTNING_FLASH_DURATION:
		return 0.0
	var t := phase / LIGHTNING_FLASH_DURATION
	return (1.0 - t) * (1.0 - t)


## True for weather that falls as rain (RAIN and STORM, but not FOG).
static func is_precipitating(weather: int) -> bool:
	return weather == TrafficSystem.Weather.RAIN or weather == TrafficSystem.Weather.STORM


func _draw() -> void:
	var view := _view_rect
	if view.size.x <= 0.0 or view.size.y <= 0.0:
		return
	if _weather == TrafficSystem.Weather.CLEAR:
		return
	if _weather == TrafficSystem.Weather.FOG:
		_draw_fog(view)
		return
	_draw_rain(view, _weather == TrafficSystem.Weather.STORM)
	if _weather == TrafficSystem.Weather.STORM:
		_draw_lightning(view)


func _draw_rain(view: Rect2, storm: bool) -> void:
	var kind := TrafficSystem.Weather.STORM if storm else TrafficSystem.Weather.RAIN
	var count := particle_count(kind, _intensity, _quality)
	if count <= 0:
		return
	var speed := view.size.y * (STORM_FALL_SPEED if storm else RAIN_FALL_SPEED)
	var direction := Vector2(WIND_SLOPE, 1.0).normalized()
	var streak := maxf(view.size.y * (STORM_STREAK_RATIO if storm else RAIN_STREAK_RATIO), 2.0)
	var base_color := STORM_RAIN_COLOR if storm else RAIN_COLOR
	var color := Color(base_color, base_color.a * lerpf(0.55, 1.0, _intensity))
	var width := STORM_LINE_WIDTH if storm else RAIN_LINE_WIDTH
	for index in range(count):
		var drop := drop_position(drop_seed(index), view, _time, speed)
		if not view.has_point(drop):
			continue
		var tail := drop - direction * streak
		if not view.has_point(tail):
			continue
		draw_line(tail, drop, color, width, true)


func _draw_fog(view: Rect2) -> void:
	var count := particle_count(TrafficSystem.Weather.FOG, _intensity, _quality)
	var alpha := fog_alpha(TrafficSystem.Weather.FOG, _intensity)
	if count <= 0 or alpha <= 0.001:
		return
	var drift := _time * FOG_DRIFT_SPEED * view.size.y
	for index in range(count):
		var s := drop_seed(index)
		var band_height := view.size.y * lerpf(
			FOG_BAND_MIN_RATIO, FOG_BAND_MAX_RATIO, fposmod(s * 11.0 + 0.2, 1.0)
		)
		var center_y := view.position.y + fposmod(s * view.size.y + drift, view.size.y)
		var pulse := 0.65 + 0.35 * sin(_time * 0.4 + s * TAU)
		var band := Rect2(
			view.position.x, center_y - band_height * 0.5, view.size.x, band_height
		).intersection(view)
		if band.size.y <= 0.0:
			continue
		_draw_soft_band(band, alpha * pulse)


## Three nested translucent slices fake the soft vertical falloff of a fog band.
func _draw_soft_band(band: Rect2, alpha: float) -> void:
	var third := band.size.y / 3.0
	draw_rect(band, Color(FOG_COLOR, alpha * 0.22))
	draw_rect(
		Rect2(band.position.x, band.position.y + third, band.size.x, third),
		Color(FOG_COLOR, alpha * 0.4)
	)
	draw_rect(
		Rect2(band.position.x, band.position.y + third * 1.25, band.size.x, third * 0.5),
		Color(FOG_COLOR, alpha * 0.55)
	)


func _draw_lightning(view: Rect2) -> void:
	var alpha := maxf(
		lightning_alpha(_time, 0.19),
		lightning_alpha(_time + 0.09, 0.63) * 0.7
	)
	if alpha <= 0.001:
		return
	draw_rect(view, Color(LIGHTNING_COLOR, alpha * LIGHTNING_MAX_ALPHA * lerpf(0.5, 1.0, _intensity)))


func _request_redraw() -> void:
	if is_inside_tree():
		queue_redraw()
