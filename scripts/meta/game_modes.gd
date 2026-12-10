class_name GameModes
extends RefCounted
## Selects and configures how a new game runs: a difficulty-driven career with
## daily shift goals, or a freely configured sandbox session.
##
## Pure data, safe to construct outside the scene tree. The lead creates one
## instance when starting a game and reads the helpers below to seed the
## economy, the incident generator and the career goal list.

const CAREER := "career"
const SANDBOX := "sandbox"

## Goal ids shared with `Career.set_goals`.
const GOAL_RESOLVE := "resolve_incidents"
const GOAL_CASUALTIES := "save_casualties"
const GOAL_MONEY := "earn_money"

## Sandbox options and the defaults `configure_sandbox` starts from.
const SANDBOX_DEFAULTS: Dictionary = {
	"spawn_rate": 1.0,
	"starting_money": 50000.0,
	"unlimited_money": false,
	"disasters_enabled": true,
	"time_of_day": 12.0,
}
const SPAWN_RATE_MIN := 0.0
const SPAWN_RATE_MAX := 5.0
const STARTING_MONEY_MIN := 0.0
const STARTING_MONEY_MAX := 1000000.0
const TIME_OF_DAY_MIN := 0.0
const TIME_OF_DAY_MAX := 24.0

## Shift goal targets grow by this fraction for every day after the first.
const DAY_TARGET_GROWTH := 0.1
const SHIFT_NAMES: Array[String] = ["Morning", "Day", "Evening", "Night"]

var mode_id: String = CAREER
var difficulty: Difficulty
## Sandbox options; kept in career mode too so a session serialises cleanly.
var sandbox: Dictionary = {}

var _shift: Dictionary = {}


func _init(mode_id: String = "career", difficulty_id: String = "normal") -> void:
	self.mode_id = _normalise_mode(mode_id)
	difficulty = Difficulty.preset(difficulty_id)
	sandbox = SANDBOX_DEFAULTS.duplicate(true)


func is_career() -> bool:
	return mode_id == CAREER


func is_sandbox() -> bool:
	return mode_id == SANDBOX


func mode_label() -> String:
	return "Sandbox" if is_sandbox() else "Career"


## Money the economy starts with: the difficulty preset in career, the
## configured amount in sandbox.
func starting_money() -> float:
	if is_sandbox():
		return float(sandbox.get("starting_money", SANDBOX_DEFAULTS["starting_money"]))
	return difficulty.starting_money


## Incident spawn multiplier: the difficulty preset in career, the sandbox
## spawn rate in sandbox.
func spawn_multiplier() -> float:
	if is_sandbox():
		return float(sandbox.get("spawn_rate", SANDBOX_DEFAULTS["spawn_rate"]))
	return difficulty.spawn_multiplier


## True only when sandbox money is unlimited; career money is always limited.
func unlimited_money() -> bool:
	return is_sandbox() and bool(sandbox.get("unlimited_money", false))


## Applies sandbox options on top of the current ones. Supported keys:
## `spawn_rate`, `starting_money`, `unlimited_money`, `disasters_enabled`
## and `time_of_day`. Unknown keys are ignored, numbers are clamped to their
## supported range and invalid values keep the current setting.
## This never changes the active mode.
func configure_sandbox(options: Dictionary) -> void:
	for key in options:
		var value: Variant = options[key]
		match str(key):
			"spawn_rate":
				sandbox["spawn_rate"] = clampf(
					_option_float(value, float(sandbox.get("spawn_rate", SANDBOX_DEFAULTS["spawn_rate"]))),
					SPAWN_RATE_MIN,
					SPAWN_RATE_MAX
				)
			"starting_money":
				sandbox["starting_money"] = clampf(
					_option_float(
						value,
						float(sandbox.get("starting_money", SANDBOX_DEFAULTS["starting_money"]))
					),
					STARTING_MONEY_MIN,
					STARTING_MONEY_MAX
				)
			"unlimited_money":
				sandbox["unlimited_money"] = _option_bool(
					value, bool(sandbox.get("unlimited_money", SANDBOX_DEFAULTS["unlimited_money"]))
				)
			"disasters_enabled":
				sandbox["disasters_enabled"] = _option_bool(
					value,
					bool(sandbox.get("disasters_enabled", SANDBOX_DEFAULTS["disasters_enabled"]))
				)
			"time_of_day":
				sandbox["time_of_day"] = clampf(
					_option_float(value, float(sandbox.get("time_of_day", SANDBOX_DEFAULTS["time_of_day"]))),
					TIME_OF_DAY_MIN,
					TIME_OF_DAY_MAX
				)


## Regenerates the shift descriptor `{title, day, goals}` for `day` using a
## seeded RNG, so the same day and seed always produce the same goals. Goal
## targets scale with the difficulty preset and grow with the day number.
## Sandbox sessions get a free-play descriptor without goals.
func generate_shift(day: int = 1, seed_value: int = 0) -> Dictionary:
	if is_sandbox():
		_shift = _sandbox_shift()
		return _shift.duplicate(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var safe_day := maxi(1, day)
	var day_scale := 1.0 + DAY_TARGET_GROWTH * float(safe_day - 1)
	var shift_name := SHIFT_NAMES[rng.randi_range(0, SHIFT_NAMES.size() - 1)]
	var resolve_target := maxi(
		1, roundi(5.0 * difficulty.spawn_multiplier * day_scale) + rng.randi_range(0, 2)
	)
	var casualty_target := maxi(
		1, roundi((2.0 + difficulty.severity_bonus) * day_scale) + rng.randi_range(0, 1)
	)
	var money_target := maxi(
		100,
		roundi(
			4000.0 * difficulty.income_multiplier * day_scale * rng.randf_range(0.9, 1.1) / 100.0
		) * 100
	)
	var goals: Array[Dictionary] = [
		{
			"id": GOAL_RESOLVE,
			"text": "Resolve %d incidents" % resolve_target,
			"target": float(resolve_target),
		},
		{
			"id": GOAL_CASUALTIES,
			"text": "Save %d casualties" % casualty_target,
			"target": float(casualty_target),
		},
		{
			"id": GOAL_MONEY,
			"text": "Earn %d in shift income" % money_target,
			"target": float(money_target),
		},
	]
	_shift = {"title": "%s Shift" % shift_name, "day": safe_day, "goals": goals}
	return _shift.duplicate(true)


## Moves to the next day and regenerates the shift with `seed_value`.
func advance_shift(seed_value: int = 0) -> Dictionary:
	var next_day := maxi(1, int(_shift.get("day", 0)) + 1)
	return generate_shift(next_day, seed_value)


## Current shift descriptor `{title, day, goals}`. Generated lazily for a
## fresh instance; sandbox sessions get a free-play descriptor without goals.
func shift_descriptor() -> Dictionary:
	if _shift.is_empty():
		return generate_shift(1, 0)
	return _shift.duplicate(true)


func to_dict() -> Dictionary:
	return {
		"mode": mode_id,
		"difficulty": difficulty.to_dict(),
		"sandbox": sandbox.duplicate(true),
		"shift": _shift.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	mode_id = _normalise_mode(str(data.get("mode", data.get("mode_id", CAREER))))
	var difficulty_id := "normal"
	var raw_difficulty: Variant = data.get("difficulty", data.get("difficulty_id", "normal"))
	if raw_difficulty is Dictionary:
		var difficulty_data: Dictionary = raw_difficulty
		difficulty_id = str(difficulty_data.get("id", "normal"))
	elif raw_difficulty is String:
		difficulty_id = str(raw_difficulty)
	difficulty = Difficulty.preset(difficulty_id)
	sandbox = SANDBOX_DEFAULTS.duplicate(true)
	var raw_sandbox: Variant = data.get("sandbox", {})
	if raw_sandbox is Dictionary:
		var sandbox_data: Dictionary = raw_sandbox
		configure_sandbox(sandbox_data)
	_shift = {}
	var raw_shift: Variant = data.get("shift", {})
	if raw_shift is Dictionary:
		var shift_data: Dictionary = raw_shift
		if not shift_data.is_empty():
			_shift = _sanitize_shift(shift_data)


func _normalise_mode(value: String) -> String:
	return SANDBOX if value.to_lower() == SANDBOX else CAREER


func _sandbox_shift() -> Dictionary:
	var goals: Array[Dictionary] = []
	return {"title": "Free Play", "day": 0, "goals": goals}


func _sanitize_shift(raw: Dictionary) -> Dictionary:
	var goals: Array[Dictionary] = []
	var seen: Dictionary = {}
	var raw_goals: Variant = raw.get("goals", [])
	if raw_goals is Array:
		for entry in raw_goals:
			if not (entry is Dictionary):
				continue
			var goal: Dictionary = entry
			var id := str(goal.get("id", ""))
			if id.is_empty() or seen.has(id):
				continue
			seen[id] = true
			goals.append({
				"id": id,
				"text": str(goal.get("text", id)),
				"target": maxf(0.0, float(goal.get("target", 1.0))),
			})
	return {
		"title": str(raw.get("title", "Shift")),
		"day": maxi(0, int(raw.get("day", 1))),
		"goals": goals,
	}


func _option_float(value: Variant, fallback: float) -> float:
	if value is int or value is float:
		return float(value)
	if value is String:
		var text := str(value)
		if text.is_valid_float():
			return text.to_float()
	return fallback


func _option_bool(value: Variant, fallback: bool) -> bool:
	if value is bool:
		return bool(value)
	if value is int or value is float:
		return float(value) != 0.0
	if value is String:
		match str(value).to_lower():
			"true", "1", "yes", "on":
				return true
			"false", "0", "no", "off":
				return false
	return fallback
