extends RefCounted
## Headless tests for GameModes: career defaults, sandbox overrides and
## clamping, seeded shift generation, labels, serialisation and money flags.


func test_career_defaults_from_difficulty() -> String:
	var modes := GameModes.new()
	if not modes.is_career() or modes.is_sandbox():
		return "the default mode should be career"
	var normal := Difficulty.preset("normal")
	if not is_equal_approx(modes.starting_money(), normal.starting_money):
		return "career starting money should come from the difficulty preset"
	if not is_equal_approx(modes.spawn_multiplier(), normal.spawn_multiplier):
		return "career spawn multiplier should come from the difficulty preset"
	if modes.unlimited_money():
		return "career mode should never have unlimited money"
	var hard := GameModes.new("career", "hard")
	if not is_equal_approx(hard.starting_money(), Difficulty.preset("hard").starting_money):
		return "hard career should use the hard starting money"
	if hard.spawn_multiplier() <= modes.spawn_multiplier():
		return "hard career should spawn more incidents than normal"
	return ""


func test_unknown_mode_and_difficulty_fall_back() -> String:
	var modes := GameModes.new("bogus", "not-a-difficulty")
	if not modes.is_career():
		return "an unknown mode should fall back to career"
	if not is_equal_approx(modes.starting_money(), 50000.0):
		return "an unknown difficulty should fall back to normal"
	return ""


func test_mode_labels() -> String:
	if GameModes.new().mode_label() != "Career":
		return "career mode should be labelled Career"
	if GameModes.new("sandbox").mode_label() != "Sandbox":
		return "sandbox mode should be labelled Sandbox"
	return ""


func test_sandbox_overrides_and_clamps() -> String:
	var modes := GameModes.new("sandbox")
	if not modes.is_sandbox() or modes.is_career():
		return "sandbox mode flags are wrong"
	if not is_equal_approx(modes.spawn_multiplier(), 1.0):
		return "sandbox should default to a 1.0 spawn rate"
	if not is_equal_approx(modes.starting_money(), 50000.0):
		return "sandbox should default to 50000 starting money"
	if modes.unlimited_money():
		return "sandbox should default to limited money"
	modes.configure_sandbox({
		"spawn_rate": 2.5,
		"starting_money": 123456.0,
		"unlimited_money": true,
		"disasters_enabled": false,
		"time_of_day": 6.5,
	})
	if not is_equal_approx(modes.spawn_multiplier(), 2.5):
		return "spawn_rate override was not applied"
	if not is_equal_approx(modes.starting_money(), 123456.0):
		return "starting_money override was not applied"
	if not modes.unlimited_money():
		return "unlimited_money override was not applied"
	if bool(modes.sandbox["disasters_enabled"]):
		return "disasters_enabled override was not applied"
	if not is_equal_approx(float(modes.sandbox["time_of_day"]), 6.5):
		return "time_of_day override was not applied"
	modes.configure_sandbox({"spawn_rate": 99.0, "starting_money": -10.0, "time_of_day": 48.0})
	if not is_equal_approx(modes.spawn_multiplier(), GameModes.SPAWN_RATE_MAX):
		return "spawn_rate should clamp to its maximum"
	if modes.starting_money() != 0.0:
		return "negative starting money should clamp to 0"
	if not is_equal_approx(float(modes.sandbox["time_of_day"]), GameModes.TIME_OF_DAY_MAX):
		return "time_of_day should clamp to its maximum"
	modes.configure_sandbox({"spawn_rate": -3.0, "time_of_day": -2.0})
	if modes.spawn_multiplier() != 0.0:
		return "negative spawn_rate should clamp to 0"
	if float(modes.sandbox["time_of_day"]) != 0.0:
		return "negative time_of_day should clamp to 0"
	modes.configure_sandbox({"spawn_rate": "1.5", "starting_money": "junk"})
	if not is_equal_approx(modes.spawn_multiplier(), 1.5):
		return "numeric strings should be accepted"
	if not is_equal_approx(modes.starting_money(), 0.0):
		return "invalid numbers should keep the previous value"
	return ""


func test_unlimited_money_flag() -> String:
	var career := GameModes.new("career")
	career.configure_sandbox({"unlimited_money": true})
	if career.unlimited_money():
		return "career mode should ignore the sandbox unlimited money flag"
	if not career.is_career():
		return "configure_sandbox must not switch the active mode"
	var sandbox := GameModes.new("sandbox")
	if sandbox.unlimited_money():
		return "sandbox money should be limited by default"
	sandbox.configure_sandbox({"unlimited_money": true})
	if not sandbox.unlimited_money():
		return "sandbox should report unlimited money once enabled"
	sandbox.configure_sandbox({"unlimited_money": false})
	if sandbox.unlimited_money():
		return "sandbox should report limited money once disabled"
	return ""


func test_seeded_shift_generation_is_deterministic() -> String:
	var first := GameModes.new("career", "normal")
	var second := GameModes.new("career", "normal")
	var a := first.generate_shift(3, 4242)
	var b := second.generate_shift(3, 4242)
	if JSON.stringify(a) != JSON.stringify(b):
		return "the same day and seed should generate the same shift"
	if int(a["day"]) != 3:
		return "the shift should record its day"
	if str(a["title"]).is_empty():
		return "the shift should have a title"
	var goals: Array = a["goals"]
	if goals.size() != 3:
		return "expected three shift goals, got %d" % goals.size()
	var ids: Array[String] = []
	for goal in goals:
		ids.append(str(goal["id"]))
		if float(goal["target"]) <= 0.0:
			return "goal targets should be positive"
		if str(goal["text"]).is_empty():
			return "goal text should not be empty"
	for expected in [GameModes.GOAL_RESOLVE, GameModes.GOAL_CASUALTIES, GameModes.GOAL_MONEY]:
		if not ids.has(expected):
			return "missing shift goal %s" % expected
	var again := first.generate_shift(3, 4242)
	if JSON.stringify(again) != JSON.stringify(a):
		return "regenerating with the same seed should be stable"
	if JSON.stringify(first.shift_descriptor()) != JSON.stringify(a):
		return "shift_descriptor should expose the generated shift"
	return ""


func test_advance_shift_regenerates_the_next_day() -> String:
	var modes := GameModes.new("career", "normal")
	modes.generate_shift(2, 11)
	var advanced := modes.advance_shift(11)
	if int(advanced["day"]) != 3:
		return "advance_shift should move to the next day"
	if JSON.stringify(advanced) != JSON.stringify(modes.generate_shift(3, 11)):
		return "advance_shift should regenerate with the given seed"
	return ""


func test_shift_targets_scale_with_difficulty_and_day() -> String:
	var easy := GameModes.new("career", "easy")
	var nightmare := GameModes.new("career", "nightmare")
	var easy_goals := _goals_by_id(easy.generate_shift(1, 7))
	var nightmare_goals := _goals_by_id(nightmare.generate_shift(1, 7))
	if float(nightmare_goals[GameModes.GOAL_RESOLVE]["target"]) <= float(easy_goals[GameModes.GOAL_RESOLVE]["target"]):
		return "nightmare should demand more resolved incidents"
	if float(nightmare_goals[GameModes.GOAL_CASUALTIES]["target"]) <= float(easy_goals[GameModes.GOAL_CASUALTIES]["target"]):
		return "nightmare should demand more saved casualties"
	if float(nightmare_goals[GameModes.GOAL_MONEY]["target"]) >= float(easy_goals[GameModes.GOAL_MONEY]["target"]):
		return "nightmare earns less income so its money goal should be lower"
	var later_goals := _goals_by_id(easy.generate_shift(4, 7))
	if float(later_goals[GameModes.GOAL_RESOLVE]["target"]) <= float(easy_goals[GameModes.GOAL_RESOLVE]["target"]):
		return "later days should scale targets up"
	return ""


func test_sandbox_shift_has_no_goals() -> String:
	var modes := GameModes.new("sandbox")
	var shift := modes.generate_shift(4, 21)
	if int(shift["day"]) != 0:
		return "sandbox has no career day"
	var goals: Array = shift["goals"]
	if not goals.is_empty():
		return "sandbox shifts should not carry goals"
	if str(shift["title"]).is_empty():
		return "sandbox shifts should still have a title"
	return ""


func test_dict_round_trip() -> String:
	var modes := GameModes.new("career", "hard")
	modes.generate_shift(2, 99)
	var data := modes.to_dict()
	for key in ["mode", "difficulty", "sandbox", "shift"]:
		if not data.has(key):
			return "to_dict is missing %s" % key
	var restored := GameModes.new()
	restored.from_dict(data)
	if not restored.is_career():
		return "career mode did not round-trip"
	if not is_equal_approx(restored.starting_money(), modes.starting_money()):
		return "starting money did not round-trip"
	if not is_equal_approx(restored.spawn_multiplier(), modes.spawn_multiplier()):
		return "spawn multiplier did not round-trip"
	if JSON.stringify(restored.shift_descriptor()) != JSON.stringify(modes.shift_descriptor()):
		return "shift descriptor did not round-trip"
	var sandbox := GameModes.new("sandbox")
	sandbox.configure_sandbox({
		"spawn_rate": 0.5,
		"starting_money": 2500.0,
		"unlimited_money": true,
		"disasters_enabled": false,
		"time_of_day": 22.5,
	})
	var sandbox_restored := GameModes.new()
	sandbox_restored.from_dict(sandbox.to_dict())
	if not sandbox_restored.is_sandbox():
		return "sandbox mode did not round-trip"
	if not is_equal_approx(sandbox_restored.spawn_multiplier(), 0.5):
		return "sandbox spawn rate did not round-trip"
	if not is_equal_approx(sandbox_restored.starting_money(), 2500.0):
		return "sandbox starting money did not round-trip"
	if not sandbox_restored.unlimited_money():
		return "unlimited money did not round-trip"
	if bool(sandbox_restored.sandbox["disasters_enabled"]):
		return "disasters flag did not round-trip"
	if not is_equal_approx(float(sandbox_restored.sandbox["time_of_day"]), 22.5):
		return "time of day did not round-trip"
	var legacy := GameModes.new()
	legacy.from_dict({"mode": "career", "difficulty": "nightmare"})
	if not is_equal_approx(legacy.starting_money(), Difficulty.preset("nightmare").starting_money):
		return "from_dict should accept a difficulty id string"
	return ""


func _goals_by_id(shift: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var goals: Array = shift.get("goals", [])
	for goal in goals:
		if goal is Dictionary:
			result[str(goal.get("id", ""))] = goal
	return result
