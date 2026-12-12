extends RefCounted
## Investigative call intake: scenario-specific openings, caller personalities,
## uncertain addresses, optional follow-ups, escalation, false alarms and
## dispatch-before-nature. Pure logic plus the Simulation integration.

const CALL_ID := 500


func _make_sim(seed_value: int = 42) -> Simulation:
	var sim := Simulation.new()
	sim.setup(CityMapData.generate_synthetic(5, Vector2(900, 700)), "normal", seed_value)
	sim.start()
	return sim


func _definition(overrides: Dictionary = {}) -> IncidentDefinition:
	var data := {
		"title": "Test call",
		"kind": "crime",
		"services": ["police"],
		"required_units": 1,
		"dialogue": {
			"start": {
				"text": "Someone is breaking in downstairs.",
				"choices": [{"text": "Ask for details", "next": "done", "set": {"detail_confirmed": true}}],
			},
			"done": {"text": "Thank you.", "choices": []},
		},
	}
	for key in overrides:
		data[key] = overrides[key]
	return IncidentDefinition.from_dict("test_call", data)


func _incident(sim: Simulation, definition: IncidentDefinition) -> Incident:
	var incident := Incident.new(definition, CALL_ID, 2)
	incident.position = sim.stations[0].position
	incident.dialogue.start()
	sim.incidents[incident.id] = incident
	return incident


func _intake_index(incident: Incident, intake: String) -> int:
	var choices := incident.intake_choices()
	for index in choices.size():
		if str(choices[index].get("intake", "")) == intake:
			return index
	return -1


func test_scenario_opening_and_caller_personality() -> String:
	var definition := _definition({"caller": {"name": "Worried neighbour", "mood": "panicking"}})
	var incident := Incident.new(definition, 7, 1)
	incident.dialogue.start()
	incident.begin_intake("Main Street, Mitte", Incident.ADDRESS_EXACT, false, 7)
	if not incident.caller_intro.begins_with("Someone is breaking in"):
		return "opening should come from the scenario, got '%s'" % incident.caller_intro
	if incident.caller_persona != "Worried neighbour":
		return "curated persona was not used, got '%s'" % incident.caller_persona
	if incident.caller_mood != "panicking":
		return "curated mood was not used, got '%s'" % incident.caller_mood
	if not incident.caller_label().contains("Worried neighbour"):
		return "caller label should name the persona"
	var voice := incident.voice_profile()
	if float(voice.get("pitch", 0.0)) <= 1.0:
		return "a panicking caller should have a raised voice profile"
	return ""


func test_uncertain_address_improves_through_questions() -> String:
	var definition := _definition()
	var incident := Incident.new(definition, 3, 1)
	incident.dialogue.start()
	incident.begin_intake("Corner of Main and 4th", Incident.ADDRESS_UNKNOWN, false, 3)
	if incident.location_known:
		return "an unknown address must start unusable"
	var location_index := _intake_index(incident, "location")
	if location_index < 0:
		return "no location question offered"
	incident.answer_intake(incident.intake_choices()[location_index])
	if not incident.location_known or incident.address_confidence != Incident.ADDRESS_APPROXIMATE:
		return "asking the address should give at most an approximate fix"
	if _intake_index(incident, "location_refine") < 0:
		return "an approximate address should offer a refinement question"
	incident.answer_intake(incident.intake_choices()[_intake_index(incident, "location_refine")])
	if incident.address_confidence != Incident.ADDRESS_EXACT:
		return "the landmark answer should confirm the address"
	return ""


func test_optional_follow_up_applies_effect_once() -> String:
	var sim := _make_sim(51)
	var definition := _definition({"intake": {"follow_ups": [
		{"id": "armed", "question": "Is he armed?", "reply": "Yes, a knife.", "set": {"weapon_reported": true}},
	]}})
	var incident := _incident(sim, definition)
	incident.begin_intake("Main Street", Incident.ADDRESS_EXACT, true, 1)
	var danger_before := incident.danger
	var index := _intake_index(incident, "follow_up")
	if index < 0:
		return "the curated follow-up was not offered"
	var node := sim.answer_call(incident.id, index)
	if str(node.get("text", "")) != "Yes, a knife.":
		return "the follow-up reply was not shown"
	if not incident.flags.get("weapon_reported", false):
		return "the follow-up flag was not folded into the incident"
	if incident.danger <= danger_before:
		return "a weapon report should raise danger through the call effect"
	if _intake_index(incident, "follow_up") >= 0:
		return "a follow-up must not be repeatable"
	return ""


func test_repeated_delay_escalates_and_keeps_rough_location() -> String:
	var definition := _definition()
	var incident := Incident.new(definition, 4, 2)
	incident.dialogue.start()
	incident.begin_intake("Station Road", Incident.ADDRESS_UNKNOWN, false, 4)
	for i in 2:
		var index := _intake_index(incident, "delay")
		if index < 0:
			return "delay option missing on attempt %d" % (i + 1)
		incident.answer_intake(incident.intake_choices()[index])
	if not incident.caller_left:
		return "two delays without a location should make the caller hang up"
	if not incident.location_known or incident.address_confidence != Incident.ADDRESS_APPROXIMATE:
		return "a hang-up should keep the cell-ping location dispatchable"
	if not incident.intake_choices().is_empty():
		return "a dead line should not keep offering choices"
	return ""


func test_false_alarm_confession_and_cancel() -> String:
	var definition := _definition({"intake": {"follow_ups": [
		{"id": "look", "question": "What exactly can you see?", "reply": "Nothing clear.", "probe": true},
	]}})
	var incident := Incident.new(definition, 5, 1)
	incident.dialogue.start()
	incident.begin_intake("Main Street", Incident.ADDRESS_EXACT, true, 5)
	incident.false_alarm = true
	var index := _intake_index(incident, "follow_up")
	incident.answer_intake(incident.intake_choices()[index])
	if not incident.false_alarm_confessed:
		return "a probe on a false alarm should let the caller confess"
	if _intake_index(incident, "cancel") < 0:
		return "a confessed false alarm should offer a cancel choice"
	var cancel_index := _intake_index(incident, "cancel")
	var result := incident.answer_intake(incident.intake_choices()[cancel_index])
	if not bool(result.get("cancel", false)) or incident.stage != Incident.STAGE_RESOLVED:
		return "cancelling should resolve the call without units"
	return ""


func test_dispatch_is_possible_before_nature_known() -> String:
	var sim := _make_sim(52)
	var definition := _definition()
	var incident := _incident(sim, definition)
	incident.begin_intake("Main Street", Incident.ADDRESS_EXACT, true, 1)
	if incident.nature_known:
		return "test needs the nature hidden"
	var candidates := sim.available_units_for(incident.id)
	if candidates.is_empty():
		return "nearby units should be offered once the location is known"
	var ids: Array[int] = [int(candidates[0])]
	if not sim.dispatch_units(incident.id, ids):
		return "dispatching to investigate must be allowed before the nature is known"
	if not incident.assigned_units.has(ids[0]):
		return "the dispatched unit was not assigned"
	return ""


func test_intake_state_survives_save_load() -> String:
	var definition := _definition({"intake": {"follow_ups": [
		{"id": "armed", "question": "Is he armed?", "reply": "A knife.", "set": {"weapon_reported": true}},
	]}})
	var incident := Incident.new(definition, 6, 2)
	incident.dialogue.start()
	incident.begin_intake("Main Street", Incident.ADDRESS_APPROXIMATE, true, 6)
	incident.answer_intake(incident.intake_choices()[_intake_index(incident, "follow_up")])
	var restored := Incident.from_dict(incident.to_dict(), definition)
	if restored.address_confidence != Incident.ADDRESS_APPROXIMATE:
		return "address confidence was not restored"
	if restored.caller_persona != incident.caller_persona or restored.caller_mood != incident.caller_mood:
		return "caller personality was not restored"
	if not restored.intake_asked.has("armed"):
		return "asked follow-ups were not restored"
	if restored.intake_follow_ups.size() != incident.intake_follow_ups.size():
		return "follow-up list was not restored"
	return ""


func test_approximate_address_costs_search_time() -> String:
	var sim := _make_sim(53)
	var definition := _definition()
	var incident := _incident(sim, definition)
	incident.begin_intake("Main Street", Incident.ADDRESS_APPROXIMATE, true, 1)
	incident.nature_known = true
	var unit: Unit = sim.units[sim.units.keys()[0]]
	unit.state = Unit.STATE_ON_SCENE
	unit.target_incident_id = incident.id
	incident.assigned_units.append(unit.id)
	sim.tick(1.0)
	if not incident.flags.get("address_search_started", false):
		return "an approximate address should make the crew search on arrival"
	return ""


func test_false_alarm_closes_without_reward() -> String:
	var sim := _make_sim(54)
	var definition := _definition()
	var incident := _incident(sim, definition)
	incident.begin_intake("Main Street", Incident.ADDRESS_EXACT, true, 1)
	incident.nature_known = true
	incident.false_alarm = true
	var unit: Unit = sim.units[sim.units.keys()[0]]
	unit.state = Unit.STATE_ON_SCENE
	unit.target_incident_id = incident.id
	incident.assigned_units.append(unit.id)
	var captured := {}
	sim.incident_closed.connect(func(_i: Incident, report: Dictionary) -> void: captured["report"] = report)
	for i in 12:
		sim.tick(1.0)
		if not sim.incidents.has(incident.id):
			break
	if sim.incidents.has(incident.id):
		return "a confirmed false alarm should close once the crew checks"
	var report: Dictionary = captured.get("report", {})
	if not bool(report.get("false_alarm", false)):
		return "the report should mark the false alarm"
	if not is_zero_approx(float(report.get("reward", -1.0))):
		return "a false alarm must not pay a reward"
	return ""
