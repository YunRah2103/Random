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


## The dispatch list must offer the whole available fleet, not only the six
## nearest units: otherwise a call can be unstaffable when the nearby units are
## all the wrong service.
func test_available_units_never_hide_a_service() -> String:
	var sim := _make_sim()
	for i in 40:
		sim.tick(1.0)
	if sim.incidents.is_empty():
		return "no incident to check"
	var incident: Incident = sim.incidents.values()[0]
	incident.location_known = true
	var offered := sim.available_units_for(incident.id)
	if offered.is_empty():
		return "no units offered"
	var offered_ids := {}
	for id in offered:
		offered_ids[int(id)] = true
	for unit in sim.units.values():
		if unit.is_available() and not offered_ids.has(unit.id):
			return "available unit %d (%s) was hidden from the dispatch list" % [unit.id, unit.service]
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


func test_answer_call_applies_flag_effects() -> String:
	var sim := _make_sim(11)
	sim._spawn_incident()
	if sim.incidents.is_empty():
		return "no incident spawned"
	var incident: Incident = sim.incidents.values()[0]
	incident.dialogue = CallDialogue.new({
		"start": {
			"text": "Caller needs help",
			"choices": [{"text": "Coach CPR", "next": "done", "set": {"cpr_started": true}}],
		},
		"done": {"text": "Crew on the way", "choices": []},
	})
	incident.dialogue.start()
	var danger_before := incident.danger
	var node := sim.answer_call(incident.id, 0)
	if incident.danger >= danger_before:
		return "a helpful call choice should lower danger (%f -> %f)" % [danger_before, incident.danger]
	if not incident.flags.get("cpr_started", false):
		return "the dialogue flag should be folded into the incident"
	if not node.has("effect"):
		return "the answer should carry the effect summary for the UI"
	return ""


func test_recall_unit_releases_the_call() -> String:
	var sim := _make_sim(12)
	sim._spawn_incident()
	if sim.incidents.is_empty():
		return "no incident spawned"
	var incident: Incident = sim.incidents.values()[0]
	var suggested := sim.available_units_for(incident.id)
	if suggested.is_empty():
		return "no suggested unit"
	var ids: Array[int] = [int(suggested[0])]
	if not sim.dispatch_units(incident.id, ids):
		return "dispatch failed"
	if not incident.assigned_units.has(ids[0]):
		return "the unit was not assigned"
	var result := sim.recall_unit(ids[0])
	if not bool(result.get("ok", false)):
		return "recall failed: " + str(result.get("message", ""))
	if incident.assigned_units.has(ids[0]):
		return "a recalled unit should leave the incident"
	var unit: Unit = sim.units[ids[0]]
	if unit.state != "returning" and unit.state != "idle":
		return "a recalled unit should head home, got %s" % unit.state
	if unit.target_incident_id != -1:
		return "a recalled unit should drop its target"
	return ""


func test_resolution_pays_for_coordination() -> String:
	var sim := _make_sim(13)
	sim._spawn_incident()
	if sim.incidents.is_empty():
		return "no incident spawned"
	var incident: Incident = sim.incidents.values()[0]
	incident.responded_services = {"police": true, "fire": true}
	incident.stage = Incident.STAGE_RESOLVED
	incident.danger = 5.0
	var captured := {}
	sim.incident_closed.connect(func(_i: Incident, report: Dictionary) -> void: captured["report"] = report)
	var money_before := sim.economy.money
	var reputation_before := sim.economy.reputation
	sim._close_incident(incident)
	var report: Dictionary = captured.get("report", {})
	if report.is_empty():
		return "incident_closed did not carry a report"
	if float(report.get("reward", 0.0)) <= 0.0:
		return "the report should carry the cash reward"
	var parts: Dictionary = report.get("reward_parts", {})
	if float(parts.get("coordination", 0.0)) <= 0.0:
		return "two services on scene should pay a coordination bonus"
	if sim.economy.money <= money_before:
		return "the reward should be credited to the budget"
	if sim.economy.reputation < reputation_before:
		return "a successful call should not lower reputation"
	return ""


func test_shift_completes_when_goals_done() -> String:
	var sim := _make_sim(14)
	sim.career.goals.clear()
	sim.career.set_goals([
		{"id": "resolve_incidents", "text": "Resolve", "target": 1.0},
		{"id": "save_casualties", "text": "Save", "target": 1.0},
		{"id": "earn_money", "text": "Earn", "target": 100.0},
	])
	var captured := {}
	sim.shift_completed.connect(func(summary: Dictionary) -> void: captured["summary"] = summary)
	sim._spawn_incident()
	if sim.incidents.is_empty():
		return "no incident spawned"
	var incident: Incident = sim.incidents.values()[0]
	incident.stage = Incident.STAGE_RESOLVED
	incident.danger = 5.0
	sim._close_incident(incident)
	if not sim.shift_complete:
		return "completing every goal should finish the shift"
	var summary: Dictionary = captured.get("summary", {})
	if summary.is_empty():
		return "shift_completed should carry a summary"
	if int(summary.get("resolved", 0)) != 1:
		return "the summary should count the resolved call"
	if float(summary.get("earnings", 0.0)) <= 0.0:
		return "the summary should count the earnings"
	sim.begin_shift({"goals": [{"id": "resolve_incidents", "text": "Resolve", "target": 2.0}]})
	if sim.shift_complete:
		return "begin_shift should reset the completion state"
	if sim.career.goal_progress("resolve_incidents") != 0.0:
		return "new shift goals should start at zero"
	return ""


func test_snapshot_round_trip() -> String:
	var sim := _make_sim()
	for i in 12:
		sim.tick(1.0)
	sim._spawn_incident()
	if sim.incidents.is_empty():
		return "no incident to save"
	var incident: Incident = sim.incidents.values()[0]
	var unit_ids := sim.available_units_for(incident.id)
	if unit_ids.is_empty() or not sim.dispatch_units(incident.id, [unit_ids[0]]):
		return "could not dispatch a unit before saving"
	for i in 4:
		sim.tick(1.0)
	incident.danger = 37.5
	incident.progress_minutes = 4.25
	incident.flags["pursuit"] = true
	incident.action_counts["police_search"] = 1
	incident.water_supply = 55.0
	var saved_unit: Unit = sim.units[unit_ids[0]]
	saved_unit.fatigue = 33.0
	var saved_crew_ids: Array = []
	for member in saved_unit.crew_members:
		saved_crew_ids.append(member.id)
	sim.clock.set_speed(4.0)
	sim.clock.paused = true
	var snap := sim.snapshot()
	var other := Simulation.new()
	other.setup(CityMapData.generate_synthetic(5, Vector2(900, 700)), "normal", 7)
	if not other.restore(snap):
		return "restore returned false"
	if not is_equal_approx(other.clock.total_minutes, sim.clock.total_minutes):
		return "clock was not restored"
	if not is_equal_approx(other.clock.speed, 4.0) or not other.clock.paused:
		return "clock speed/pause was not restored"
	if not other.running:
		return "running state was not restored"
	if not is_equal_approx(other.economy.money, sim.economy.money):
		return "money was not restored"
	if other.units.size() != sim.units.size():
		return "unit count was not restored (%d vs %d)" % [other.units.size(), sim.units.size()]
	var restored_unit: Unit = other.units.get(saved_unit.id)
	if restored_unit == null:
		return "the dispatched unit was not restored by id"
	if restored_unit.state != saved_unit.state or restored_unit.target_incident_id != incident.id:
		return "unit state/target was not restored"
	if restored_unit.path.size() != saved_unit.path.size() or not is_equal_approx(restored_unit.fatigue, 33.0):
		return "unit path/fatigue was not restored"
	if restored_unit.crew_members.size() != saved_crew_ids.size():
		return "crew members were not restored"
	if other.incidents.size() != sim.incidents.size():
		return "incident count was not restored"
	var restored_incident: Incident = other.incidents.get(incident.id)
	if restored_incident == null or restored_incident.definition.id != incident.definition.id:
		return "the incident was not restored with its definition"
	if not is_equal_approx(restored_incident.danger, 37.5) or not is_equal_approx(restored_incident.progress_minutes, 4.25):
		return "incident danger/progress was not restored"
	if not bool(restored_incident.flags.get("pursuit", false)) or int(restored_incident.action_counts.get("police_search", 0)) != 1:
		return "incident tactical state was not restored"
	if not is_equal_approx(restored_incident.water_supply, 55.0):
		return "incident water supply was not restored"
	if not restored_incident.assigned_units.has(saved_unit.id):
		return "incident assigned units were not restored"
	if other.next_incident_id <= incident.id:
		return "next incident id was not advanced past the restored calls"
	return ""


func test_dialogue_dispatch_is_real() -> String:
	var sim := _make_sim(21)
	var definition := IncidentDefinition.from_dict("test_call", {"title": "Medical call", "kind": "medical", "services": ["ambulance"], "required_units": 1})
	var incident := Incident.new(definition, 999, 1)
	incident.position = sim.stations[2].position
	incident.dialogue = CallDialogue.new({"start": {"text": "Help", "choices": [{"text": "Dispatch an ambulance", "next": "done", "set": {"ambulance_dispatched": true}}]}, "done": {"text": "Thank you", "choices": []}})
	incident.dialogue.start()
	sim.incidents[incident.id] = incident
	var node := sim.answer_call(incident.id, 0)
	if not node.has("dispatch_status") or incident.assigned_units.size() != 1:
		return "dispatch dialogue must assign a real vehicle"
	var unit: Unit = sim.units[incident.assigned_units[0]]
	if unit.service != "ambulance" or unit.state != Unit.STATE_EN_ROUTE or unit.target_incident_id != incident.id:
		return "dialogue dispatch must route the correct service"
	return ""

func test_setup_does_not_duplicate_fleet() -> String:
	var sim := _make_sim(22)
	sim.setup(CityMapData.generate_synthetic(5, Vector2(900, 700)), "normal", 22)
	return "" if sim.units.size() == 12 and sim.incidents.is_empty() else "starting a new game must not duplicate the fleet"

func test_investigative_call_requires_location() -> String:
	var sim := _make_sim(31)
	sim.investigative_calls = true
	sim._spawn_incident()
	var incident: Incident = sim.incidents.values()[0]
	if incident.nature_known or incident.location_known:
		return "first investigative call must hide type and location"
	var ids: Array[int] = [1]
	if sim.dispatch_units(incident.id, ids):
		return "cannot dispatch to an unknown location"
	if not sim.available_units_for(incident.id).is_empty():
		return "cannot suggest a team before collecting information"
	var reply := sim.answer_call(incident.id, 0)
	if not incident.location_known or incident.nature_known or str(reply.get("text", "")).is_empty():
		return "location question must reveal only the address"
	sim.answer_call(incident.id, 0)
	if not incident.nature_known or incident.intake_choices().is_empty():
		return "nature question must reveal the scenario and its choices"
	var snapshot := incident.to_dict()
	var restored := Incident.from_dict(snapshot, incident.definition)
	if not restored.location_known or not restored.nature_known:
		return "triage state must survive saving"
	return ""


func test_dispatch_list_does_not_encode_the_answer() -> String:
	var sim := _make_sim(41)
	sim._spawn_incident()
	if sim.incidents.is_empty():
		return "no incident spawned"
	var incident: Incident = sim.incidents.values()[0]
	incident.location_known = true
	incident.nature_known = true
	var ids: Array = sim.available_units_for(incident.id)
	if ids.is_empty():
		return "no units were offered"
	# The list is every available unit, not a truncated nearest-N list: with
	# twelve units the six nearest can all be the wrong service, which would
	# leave a call unstaffable.
	var available := 0
	for unit in sim.units.values():
		if unit.is_available():
			available += 1
	if ids.size() != available:
		return "the dispatch list must offer every available unit, got %d of %d" % [ids.size(), available]
	var services := {}
	for unit_id in ids:
		if sim.units.has(unit_id):
			services[sim.units[unit_id].service] = true
	# Only four units exist per service, so a full-fleet list must span
	# services unless it is still filtered by the hidden answer key.
	if services.size() < 2:
		return "dispatch list only offers %s - it still encodes the answer" % str(services.keys())
	return ""


func test_wrong_service_dispatch_consumes_a_unit() -> String:
	var sim := _make_sim(43)
	var definition := IncidentDefinition.from_dict("wrong_service", {
		"title": "Medical call", "kind": "medical", "services": ["ambulance"], "required_units": 1,
	})
	var incident := Incident.new(definition, 999, 1)
	incident.position = sim.stations[0].position
	incident.location_known = true
	incident.nature_known = true
	sim.incidents[incident.id] = incident
	var police_id := -1
	for unit in sim.units.values():
		if unit.service == "police":
			police_id = unit.id
			break
	if police_id < 0:
		return "no police unit to test with"
	var warnings: Array[String] = []
	sim.notification.connect(func(text: String, kind: String) -> void:
		if kind == "warning":
			warnings.append(text)
	)
	var ids: Array[int] = [police_id]
	if not sim.dispatch_units(incident.id, ids):
		return "dispatching a wrong-service unit should still be possible"
	if not incident.assigned_units.has(police_id):
		return "the wrong-service unit should be assigned, not silently dropped"
	var warned := false
	for text in warnings:
		if text.contains("Wrong service"):
			warned = true
	if not warned:
		return "the player should be warned that the service cannot work the call"
	if sim.units[police_id].state != Unit.STATE_EN_ROUTE:
		return "the wrong-service unit should still consume a real response"
	return ""


func _ambulance_on_scene(sim: Simulation, incident: Incident) -> Unit:
	for unit in sim.units.values():
		if unit.service == "ambulance":
			unit.state = Unit.STATE_ON_SCENE
			unit.target_incident_id = incident.id
			if not incident.assigned_units.has(unit.id):
				incident.assigned_units.append(unit.id)
			return unit
	return null


func test_hospital_transport_holds_bed_until_arrival() -> String:
	var sim := _make_sim(41)
	sim.clock.set_speed(4.0)
	sim.career.add_goal("save_casualties", "Save", 5.0)
	sim._spawn_incident()
	var incident: Incident = sim.incidents.values()[0]
	incident.casualties = 2
	incident.flags["triaged"] = true
	var ambulance := _ambulance_on_scene(sim, incident)
	if ambulance == null:
		return "no ambulance in the fleet"
	var beds_before := sim.free_hospital_beds()
	var result := sim.perform_tactical_action(incident.id, "ambulance_transport")
	if not bool(result.get("ok", false)):
		return "transport failed: " + str(result.get("message", ""))
	if sim.free_hospital_beds() != beds_before - 1:
		return "a transport should hold one hospital bed"
	if incident.saved_casualties != 1:
		return "the incident should count the transported casualty"
	if ambulance.state != Unit.STATE_TRANSPORTING:
		return "the ambulance should be transporting, got %s" % ambulance.state
	if sim._hospital_recovery.is_empty() or bool(sim._hospital_recovery[0].get("active", true)):
		return "bed recovery must wait until the ambulance reaches the hospital"
	for i in 400:
		sim.tick(1.0)
		if ambulance.state != Unit.STATE_TRANSPORTING:
			break
	if ambulance.state == Unit.STATE_TRANSPORTING:
		return "the ambulance never reached the hospital"
	if not bool(sim._hospital_recovery[0].get("active", false)):
		return "arrival should start the bed recovery timer"
	for i in 20:
		sim.tick(1.0)
	if sim.free_hospital_beds() != beds_before:
		return "the bed should free up after recovery (%d vs %d)" % [sim.free_hospital_beds(), beds_before]
	if sim.career.goal_progress("save_casualties") < 1.0:
		return "transporting a casualty should progress the save goal"
	return ""


func test_rest_recovers_fatigue_and_blocks_busy_units() -> String:
	var sim := _make_sim(42)
	var unit: Unit = sim.units.values()[0]
	unit.fatigue = 50.0
	unit.state = Unit.STATE_IDLE
	var result := sim.rest_unit(unit.id)
	if not bool(result.get("ok", false)) or unit.state != Unit.STATE_RESTING:
		return "an idle unit should stand down for rest, got %s" % unit.state
	var fatigue_before := unit.fatigue
	for i in 10:
		sim.tick(1.0)
	if unit.fatigue >= fatigue_before:
		return "resting should recover fatigue (%f -> %f)" % [fatigue_before, unit.fatigue]
	if not bool(sim.rest_unit(unit.id).get("ok", false)) or unit.state != Unit.STATE_IDLE:
		return "waking a resting unit should return it to idle"
	unit.state = Unit.STATE_EN_ROUTE
	if bool(sim.rest_unit(unit.id).get("ok", true)):
		return "a responding unit must not be able to rest"
	return ""


func test_resolution_awards_xp() -> String:
	var sim := _make_sim(43)
	var xp_before := sim.career.xp
	sim._spawn_incident()
	var incident: Incident = sim.incidents.values()[0]
	incident.stage = Incident.STAGE_RESOLVED
	incident.danger = 5.0
	sim._close_incident(incident)
	if sim.career.xp <= xp_before:
		return "a resolved call should award career XP"
	if sim.shift_xp <= 0:
		return "the shift should track the XP gained"
	return ""


func test_shift_completion_pays_bonus() -> String:
	var sim := _make_sim(44)
	sim.career.goals.clear()
	sim.career.set_goals([{"id": "resolve_incidents", "text": "Resolve", "target": 1.0}])
	var captured := {}
	sim.shift_completed.connect(func(summary: Dictionary) -> void: captured["summary"] = summary)
	sim._spawn_incident()
	var incident: Incident = sim.incidents.values()[0]
	incident.stage = Incident.STAGE_RESOLVED
	incident.danger = 5.0
	sim._close_incident(incident)
	if not sim.shift_complete:
		return "the shift should complete when its last goal is done"
	var summary: Dictionary = captured.get("summary", {})
	if float(summary.get("bonus", 0.0)) <= 0.0:
		return "the shift summary should include the completion bonus"
	if int(summary.get("xp_gained", 0)) <= 0:
		return "the shift summary should include the XP gained"
	if sim.shift_bonus <= 0.0:
		return "the bonus should be recorded on the simulation"
	return ""


func test_pacing_accelerates_with_resolved_calls() -> String:
	var sim := _make_sim(45)
	var base := sim._pacing_multiplier()
	sim.calls_resolved = 6
	var busy := sim._pacing_multiplier()
	if busy <= base:
		return "pacing should accelerate as calls are resolved (%f -> %f)" % [base, busy]
	sim.calls_resolved = 1000
	if sim._pacing_multiplier() > Simulation.PACING_MAX:
		return "pacing must be capped"
	return ""


func test_hospitals_and_shift_counters_survive_save() -> String:
	var sim := _make_sim(46)
	sim.hospitals[0]["patients"] = 3
	sim._hospital_recovery.append({"hospital_id": 0, "minutes_left": 9.0, "unit_id": 7, "active": true})
	sim.shift_xp = 77
	sim.shift_saved_casualties = 4
	sim.shift_bonus = 123.0
	var other := Simulation.new()
	other.setup(CityMapData.generate_synthetic(5, Vector2(900, 700)), "normal", 8)
	if not other.restore(sim.snapshot()):
		return "restore failed"
	if int(other.hospitals[0].get("patients", 0)) != 3:
		return "hospital occupancy was not restored"
	if not (other.hospitals[0].get("position", null) is Vector2):
		return "hospital position should restore as a Vector2"
	if other._hospital_recovery.size() != 1 or not bool(other._hospital_recovery[0].get("active", false)):
		return "the bed recovery job was not restored"
	if other.shift_xp != 77 or other.shift_saved_casualties != 4 or not is_equal_approx(other.shift_bonus, 123.0):
		return "shift counters were not restored"
	return ""


func test_false_alarm_can_be_confessed_and_cancelled() -> String:
	var sim := _make_sim(47)
	var definition := IncidentDefinition.from_dict("false_test", {
		"kind": "crime",
		"title": "Suspicious noise",
		"intake": {"false_alarm_chance": 1.0},
	})
	var incident := Incident.new(definition, 500, 1)
	incident.position = sim.city.bounds.get_center()
	sim.incidents[incident.id] = incident
	sim._prepare_intake(incident)
	if not incident.false_alarm:
		return "a guaranteed false-alarm chance should mark the call"
	incident.intake_follow_ups = [{
		"id": "probe", "question": "What do you see?", "reply": "Nothing.", "probe": true,
	}]
	var probe: Dictionary = {}
	for choice in incident.intake_choices():
		if str(choice.get("intake", "")) == "follow_up":
			probe = choice
			break
	if probe.is_empty():
		return "the follow-up probe should be offered"
	incident.answer_intake(probe)
	if not incident.false_alarm_confessed:
		return "a probe follow-up should let the caller confess"
	var cancel: Dictionary = {}
	for choice in incident.intake_choices():
		if str(choice.get("intake", "")) == "cancel":
			cancel = choice
	if cancel.is_empty():
		return "a confessed false alarm should offer a cancel choice"
	var result := incident.answer_intake(cancel)
	if not bool(result.get("cancel", false)) or incident.stage != Incident.STAGE_RESOLVED:
		return "cancelling should resolve the call without units"
	return ""
