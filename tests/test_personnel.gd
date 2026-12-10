extends RefCounted


func _make_sim() -> Simulation:
	var sim := Simulation.new()
	sim.setup(CityMapData.generate_synthetic(5, Vector2(900, 700)), "normal", 42)
	sim.start()
	return sim


func test_units_have_individual_crew() -> String:
	var sim := _make_sim()
	var seen := {}
	for unit in sim.units.values():
		if unit.crew_members.is_empty() or unit.crew_members.size() > unit.crew_max:
			return "unit %d crew count out of range: %d/%d" % [unit.id, unit.crew_members.size(), unit.crew_max]
		if unit.crew != unit.crew_members.size():
			return "unit %d crew counter is out of sync" % unit.id
		for member in unit.crew_members:
			if seen.has(member.id):
				return "duplicate crew id %d" % member.id
			seen[member.id] = true
			if member.service != unit.service:
				return "crew service %s does not match unit %s" % [member.service, unit.service]
			if member.effective_skill() < 0.0 or member.effective_skill() > 100.0:
				return "crew effective skill out of range"
	return ""


func test_crew_fatigue_follows_unit() -> String:
	var sim := _make_sim()
	var unit: Unit = sim.units.values()[0]
	for i in 30:
		sim.tick(1.0)
	for member in unit.crew_members:
		if absf(member.fatigue - unit.fatigue) > 0.001:
			return "crew fatigue drifted from the unit (%f vs %f)" % [member.fatigue, unit.fatigue]
	return ""


func test_skill_scales_tactical_effect() -> String:
	var definition := IncidentDefinition.from_dict("skill_test", {
		"kind": "crime", "title": "Skill test", "weight": 1.0, "services": ["police"],
		"required_units": 1, "base_resolve_minutes": 60.0, "deterioration_rate": 0.1,
		"dialogue": {"start": {"text": "x", "choices": []}},
	})
	var low := Incident.new(definition, 1, 1)
	var high := Incident.new(definition, 2, 1)
	var services := {"police": 1}
	if not low.perform_action("police_search", services, 0.6)["ok"]:
		return "low-skill action failed"
	if not high.perform_action("police_search", services, 1.4)["ok"]:
		return "high-skill action failed"
	if high.progress_minutes <= low.progress_minutes:
		return "higher skill should add more progress (%f vs %f)" % [high.progress_minutes, low.progress_minutes]
	if high.danger >= low.danger:
		return "higher skill should reduce danger more (%f vs %f)" % [high.danger, low.danger]
	return ""


func test_game_modes_seed_the_simulation() -> String:
	var sim := Simulation.new()
	var modes := GameModes.new("sandbox", "easy")
	modes.configure_sandbox({"starting_money": 123456})
	if not sim.setup(CityMapData.generate_synthetic(2, Vector2(600, 500)), "easy", 7, modes):
		return "setup with game modes failed"
	if not is_equal_approx(sim.economy.money, 123456.0):
		return "sandbox starting money not applied: %f" % sim.economy.money
	if not is_equal_approx(sim.spawn_multiplier, modes.spawn_multiplier()):
		return "spawn multiplier not applied"
	return ""


func test_specialist_purchase_and_bonus() -> String:
	var sim := _make_sim()
	sim.economy.money = 1000000.0
	sim.career.xp = 100000
	var station: Station = sim.stations[0]
	var before := sim.economy.money
	var result := sim.purchase_specialist(station.id, "k9")
	if not bool(result["ok"]):
		return "purchase failed: " + str(result["message"])
	if not station.specialist_ids.has("k9"):
		return "specialist was not attached to the station"
	if sim.economy.money >= before:
		return "a specialist purchase should cost money"
	if SpecialistUnits.action_bonus(station.specialist_ids, "police_search") <= 0.0:
		return "k9 should boost police search"
	if bool(sim.purchase_specialist(station.id, "k9")["ok"]):
		return "a duplicate purchase should fail"
	return ""


func test_specialist_purchase_is_gated() -> String:
	var sim := _make_sim()
	sim.economy.money = 10.0
	var station: Station = sim.stations[0]
	if bool(sim.purchase_specialist(station.id, "swat")["ok"]):
		return "purchase should fail without money or rank"
	if station.specialist_ids.size() != 0:
		return "a failed purchase must not attach the specialist"
	return ""
