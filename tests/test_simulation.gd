extends RefCounted


func _make_sim(seed_value: int = 42) -> Simulation:
	var sim := Simulation.new()
	sim.setup(CityMapData.generate_synthetic(5, Vector2(900, 700)), "normal", seed_value)
	sim.start()
	return sim


func test_setup_builds_world() -> String:
	var sim := _make_sim()
	if not sim.network.is_built():
		return "road network was not built"
	if sim.units.size() != 12:
		return "expected 12 units, got %d" % sim.units.size()
	if sim.stations.size() != 3:
		return "expected one station per service, got %d" % sim.stations.size()
	if sim.clock == null or sim.economy == null or sim.generator == null:
		return "meta or generator systems missing"
	if sim.path_queue == null:
		return "background path queue was not created"
	if sim.economy.unit_upkeep_per_hour <= 0.0:
		return "fleet upkeep was not configured"
	return ""


func test_time_advances_and_incidents_spawn() -> String:
	var sim := _make_sim()
	for i in 40:
		sim.tick(1.0)
	if sim.clock.total_minutes <= 8.0 * 60.0:
		return "clock did not advance"
	if sim.incidents.is_empty():
		return "no incident spawned after ~10 game minutes"
	return ""


func test_dispatch_moves_a_unit_to_the_scene() -> String:
	var sim := _make_sim()
	for i in 40:
		sim.tick(1.0)
	if sim.incidents.is_empty():
		return "no incident to dispatch"
	var id: int = sim.incidents.keys()[0]
	var suggested: Array = sim.available_units_for(id)
	if suggested.is_empty():
		return "no available unit was suggested"
	var ids: Array[int] = [int(suggested[0])]
	if not sim.dispatch_units(id, ids):
		return "dispatch_units returned false"
	var unit: Unit = sim.units[ids[0]]
	if unit.state != "en_route":
		return "unit should be en_route after dispatch, got %s" % unit.state
	if unit.target_incident_id != id:
		return "unit target was not set"
	var arrived := false
	for i in 240:
		sim.tick(1.0)
		if not sim.units.has(ids[0]):
			break
		var state: String = sim.units[ids[0]].state
		if state in ["on_scene", "returning", "idle"]:
			arrived = true
			break
	if not arrived:
		return "unit never reached the incident"
	return ""


func test_economy_moves_with_time() -> String:
	var sim := _make_sim()
	var start := sim.economy.money
	for i in 60:
		sim.tick(1.0)
	if is_equal_approx(sim.economy.money, start):
		return "money should change as time passes"
	return ""


func test_snapshot_round_trip() -> String:
	var sim := _make_sim()
	for i in 10:
		sim.tick(1.0)
	var snap := sim.snapshot()
	var other := Simulation.new()
	other.setup(CityMapData.generate_synthetic(5, Vector2(900, 700)), "normal", 42)
	if not other.restore(snap):
		return "restore returned false"
	if not is_equal_approx(other.clock.total_minutes, sim.clock.total_minutes):
		return "clock was not restored"
	if not is_equal_approx(other.economy.money, sim.economy.money):
		return "money was not restored"
	if other.units.size() != sim.units.size():
		return "units were not restored"
	return ""
