extends RefCounted


func _definition(kind: String, services: Array[String]) -> IncidentDefinition:
	return IncidentDefinition.from_dict("test_" + kind, {
		"kind": kind,
		"title": "Test " + kind,
		"weight": 1.0,
		"services": services,
		"required_units": 1,
		"base_resolve_minutes": 30.0,
		"deterioration_rate": 1.0,
		"dialogue": {"start": {"text": "Test call", "choices": []}},
	})


func _incident(kind: String, services: Array[String]) -> Incident:
	return Incident.new(_definition(kind, services), 1, 2)


func _find(rows: Array[Dictionary], action_id: String) -> Dictionary:
	for row in rows:
		if row["id"] == action_id:
			return row
	return {}


func test_police_actions_require_units_on_scene() -> String:
	var incident := _incident("crime", ["police"])
	var rows := incident.available_actions({})
	var pursuit := _find(rows, "police_pursuit")
	if pursuit.is_empty():
		return "pursuit action is missing"
	if pursuit["enabled"]:
		return "pursuit should need a police unit on scene"
	rows = incident.available_actions({"police": 1})
	if not _find(rows, "police_pursuit")["enabled"]:
		return "pursuit should be enabled with one police unit"
	return ""


func test_pursuit_enables_arrest_and_arrest_reduces_danger() -> String:
	var incident := _incident("crime", ["police"])
	var services := {"police": 1}
	if _find(incident.available_actions(services), "police_arrest")["enabled"]:
		return "arrest should require a pursuit first"
	var danger_before := incident.danger
	var pursuit := incident.perform_action("police_pursuit", services)
	if not pursuit["ok"]:
		return "pursuit failed: " + str(pursuit["message"])
	if not incident.flags.get("pursuit", false):
		return "pursuit flag was not set"
	if incident.danger <= danger_before:
		return "pursuit should raise danger"
	var arrest := incident.perform_action("police_arrest", services)
	if not arrest["ok"]:
		return "arrest failed: " + str(arrest["message"])
	if not incident.flags.get("custody", false):
		return "custody flag was not set"
	if incident.danger >= danger_before:
		return "arrest should reduce danger below the starting value"
	return ""


func test_roadblock_needs_two_police_units() -> String:
	var incident := _incident("crime", ["police"])
	if _find(incident.available_actions({"police": 1}), "police_roadblock")["enabled"]:
		return "roadblock should need two police units"
	var result := incident.perform_action("police_roadblock", {"police": 2})
	if not result["ok"]:
		return "roadblock failed with two units: " + str(result["message"])
	if not incident.flags.get("roadblock", false):
		return "roadblock flag was not set"
	return ""


func test_cooldown_blocks_and_decays() -> String:
	var incident := _incident("crime", ["police"])
	var services := {"police": 1}
	if not incident.perform_action("police_search", services)["ok"]:
		return "first search failed"
	if incident.perform_action("police_search", services)["ok"]:
		return "second search should be on cooldown"
	incident.tick(2.5, 1)
	var third := incident.perform_action("police_search", services)
	if not third["ok"]:
		return "search should work after the cooldown: " + str(third["message"])
	return ""


func test_fire_water_management() -> String:
	var incident := _incident("fire", ["fire"])
	var services := {"fire": 1}
	var water := incident.perform_action("fire_water", services)
	if not water["ok"]:
		return "water attack failed: " + str(water["message"])
	if incident.water_supply >= Incident.MAX_WATER:
		return "water should be consumed"
	incident.water_supply = 5.0
	incident.action_cooldowns.clear()
	if _find(incident.available_actions(services), "fire_water")["enabled"]:
		return "water attack should be blocked without water"
	var refill := incident.perform_action("fire_refill", services)
	if not refill["ok"]:
		return "refill failed: " + str(refill["message"])
	if incident.water_supply < Incident.MAX_WATER:
		return "refill should fill the tank"
	return ""


func test_service_kind_gating() -> String:
	var medical := _incident("medical", ["ambulance"])
	var rows := medical.available_actions({"police": 2, "fire": 2, "ambulance": 1})
	if not _find(rows, "fire_water").is_empty():
		return "fire actions should not apply to medical calls"
	if not _find(rows, "police_pursuit").is_empty():
		return "police actions should not apply to medical calls"
	if _find(rows, "ambulance_triage").is_empty():
		return "ambulance actions are missing on a medical call"
	return ""


func test_ambulance_triage_treat_transport() -> String:
	var incident := _incident("medical", ["ambulance"])
	var services := {"ambulance": 1}
	if _find(incident.available_actions(services), "ambulance_treat")["enabled"]:
		return "treatment should require triage"
	if not incident.perform_action("ambulance_triage", services)["ok"]:
		return "triage failed"
	if not incident.perform_action("ambulance_treat", services)["ok"]:
		return "treatment failed"
	incident.action_cooldowns.clear()
	var transport := incident.perform_action("ambulance_transport", services)
	if not transport["ok"]:
		return "transport failed: " + str(transport["message"])
	if not transport["transport"]:
		return "transport should request hospital movement"
	return ""


func test_simulation_hospitals() -> String:
	var sim := Simulation.new()
	if not sim.setup(CityMapData.generate_synthetic(3, Vector2(700, 500)), "normal", 7):
		return "simulation setup failed"
	if sim.hospitals.size() != 2:
		return "expected 2 hospitals, got %d" % sim.hospitals.size()
	if sim.free_hospital_beds() != 24:
		return "expected 24 free beds, got %d" % sim.free_hospital_beds()
	if sim.find_nearest_hospital(Vector2(10, 10)) < 0:
		return "nearest hospital lookup failed"
	return ""
