extends RefCounted


func _make_sim() -> Simulation:
	var sim := Simulation.new()
	sim.setup(CityMapData.generate_synthetic(5, Vector2(900, 700)), "normal", 42)
	sim.start()
	return sim


func test_recruitment_pools_exist() -> String:
	var sim := _make_sim()
	if sim.recruitment_pools.size() != 3:
		return "expected hiring pools for 3 services, got %d" % sim.recruitment_pools.size()
	for service in Simulation.SERVICES:
		var pool: Recruitment = sim.recruitment_pools[service]
		if pool == null or pool.count() == 0:
			return "empty hiring pool for " + service
		for member in pool.candidates:
			if member.service != service:
				return "candidate service mismatch in " + service
	return ""


func test_hire_candidate_costs_money_and_fills_a_seat() -> String:
	var sim := _make_sim()
	sim.economy.money = 100000.0
	var pool: Recruitment = sim.recruitment_pools["police"]
	var candidate: CrewMember = pool.candidates[0]
	var candidate_id := candidate.id
	var unit: Unit = sim._unit_with_open_seat("police")
	if unit == null:
		return "no police unit with an open seat"
	var crew_before := unit.crew_members.size()
	var money_before := sim.economy.money
	var result := sim.hire_candidate("police", candidate_id)
	if not bool(result["ok"]):
		return "hire failed: " + str(result["message"])
	if unit.crew_members.size() != crew_before + 1:
		return "the hired crew member was not added to a unit"
	if sim.economy.money >= money_before:
		return "hiring should cost money"
	if pool.find_candidate(candidate_id) != null:
		return "the candidate should leave the pool after hiring"
	return ""


func test_hire_fails_without_money() -> String:
	var sim := _make_sim()
	sim.economy.money = 0.0
	var pool: Recruitment = sim.recruitment_pools["fire"]
	if bool(sim.hire_candidate("fire", pool.candidates[0].id)["ok"]):
		return "hiring should fail without money"
	return ""


func test_equipment_purchase_and_effects() -> String:
	var sim := _make_sim()
	sim.economy.money = 100000.0
	sim.career.xp = 100000
	var unit: Unit = sim.units.values()[0]
	var chosen := ""
	for row in sim.management_equipment_rows(unit.id):
		if bool(row["enabled"]):
			chosen = str(row["id"])
			break
	if chosen.is_empty():
		return "no affordable equipment even with money and rank"
	var money_before := sim.economy.money
	var result := sim.purchase_equipment(unit.id, chosen)
	if not bool(result["ok"]):
		return "equipment purchase failed: " + str(result["message"])
	if not unit.equipment.has(chosen):
		return "equipment was not added to the unit"
	if sim.economy.money >= money_before:
		return "equipment should cost money"
	if bool(sim.purchase_equipment(unit.id, chosen)["ok"]):
		return "buying the same equipment twice should fail"
	return ""


func test_equipment_requires_rank() -> String:
	var sim := _make_sim()
	sim.economy.money = 1000000.0
	var gated := ""
	for item_id in EquipmentCatalog.item_ids():
		if EquipmentCatalog.rank_required(item_id) > 0:
			gated = item_id
			break
	if gated.is_empty():
		return ""
	var unit: Unit = sim.units.values()[0]
	if bool(sim.purchase_equipment(unit.id, gated)["ok"]):
		return "a rank-gated item should not be purchasable at rank 0"
	return ""


func test_training_increases_crew_experience() -> String:
	var sim := _make_sim()
	sim.economy.money = 100000.0
	var unit: Unit = sim.units.values()[0]
	var program := ""
	for row in sim.management_training_rows(unit.id):
		if bool(row["enabled"]):
			program = str(row["id"])
			break
	if program.is_empty():
		return "no affordable training program"
	var xp_before := 0.0
	for member in unit.crew_members:
		xp_before += member.experience + float(member.level) * 100.0
	var result := sim.train_unit(unit.id, program)
	if not bool(result["ok"]):
		return "training failed: " + str(result["message"])
	var xp_after := 0.0
	for member in unit.crew_members:
		xp_after += member.experience + float(member.level) * 100.0
	if xp_after <= xp_before:
		return "training should grant crew experience"
	return ""
