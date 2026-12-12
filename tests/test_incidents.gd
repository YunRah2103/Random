extends RefCounted
## Tests for the Incidents module: catalog, weighted selection, danger evolution,
## resolution/failure and branching call dialogue.

const CATALOG_PATH := "res://data/incidents/incidents.json"


func test_catalog_loads() -> String:
	var catalog := IncidentDefinition.load_catalog(CATALOG_PATH)
	if catalog.size() < 20:
		return "expected at least 20 incidents, got %d" % catalog.size()
	var kinds := {}
	for key in catalog.keys():
		var definition: IncidentDefinition = catalog[key]
		if definition.id != str(key):
			return "catalog key %s does not match definition id %s" % [str(key), definition.id]
		kinds[definition.kind] = true
		if definition.title.is_empty():
			return "incident %s has no title" % definition.id
		if definition.services.is_empty():
			return "incident %s has no services" % definition.id
		if definition.required_units < 1:
			return "incident %s has no required units" % definition.id
		if not definition.dialogue.has("start"):
			return "incident %s has no start node" % definition.id
		var start: Variant = definition.dialogue["start"]
		if not (start is Dictionary) or str(start.get("text", "")).is_empty():
			return "incident %s has an empty start node" % definition.id
		for node_id in definition.dialogue.keys():
			var node: Dictionary = definition.dialogue[node_id]
			for choice in node.get("choices", []):
				var next_id := str(choice.get("next", ""))
				if not next_id.is_empty() and not definition.dialogue.has(next_id):
					return "incident %s: %s points to missing node %s" % [definition.id, str(node_id), next_id]
	for kind in IncidentDefinition.KINDS:
		if not kinds.has(kind):
			return "catalog is missing kind %s" % kind
	return ""


func test_catalog_has_deep_dialogues() -> String:
	var catalog := IncidentDefinition.load_catalog(CATALOG_PATH)
	var deep := 0
	for key in catalog.keys():
		var definition: IncidentDefinition = catalog[key]
		if definition.dialogue.size() >= 5:
			deep += 1
	if deep < 3:
		return "expected at least 3 deeply branching dialogues, got %d" % deep
	return ""


func test_catalog_dialogues_are_playable() -> String:
	var catalog := IncidentDefinition.load_catalog(CATALOG_PATH)
	for key in catalog.keys():
		var definition: IncidentDefinition = catalog[key]
		var dialogue := CallDialogue.new(definition.dialogue)
		dialogue.start()
		var steps := 0
		while not dialogue.is_finished() and steps < 64:
			var options := dialogue.choices()
			if options.is_empty():
				return "%s: unfinished dialogue exposes no choices" % definition.id
			var first: Dictionary = options[0]
			dialogue.choose(int(first["id"]))
			steps += 1
		if not dialogue.is_finished():
			return "%s: dialogue did not finish within 64 choices" % definition.id
	return ""


func test_definition_coercion() -> String:
	var definition := IncidentDefinition.from_dict("bad_data", {
		"kind": "alien",
		"weight": -5.0,
		"services": ["police", "wizard"],
		"required_units": 0,
		"base_resolve_minutes": -2.0,
		"deterioration_rate": -1.0,
		"dialogue": "not a dialogue",
	})
	if definition.kind != "crime":
		return "unknown kind should fall back to crime, got %s" % definition.kind
	if definition.weight < 0.0:
		return "weight should be clamped to >= 0"
	if definition.services.size() != 1 or definition.services[0] != "police":
		return "services should be filtered to known ones, got %s" % str(definition.services)
	if definition.required_units != 1:
		return "required_units should be at least 1"
	if definition.base_resolve_minutes < 1.0:
		return "base_resolve_minutes should be at least 1"
	if definition.deterioration_rate < 0.0:
		return "deterioration_rate should be >= 0"
	if not definition.dialogue.has("start"):
		return "invalid dialogue should get a fallback start node"
	return ""


func test_weighted_pick_deterministic() -> String:
	var catalog := IncidentDefinition.load_catalog(CATALOG_PATH)
	var first := IncidentGenerator.new(catalog, _seeded_rng(1234))
	var second := IncidentGenerator.new(catalog, _seeded_rng(1234))
	for hour in [0, 3, 8, 12, 17, 22]:
		var a := first.pick_definition(hour)
		var b := second.pick_definition(hour)
		if a == null or b == null:
			return "pick_definition returned null at hour %d" % hour
		if a.id != b.id:
			return "hour %d picked %s vs %s" % [hour, a.id, b.id]
	return ""


func test_time_of_day_weights() -> String:
	var catalog := IncidentDefinition.load_catalog(CATALOG_PATH)
	if not catalog.has("bank_robbery") or not catalog.has("highway_pileup"):
		return "catalog is missing expected incidents"
	var generator := IncidentGenerator.new(catalog, _seeded_rng(7))
	var crime: IncidentDefinition = catalog["bank_robbery"]
	var collision: IncidentDefinition = catalog["highway_pileup"]
	if generator.weight_for(crime, 2) <= generator.weight_for(crime, 12):
		return "crime should weigh more at night"
	if generator.weight_for(collision, 8) <= generator.weight_for(collision, 3):
		return "collisions should weigh more at rush hour"
	return ""


func test_spawn_interval() -> String:
	var catalog := IncidentDefinition.load_catalog(CATALOG_PATH)
	var easy := IncidentGenerator.new(catalog, _seeded_rng(99))
	var hard := IncidentGenerator.new(catalog, _seeded_rng(99))
	var easy_delay := easy.next_spawn_minutes(12, 0.5)
	var hard_delay := hard.next_spawn_minutes(12, 2.0)
	if easy_delay < IncidentGenerator.MIN_SPAWN_MINUTES or easy_delay > IncidentGenerator.MAX_SPAWN_MINUTES:
		return "easy delay out of range: %f" % easy_delay
	if hard_delay < IncidentGenerator.MIN_SPAWN_MINUTES or hard_delay > IncidentGenerator.MAX_SPAWN_MINUTES:
		return "hard delay out of range: %f" % hard_delay
	if hard_delay >= easy_delay:
		return "higher difficulty should spawn sooner (%f vs %f)" % [hard_delay, easy_delay]
	return ""


func test_generate_incident() -> String:
	var catalog := IncidentDefinition.load_catalog(CATALOG_PATH)
	var city := CityMapData.from_dict({
		"id": "test-city",
		"bounds": {"x": 0, "y": 0, "w": 400, "h": 400},
		"roads": [
			{"class": "primary", "name": "Main Street", "points": [[10, 10], [200, 10], [390, 10]]},
			{"class": "residential", "name": "Side Street", "points": [[10, 200], [390, 390]]},
		],
	})
	var generator := IncidentGenerator.new(catalog, _seeded_rng(42))
	var incident := generator.generate(city, 12)
	if incident == null:
		return "generate returned null"
	if incident.definition == null:
		return "generated incident has no definition"
	if incident.severity < 1 or incident.severity > Incident.MAX_SEVERITY:
		return "severity out of range: %d" % incident.severity
	if incident.road_node < 0 or incident.road_node >= city.roads.size():
		return "road_node should index a city road, got %d" % incident.road_node
	if not city.bounds.has_point(incident.position):
		return "incident position %s is outside the city bounds" % str(incident.position)
	if incident.dialogue == null or incident.dialogue.is_finished():
		return "generated incident should have a started dialogue with choices"
	if incident.stage != Incident.STAGE_REPORTED:
		return "new incident should be reported, got %s" % incident.stage
	var repeat := IncidentGenerator.new(catalog, _seeded_rng(42))
	var copy := repeat.generate(city, 12)
	if copy == null or copy.definition.id != incident.definition.id:
		return "same seed should pick the same definition"
	if copy.severity != incident.severity or copy.position != incident.position:
		return "same seed should produce the same severity and position"
	return ""


func test_unattended_danger_rises() -> String:
	var definition := IncidentDefinition.from_dict("smoke_test", {
		"kind": "fire",
		"title": "Test fire",
		"deterioration_rate": 2.0,
		"base_resolve_minutes": 20,
	})
	var incident := Incident.new(definition, 1, 2)
	var start_danger := incident.danger
	var events := incident.tick(10.0, 0)
	if incident.danger <= start_danger:
		return "danger should rise without units (%f -> %f)" % [start_danger, incident.danger]
	if incident.stage != Incident.STAGE_REPORTED:
		return "incident should stay reported without units, got %s" % incident.stage
	if events.has("unit_arrived"):
		return "no unit_arrived event without units"
	if not events.has("smoke_reported"):
		return "fire should report smoke once danger passes 25, got %s" % str(events)
	return ""


func test_assign_units_sets_dispatched() -> String:
	var definition := IncidentDefinition.from_dict("dispatch_test", {"kind": "crime"})
	var incident := Incident.new(definition, 4, 1)
	var unit_ids: Array[int] = [7, 9]
	incident.assign_units(unit_ids)
	if incident.stage != Incident.STAGE_DISPATCHED:
		return "assigning units should move the incident to dispatched, got %s" % incident.stage
	if incident.assigned_units.size() != 2:
		return "expected 2 assigned units"
	incident.assign_units(unit_ids)
	if incident.assigned_units.size() != 2:
		return "assigning a unit twice should not duplicate it"
	return ""


func test_units_resolve_incident() -> String:
	var definition := IncidentDefinition.from_dict("clinic_test", {
		"kind": "medical",
		"title": "Test medical",
		"base_resolve_minutes": 10,
		"deterioration_rate": 2.0,
	})
	var incident := Incident.new(definition, 2, 1)
	var events: Array[String] = []
	for i in 30:
		if incident.is_finished():
			break
		events.append_array(incident.tick(1.0, 3))
	if incident.stage != Incident.STAGE_RESOLVED:
		return "expected resolved, got %s (danger %.1f, progress %.2f)" % [
			incident.stage, incident.danger, incident.progress_ratio()
		]
	if not events.has("unit_arrived"):
		return "expected a unit_arrived event, got %s" % str(events)
	if not events.has("scene_secured"):
		return "expected a scene_secured event, got %s" % str(events)
	if incident.progress_ratio() < 1.0 and incident.danger > 0.0:
		return "resolution should be due to progress or danger"
	var report := incident.final_report()
	for key in ["success", "score", "casualties", "response_minutes"]:
		if not report.has(key):
			return "final report is missing %s" % key
	if not bool(report["success"]):
		return "final report should be a success"
	if int(report["score"]) <= 0:
		return "successful report should score above zero"
	if float(report["response_minutes"]) <= 0.0:
		return "response time should be recorded"
	return ""


func test_danger_fails_at_100() -> String:
	var definition := IncidentDefinition.from_dict("doomed_test", {
		"kind": "major",
		"title": "Test major",
		"deterioration_rate": 20.0,
		"base_resolve_minutes": 60,
	})
	var incident := Incident.new(definition, 3, 3)
	var events: Array[String] = []
	for i in 20:
		if incident.is_finished():
			break
		events.append_array(incident.tick(1.0, 0))
	if incident.stage != Incident.STAGE_FAILED:
		return "expected failed, got %s (danger %.1f)" % [incident.stage, incident.danger]
	if incident.danger < Incident.MAX_DANGER:
		return "failed incident should be at max danger, got %f" % incident.danger
	if not events.has("incident_failed"):
		return "expected an incident_failed event, got %s" % str(events)
	var report := incident.final_report()
	if bool(report["success"]):
		return "failed incident should not report success"
	if int(report["casualties"]) < 1:
		return "failed incident should have casualties"
	return ""


func test_dialogue_branching_and_flags() -> String:
	var dialogue := CallDialogue.new({
		"start": {
			"text": "Hello",
			"choices": [
				{"text": "Ask", "next": "detail", "set": {"asked": true}},
				{"text": "Hang up", "next": ""},
			],
		},
		"detail": {
			"text": "Detail",
			"choices": [{"text": "Escalate", "next": "done", "set": {"escalated": true, "level": 2}}],
		},
		"done": {"text": "Done", "choices": []},
	})
	var view := dialogue.start()
	if str(view["text"]) != "Hello":
		return "start should show the start node text"
	var node_choices: Array = view["choices"]
	if node_choices.size() != 2:
		return "expected 2 start choices, got %d" % node_choices.size()
	if int(node_choices[0]["id"]) != 0:
		return "choices should expose their index as id"
	if not dialogue.flags().is_empty():
		return "flags should be empty before choosing"
	view = dialogue.choose(0)
	if not bool(dialogue.flags().get("asked", false)):
		return "choosing should apply set flags"
	if str(view["text"]) != "Detail":
		return "expected the detail node, got %s" % str(view["text"])
	if dialogue.is_finished():
		return "dialogue with a further choice should not be finished"
	var before := dialogue.current_text()
	dialogue.choose(9)
	if dialogue.current_text() != before:
		return "an invalid choice index should not advance"
	view = dialogue.choose(0)
	if dialogue.current_text() != "Done":
		return "expected the done node, got %s" % dialogue.current_text()
	if not dialogue.is_finished():
		return "a node without choices should be finished"
	if int(dialogue.flags().get("level", 0)) != 2:
		return "flags should accumulate across choices"
	return ""


func test_dialogue_empty_next_finishes() -> String:
	var dialogue := CallDialogue.new({
		"start": {"text": "Anything else?", "choices": [{"text": "Hang up", "next": ""}]},
	})
	dialogue.start()
	if dialogue.is_finished():
		return "a node with choices should not be finished yet"
	dialogue.choose(0)
	if not dialogue.is_finished():
		return "an empty next should finish the call"
	if not dialogue.current_text().is_empty():
		return "finished call should have no current text"
	return ""


func test_call_flags_change_the_incident_once() -> String:
	var definition := IncidentDefinition.from_dict("call_fx", {
		"kind": "medical",
		"title": "Call effects",
		"base_resolve_minutes": 20,
		"deterioration_rate": 1.0,
	})
	var incident := Incident.new(definition, 1, 2)
	var danger_before := incident.danger
	var effect := incident.apply_call_flags({"cpr_started": true, "caller_coached": true})
	if incident.danger >= danger_before:
		return "helpful call flags should lower danger (%f -> %f)" % [danger_before, incident.danger]
	if float(effect["danger"]) >= 0.0:
		return "the effect summary should report the danger reduction"
	if incident.progress_minutes <= 0.0:
		return "helpful call flags should add scene progress"
	var labels: Array = effect["labels"]
	if labels.is_empty():
		return "the effect summary should label what helped"
	var again := incident.apply_call_flags({"cpr_started": true})
	if not is_zero_approx(float(again["danger"])) or not is_zero_approx(float(again["progress"])):
		return "the same flag must not count twice"
	return ""


func test_call_flag_effects_are_capped() -> String:
	var definition := IncidentDefinition.from_dict("call_cap", {
		"kind": "medical",
		"title": "Call cap",
		"base_resolve_minutes": 40,
	})
	var incident := Incident.new(definition, 2, 3)
	var effect := incident.apply_call_flags({
		"cpr_started": true, "aed_in_use": true, "naloxone_administered": true, "epipen_used": true,
	})
	if float(effect["danger"]) < -Incident.MAX_CALL_DANGER_REDUCTION - 0.001:
		return "one choice reduced danger beyond the cap: %f" % float(effect["danger"])
	if incident.progress_ratio() > Incident.MAX_CALL_PROGRESS_RATIO:
		return "phone coaching should not carry the whole scene (%f)" % incident.progress_ratio()
	var text := Incident.describe_call_effect(effect)
	if not text.contains("danger") or not text.contains("control"):
		return "the effect description should mention danger and control, got '%s'" % text
	return ""


func test_coordination_action_needs_multiple_services() -> String:
	var definition := IncidentDefinition.from_dict("coord_test", {
		"kind": "major",
		"title": "Coordination test",
		"services": ["police", "fire", "ambulance"],
		"base_resolve_minutes": 30.0,
	})
	var incident := Incident.new(definition, 1, 2)
	var one_service := {"police": 1, "fire": 0, "ambulance": 0}
	var row := _action_row(incident.available_actions(one_service), "coordinate_scene")
	if row.is_empty():
		return "the coordination action is missing"
	if bool(row["enabled"]):
		return "coordination should need units from two services"
	var two_services := {"police": 1, "fire": 1, "ambulance": 0}
	if not bool(_action_row(incident.available_actions(two_services), "coordinate_scene")["enabled"]):
		return "coordination should enable with two services on scene"
	var danger_before := incident.danger
	var result := incident.perform_action("coordinate_scene", two_services)
	if not bool(result["ok"]):
		return "coordination failed: " + str(result["message"])
	if incident.danger >= danger_before:
		return "coordination should lower danger"
	if float(result["danger_delta"]) >= 0.0:
		return "the action result should expose a negative danger delta"
	if float(result["progress_delta"]) <= 0.0:
		return "the action result should expose the control gain"
	return ""


func _action_row(rows: Array[Dictionary], action_id: String) -> Dictionary:
	for row in rows:
		if str(row.get("id", "")) == action_id:
			return row
	return {}


func test_severity_bonus_scales_rolls() -> String:
	var catalog := IncidentDefinition.load_catalog(CATALOG_PATH)
	var normal := IncidentGenerator.new(catalog, _seeded_rng(5))
	var hard := IncidentGenerator.new(catalog, _seeded_rng(5))
	hard.severity_bonus = 2
	var normal_total := 0
	var hard_total := 0
	for i in 120:
		var normal_severity := normal._roll_severity()
		var hard_severity := hard._roll_severity()
		if normal_severity < 1 or normal_severity > Incident.MAX_SEVERITY:
			return "normal severity out of range: %d" % normal_severity
		if hard_severity < 1 or hard_severity > Incident.MAX_SEVERITY:
			return "hard severity out of range: %d" % hard_severity
		normal_total += normal_severity
		hard_total += hard_severity
	if hard_total <= normal_total:
		return "the difficulty severity bonus should raise rolled severity (%d vs %d)" % [hard_total, normal_total]
	return ""


func test_unattended_call_escalates_once_per_interval() -> String:
	var definition := IncidentDefinition.from_dict("escalation_test", {
		"kind": "major",
		"title": "Test escalation",
		"deterioration_rate": 2.0,
		"base_resolve_minutes": 60,
	})
	var incident := Incident.new(definition, 1, 1)
	var events: Array[String] = []
	for i in 12:
		events.append_array(incident.tick(1.0, 0))
	if incident.escalation_level < 1:
		return "an unattended dangerous call should escalate, level %d" % incident.escalation_level
	if incident.severity <= 1:
		return "escalation should raise severity, got %d" % incident.severity
	if not events.has("situation_escalated"):
		return "escalation should be reported in the event log"
	var level_after: int = incident.escalation_level
	for i in 8:
		incident.tick(1.0, 2)
	if incident.escalation_level != level_after:
		return "crews on scene should stabilise the call instead of escalating it"
	if incident.escalation_level > Incident.MAX_ESCALATION:
		return "escalation should be capped at %d" % Incident.MAX_ESCALATION
	return ""


func test_call_grace_period_before_deterioration() -> String:
	var definition := IncidentDefinition.from_dict("grace_test", {
		"kind": "fire",
		"title": "Test grace",
		"deterioration_rate": 4.0,
		"base_resolve_minutes": 30,
	})
	var incident := Incident.new(definition, 2, 2)
	var start := incident.danger
	incident.tick(1.0, 0)
	if not is_equal_approx(incident.danger, start):
		return "danger should not rise during the intake grace period (%f -> %f)" % [start, incident.danger]
	for i in 4:
		incident.tick(1.0, 0)
	if incident.danger <= start:
		return "danger should rise once the grace period is over"
	return ""


func test_report_carries_saved_casualties() -> String:
	var definition := IncidentDefinition.from_dict("saved_test", {"kind": "medical"})
	var incident := Incident.new(definition, 3, 2)
	incident.stage = Incident.STAGE_RESOLVED
	incident.casualties = 0
	incident.saved_casualties = 2
	var report := incident.final_report()
	if int(report.get("saved_casualties", 0)) != 2:
		return "final report should carry the transported casualty count"
	if bool(report.get("false_alarm", true)):
		return "a normal resolved call is not a false alarm"
	return ""


func _seeded_rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng
