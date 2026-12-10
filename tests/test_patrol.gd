extends RefCounted


func _make_sim() -> Simulation:
	var sim := Simulation.new()
	sim.setup(CityMapData.generate_synthetic(5, Vector2(900, 700)), "normal", 42)
	sim.start()
	return sim


func test_assign_and_cancel_patrol() -> String:
	var sim := _make_sim()
	var unit: Unit = sim.units.values()[0]
	var result := sim.assign_patrol(unit.id)
	if not bool(result["ok"]):
		return "assign failed: " + str(result["message"])
	if unit.state != "patrolling":
		return "unit should be patrolling, got " + unit.state
	if not sim.unit_patrolling(unit.id):
		return "patrol assignment is missing"
	if unit.path.is_empty():
		return "the first patrol leg has no path"
	if not sim.cancel_patrol(unit.id):
		return "cancel returned false"
	if sim.unit_patrolling(unit.id):
		return "the assignment should be gone after cancel"
	if unit.state != "idle":
		return "the unit should be idle after cancel, got " + unit.state
	return ""


func test_patrol_continues_after_a_leg() -> String:
	var sim := _make_sim()
	sim.auto_dispatch_enabled = false
	var unit: Unit = sim.units.values()[0]
	if not bool(sim.assign_patrol(unit.id, 4)["ok"]):
		return "assign failed"
	var first_path := unit.path
	for i in 600:
		sim.tick(1.0)
		if sim.unit_patrolling(unit.id) and unit.path != first_path:
			return ""
	return "the patrol never started a new leg"


func test_patrol_auto_dispatches_to_a_nearby_incident() -> String:
	var sim := _make_sim()
	var unit: Unit = sim.units.values()[0]
	if not bool(sim.assign_patrol(unit.id, 4)["ok"]):
		return "assign failed"
	var definition := IncidentDefinition.from_dict("patrol_test", {
		"kind": "crime", "title": "Patrol test call", "weight": 1.0,
		"services": [unit.service], "required_units": 1,
		"base_resolve_minutes": 30.0, "deterioration_rate": 0.5,
		"dialogue": {"start": {"text": "Test", "choices": []}},
	})
	var incident := Incident.new(definition, 999, 1)
	incident.position = unit.position
	incident.road_node = sim.network.nearest_node(unit.position)
	sim.incidents[999] = incident
	sim.tick(1.0)
	if not sim.incidents.has(999):
		return "the test incident vanished"
	if unit.target_incident_id != 999:
		return "the patrolling unit was not auto-dispatched to the nearby call"
	if sim.unit_patrolling(unit.id):
		return "patrol assignment should end when the unit is dispatched"
	return ""


func test_assign_fails_for_a_busy_unit() -> String:
	var sim := _make_sim()
	var unit: Unit = sim.units.values()[0]
	unit.state = "on_scene"
	if bool(sim.assign_patrol(unit.id)["ok"]):
		return "a busy unit should not start a patrol"
	return ""
