extends RefCounted
## Headless tests for the Meta module: economy, saves, career and difficulty.


func test_economy_starts_with_seed_money() -> String:
	var economy := Economy.new()
	if not is_equal_approx(economy.money, 50000.0):
		return "expected 50000 starting money, got %f" % economy.money
	if economy.unit_upkeep_total() != 0.0:
		return "expected no upkeep by default"
	return ""


func test_economy_tick_accrues_income_and_upkeep() -> String:
	var economy := Economy.new()
	economy.income_per_hour = 1200.0
	economy.unit_upkeep_per_hour = 600.0
	economy.tick(60.0)
	if not is_equal_approx(economy.money, 50600.0):
		return "one hour should net +600, got %f" % economy.money
	economy.tick(30.0)
	if not is_equal_approx(economy.money, 50900.0):
		return "half an hour should net +300, got %f" % economy.money
	var entries := economy.history()
	if entries.is_empty():
		return "tick should record history entries"
	var seen := {}
	for entry in entries:
		seen[str(entry["reason"])] = true
		if float(entry["minutes"]) <= 0.0:
			return "history entries should carry the simulated minute"
	if not seen.has("income") or not seen.has("upkeep"):
		return "history should record both income and upkeep"
	return ""


func test_economy_upkeep_never_makes_money_negative() -> String:
	var economy := Economy.new()
	economy.money = 100.0
	economy.income_per_hour = 0.0
	economy.unit_upkeep_per_hour = 600.0
	economy.tick(60.0)
	if economy.money != 0.0:
		return "money should clamp at 0, got %f" % economy.money
	return ""


func test_economy_debit_and_credit() -> String:
	var economy := Economy.new()
	economy.money = 1000.0
	if not economy.can_afford(400.0):
		return "400 should be affordable with 1000"
	if not economy.debit(400.0, "unit purchase"):
		return "debit of an affordable amount should succeed"
	if not is_equal_approx(economy.money, 600.0):
		return "expected 600 after debit, got %f" % economy.money
	if economy.debit(1000.0, "too expensive"):
		return "debit should fail when unaffordable"
	if not is_equal_approx(economy.money, 600.0):
		return "failed debit must not change money"
	economy.credit(250.0, "grant")
	if not is_equal_approx(economy.money, 850.0):
		return "expected 850 after credit, got %f" % economy.money
	var last: Dictionary = economy.history().back()
	if str(last["reason"]) != "grant" or not is_equal_approx(float(last["amount"]), 250.0):
		return "history should contain the credit"
	return ""


func test_economy_reputation_clamped() -> String:
	var economy := Economy.new()
	economy.reputation = 140.0
	if economy.reputation != 100.0:
		return "reputation should clamp to 100"
	economy.reputation = -20.0
	if economy.reputation != 0.0:
		return "reputation should clamp to 0"
	economy.add_reputation(30.0)
	if economy.reputation != 30.0:
		return "expected 30 reputation, got %f" % economy.reputation
	return ""


func test_economy_serialisation() -> String:
	var economy := Economy.new()
	economy.money = 12345.0
	economy.income_per_hour = 900.0
	economy.unit_upkeep_per_hour = 150.0
	economy.reputation = 72.0
	economy.tick(15.0)
	var restored := Economy.new()
	restored.from_dict(economy.to_dict())
	if not is_equal_approx(restored.money, economy.money):
		return "money did not round-trip"
	if not is_equal_approx(restored.income_per_hour, 900.0):
		return "income did not round-trip"
	if not is_equal_approx(restored.unit_upkeep_per_hour, 150.0):
		return "upkeep did not round-trip"
	if not is_equal_approx(restored.reputation, 72.0):
		return "reputation did not round-trip"
	if not is_equal_approx(restored.minutes_elapsed, economy.minutes_elapsed):
		return "elapsed minutes did not round-trip"
	return ""


func test_save_round_trip() -> String:
	var service := SaveService.new()
	var slot := "test-meta-roundtrip"
	service.delete_save(slot)
	var state := {
		"money": 1234.5,
		"paused": true,
		"units": ["police", "fire"],
		"nested": {"reputation": 80.0},
	}
	if not service.save_world(state, slot):
		return "save_world returned false"
	if not service.has_save(slot):
		return "has_save should see the new slot"
	var loaded := service.load_world(slot)
	if loaded != state:
		return "round trip mismatch: %s" % str(loaded)
	if not service.list_saves().has(slot):
		return "list_saves should include the slot"
	if not service.delete_save(slot):
		return "delete_save failed"
	if not service.load_world(slot).is_empty():
		return "deleted save should not load"
	if service.delete_save(slot):
		return "deleting a missing save should fail"
	return ""


func test_save_overwrites_existing_slot() -> String:
	var service := SaveService.new()
	var slot := "test-meta-overwrite"
	service.delete_save(slot)
	if not service.save_world({"value": 1.0}, slot):
		return "first save failed"
	if not service.save_world({"value": 2.0}, slot):
		return "overwriting a slot failed"
	var loaded := service.load_world(slot)
	if not is_equal_approx(float(loaded.get("value", 0.0)), 2.0):
		return "overwritten save should contain the new state"
	if service.list_saves().count(slot) != 1:
		return "overwriting must not create a duplicate slot"
	service.delete_save(slot)
	return ""


func test_save_list_is_sorted() -> String:
	var service := SaveService.new()
	var first := "test-meta-a"
	var second := "test-meta-b"
	service.delete_save(first)
	service.delete_save(second)
	if not service.save_world({"slot": "b"}, second):
		return "could not save slot b"
	if not service.save_world({"slot": "a"}, first):
		return "could not save slot a"
	var saves := service.list_saves()
	var index_a := saves.find(first)
	var index_b := saves.find(second)
	if index_a < 0 or index_b < 0:
		return "both test slots should be listed"
	if index_a > index_b:
		return "list_saves should be sorted alphabetically"
	service.delete_save(first)
	service.delete_save(second)
	return ""


func test_save_rejects_invalid_slots() -> String:
	var service := SaveService.new()
	if service.save_world({}, ""):
		return "empty slot should be rejected"
	if service.save_world({}, "bad/slot"):
		return "slashes should be rejected"
	if service.save_world({}, "bad slot"):
		return "spaces should be rejected"
	if service.save_world({}, ".."):
		return "dot-dot should be rejected"
	if not service.load_world("../escape").is_empty():
		return "invalid slot should load as empty"
	if service.delete_save("bad slot"):
		return "invalid slot should not delete"
	if not SaveService.is_valid_slot("slot_1-test"):
		return "letters, digits, dash and underscore should be valid"
	return ""


func test_save_handles_corrupt_files() -> String:
	var service := SaveService.new()
	var slot := "test-meta-corrupt"
	service.delete_save(slot)
	if not service.save_world({"ok": true}, slot):
		return "could not create the test save"
	var path := SaveService.slot_path(slot)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "could not open the save file for corruption"
	file.store_string("{ this is not valid json")
	file.close()
	if not service.load_world(slot).is_empty():
		return "corrupt JSON should load as an empty dictionary"
	file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "could not reopen the save file"
	file.store_string(JSON.stringify({"version": 99, "state": {"money": 1.0}}))
	file.close()
	if not service.load_world(slot).is_empty():
		return "unsupported save versions should load as empty"
	service.delete_save(slot)
	return ""


func test_difficulty_presets_scale() -> String:
	var easy := Difficulty.preset("easy")
	var normal := Difficulty.preset("normal")
	var hard := Difficulty.preset("hard")
	var nightmare := Difficulty.preset("nightmare")
	if easy.spawn_multiplier >= normal.spawn_multiplier:
		return "easy should spawn fewer incidents than normal"
	if not (normal.spawn_multiplier < hard.spawn_multiplier and hard.spawn_multiplier < nightmare.spawn_multiplier):
		return "spawn multipliers should rise with difficulty"
	if easy.income_multiplier <= normal.income_multiplier:
		return "easy should earn more than normal"
	if normal.income_multiplier <= nightmare.income_multiplier:
		return "nightmare should earn less than normal"
	if easy.severity_bonus >= normal.severity_bonus or normal.severity_bonus >= nightmare.severity_bonus:
		return "severity bonus should rise with difficulty"
	if nightmare.starting_money >= normal.starting_money:
		return "nightmare should start with less money"
	return ""


func test_difficulty_falls_back_to_normal() -> String:
	var fallback := Difficulty.preset("not-a-preset")
	if fallback.id != "normal" or fallback.display_name != "Normal":
		return "unknown presets should fall back to normal"
	if not is_equal_approx(fallback.spawn_multiplier, 1.0):
		return "fallback should use normal multipliers"
	var hard := Difficulty.preset("hard")
	var data := hard.to_dict()
	if str(data["id"]) != "hard":
		return "to_dict should keep the preset id"
	if float(data["spawn_multiplier"]) != hard.spawn_multiplier:
		return "to_dict should keep the spawn multiplier"
	return ""


func test_career_goals_and_rank() -> String:
	var career := Career.new()
	var definitions: Array[Dictionary] = [
		{"id": "resolve", "text": "Resolve 3 incidents", "target": 3},
		{"id": "reputation", "text": "Keep reputation high", "target": 1},
	]
	career.set_goals(definitions)
	if career.goals.size() != 2:
		return "expected 2 goals, got %d" % career.goals.size()
	if career.is_goal_complete("resolve"):
		return "goal should start incomplete"
	career.add_progress("resolve", 2.0)
	if career.is_goal_complete("resolve"):
		return "2 of 3 should not complete the goal"
	career.add_progress("resolve", 5.0)
	if not is_equal_approx(career.goal_progress("resolve"), 3.0):
		return "progress should clamp to the target"
	if not career.is_goal_complete("resolve"):
		return "goal should be complete at the target"
	if career.all_complete():
		return "all_complete should be false while a goal is open"
	career.add_progress("reputation", 1.0)
	if not career.all_complete():
		return "all_complete should be true when every goal is done"
	if career.rank() != 0:
		return "a new career starts at rank 0"
	var starter_services := career.unlocked_unit_services()
	if not starter_services.has("police") or starter_services.has("fire"):
		return "rank 0 should only unlock police"
	career.add_xp(300)
	if career.rank() != 1:
		return "300 XP should reach rank 1"
	var services := career.unlocked_unit_services()
	if not services.has("ambulance") or services.has("fire"):
		return "rank 1 should unlock ambulance but not fire"
	career.add_xp(500)
	if not career.unlocked_unit_services().has("fire"):
		return "rank 2 should unlock fire"
	return ""


func test_career_serialisation() -> String:
	var career := Career.new()
	var definitions: Array[Dictionary] = [
		{"id": "resolve", "text": "Resolve incidents", "target": 5},
	]
	career.set_goals(definitions)
	career.add_progress("resolve", 2.0)
	career.add_xp(275)
	var restored := Career.new()
	restored.from_dict(career.to_dict())
	if restored.xp != 275:
		return "xp did not round-trip"
	if not is_equal_approx(restored.goal_progress("resolve"), 2.0):
		return "goal progress did not round-trip"
	if restored.rank() != career.rank():
		return "rank should derive from restored xp"
	if restored.goals.size() != 1 or str(restored.goals[0]["text"]) != "Resolve incidents":
		return "goal text did not round-trip"
	restored.from_dict({
		"xp": -10,
		"goals": [{"id": ""}, "junk", {"id": "late", "target": 2, "progress": 99}],
	})
	if restored.xp != 0:
		return "negative xp should clamp to 0"
	if restored.goals.size() != 1 or not is_equal_approx(restored.goal_progress("late"), 2.0):
		return "from_dict should skip invalid goals and clamp progress"
	return ""
