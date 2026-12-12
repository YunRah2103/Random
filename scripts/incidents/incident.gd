class_name Incident
extends RefCounted
## One live emergency: danger evolves over time, units on scene push it down and
## advance progress. Pure logic (no scene tree) so the simulation can tick it headlessly.

const STAGE_REPORTED := "reported"
const STAGE_DISPATCHED := "dispatched"
const STAGE_ON_SCENE := "on_scene"
const STAGE_RESOLVED := "resolved"
const STAGE_FAILED := "failed"
const STAGES: Array[String] = [STAGE_REPORTED, STAGE_DISPATCHED, STAGE_ON_SCENE, STAGE_RESOLVED, STAGE_FAILED]

const MAX_DANGER := 100.0
const MAX_SEVERITY := 3
const MAX_WATER := 100.0
const MILESTONE_THRESHOLDS: Array[float] = [25.0, 50.0, 75.0]
## An unattended call that stays dangerous this long gets worse: severity up,
## danger up. Capped so a neglected call is hard but not automatically lost.
const ESCALATION_INTERVAL_MINUTES := 5.0
const ESCALATION_DANGER_THRESHOLD := 30.0
const MAX_ESCALATION := 2
## The opening minutes of a call are intake and dispatch time, not scene time.
const CALL_GRACE_MINUTES := 2.0

## Which services can act on which incident kinds.
const SERVICE_KINDS := {
	"police": ["crime", "protest", "major", "collision"],
	"fire": ["fire", "disaster", "major", "collision"],
	"ambulance": ["medical", "collision", "disaster", "major", "fire"],
}

## On-scene tactical actions. `requires` is the number of that service's units that must be
## on scene, `danger`/`progress` are applied on success, `water` is consumed, `refill` restores.
const TACTICAL_ACTIONS := {
	"police_search": {
		"label": "Search area", "service": "police", "requires": 1, "cooldown": 2.0,
		"danger": -4.0, "progress": 4.0, "max_uses": 3,
		"description": "Sweep the scene for suspects and evidence.",
	},
	"police_pursuit": {
		"label": "Start pursuit", "service": "police", "requires": 1, "cooldown": 5.0,
		"danger": 4.0, "progress": 10.0, "max_uses": 1, "sets": {"pursuit": true},
		"description": "Chase the suspect. Enables an arrest but raises the danger.",
	},
	"police_arrest": {
		"label": "Make arrest", "service": "police", "requires": 1, "cooldown": 4.0,
		"danger": -12.0, "progress": 15.0, "max_uses": 1, "needs": ["pursuit"],
		"sets": {"custody": true},
		"description": "Close in and take the suspect into custody.",
	},
	"police_roadblock": {
		"label": "Set roadblock", "service": "police", "requires": 2, "cooldown": 6.0,
		"danger": -8.0, "progress": 8.0, "max_uses": 2, "sets": {"roadblock": true},
		"description": "Block escape routes. Needs two police units on scene.",
	},
	"police_cordon": {
		"label": "Establish cordon", "service": "police", "requires": 2, "cooldown": 8.0,
		"danger": -10.0, "progress": 6.0, "max_uses": 1, "sets": {"cordon": true},
		"description": "Secure the perimeter and keep civilians out.",
	},
	"fire_water": {
		"label": "Open water line", "service": "fire", "requires": 1, "cooldown": 2.0,
		"danger": -12.0, "progress": 8.0, "max_uses": 6, "water": 20.0,
		"description": "Attack the fire with a hose line. Consumes water.",
	},
	"fire_rescue": {
		"label": "Rescue occupants", "service": "fire", "requires": 1, "cooldown": 5.0,
		"danger": -6.0, "progress": 12.0, "max_uses": 2, "prevents_casualty": true,
		"description": "Search for and evacuate trapped occupants.",
	},
	"fire_ventilation": {
		"label": "Ventilate", "service": "fire", "requires": 1, "cooldown": 4.0,
		"danger": -7.0, "progress": 5.0, "max_uses": 2,
		"description": "Clear smoke and heat to make entry safer.",
	},
	"fire_refill": {
		"label": "Refill from hydrant", "service": "fire", "requires": 1, "cooldown": 4.0,
		"danger": 0.0, "progress": 2.0, "max_uses": 10, "refill": MAX_WATER,
		"description": "Replenish the water supply.",
	},
	"ambulance_triage": {
		"label": "Triage casualties", "service": "ambulance", "requires": 1, "cooldown": 2.0,
		"danger": -3.0, "progress": 6.0, "max_uses": 1, "sets": {"triaged": true},
		"description": "Sort casualties by priority.",
	},
	"ambulance_treat": {
		"label": "Stabilise patient", "service": "ambulance", "requires": 1, "cooldown": 3.0,
		"danger": -6.0, "progress": 10.0, "max_uses": 3, "needs": ["triaged"],
		"description": "On-scene treatment.",
	},
	"ambulance_transport": {
		"label": "Transport to hospital", "service": "ambulance", "requires": 1, "cooldown": 3.0,
		"danger": -4.0, "progress": 6.0, "max_uses": 5, "transport": true, "needs": ["triaged"],
		"description": "Move one casualty to an emergency department.",
	},
	"coordinate_scene": {
		"label": "Coordinate services", "service": "command", "requires": 0,
		"requires_services": 2, "cooldown": 8.0,
		"danger": -7.0, "progress": 9.0, "max_uses": 2,
		"description": "Brief every service on scene and align the response.",
	},
}

## Call dialogue flags that change the live incident. Exact entries cover the
## highest-impact choices; keyword families keep new catalog content useful.
const CALL_FLAG_EFFECTS := {
	"cpr_started": {"danger": -5.0, "progress": 4.0, "label": "CPR started"},
	"aed_requested": {"danger": -3.0, "progress": 3.0, "label": "AED requested"},
	"aed_in_use": {"danger": -4.0, "progress": 4.0, "label": "AED in use"},
	"naloxone_administered": {"danger": -5.0, "progress": 4.0, "label": "Naloxone given"},
	"epipen_used": {"danger": -4.0, "progress": 3.0, "label": "EpiPen used"},
	"evacuation_started": {"danger": -3.0, "progress": 3.0, "label": "Evacuation started"},
	"risk_flagged": {"danger": 3.0, "progress": 0.0, "label": "Risk not resolved"},
	"stalling": {"danger": 2.0, "progress": 0.0, "label": "Caller stalling"},
	"hostage_risk": {"danger": 3.0, "progress": 0.0, "label": "Hostage risk"},
	"patient_unresponsive": {"danger": 1.0, "progress": 1.0, "label": "Patient unresponsive"},
	"weapon_reported": {"danger": 2.0, "progress": 0.0, "label": "Weapon reported"},
	"casualties_assessed": {"danger": 0.0, "progress": 2.0, "label": "Casualties assessed"},
	"hazard_confirmed": {"danger": -1.0, "progress": 1.0, "label": "Hazard identified"},
	"caller_safe": {"danger": -2.0, "progress": 0.0, "label": "Caller moved to safety"},
	"crowd_estimate": {"danger": 0.0, "progress": 1.0, "label": "Crowd size relayed"},
}

const CALL_FLAG_FAMILIES: Array[Dictionary] = [
	{
		"keys": ["cpr", "coach", "thrust", "inhaler", "sugar", "pinch", "pressure", "talking", "head_support"],
		"danger": -2.0, "progress": 2.0, "label": "Caller coached",
	},
	{
		"keys": ["evacuat", "neighbour", "bystander", "warned", "cleared", "moved", "shelter", "higher_ground", "assembly"],
		"danger": -2.0, "progress": 1.0, "label": "People moved to safety",
	},
	{
		"keys": ["dispatched", "requested", "units", "backup", "ambulance", "fire"],
		"danger": 0.0, "progress": 1.0, "label": "Resources alerted",
	},
	{
		"keys": ["known", "relayed", "confirmed", "description", "details", "address", "location", "number", "plate"],
		"danger": 0.0, "progress": 1.0, "label": "Information relayed",
	},
]

## Address certainty. Approximate means units can be sent but must search the
## area on arrival; unknown means the caller has not given anything usable yet.
const ADDRESS_EXACT := "exact"
const ADDRESS_APPROXIMATE := "approximate"
const ADDRESS_UNKNOWN := "unknown"

## Caller personalities: the label is shown in the call UI, pitch/rate drive the
## device TTS voice so different callers do not all sound the same.
const CALLER_MOODS := {
	"calm": {"label": "Calm caller", "pitch": 1.0, "rate": 1.0},
	"anxious": {"label": "Anxious caller", "pitch": 1.06, "rate": 1.04},
	"panicking": {"label": "Panicking caller", "pitch": 1.14, "rate": 1.18},
	"angry": {"label": "Angry caller", "pitch": 0.94, "rate": 0.97},
	"injured": {"label": "Injured caller", "pitch": 0.90, "rate": 0.88},
	"evasive": {"label": "Evasive caller", "pitch": 0.98, "rate": 1.08},
}

## Persona pools used when a scenario has no curated caller.
const CALLER_PERSONAS := {
	"medical": ["Frightened relative", "Concerned bystander", "Elderly neighbour", "Off-duty nurse"],
	"crime": ["Worried resident", "Shaken witness", "Night-shift worker", "Shop owner"],
	"collision": ["Shaken driver", "Passer-by", "Bus passenger", "Cyclist"],
	"fire": ["Alarmed resident", "Building caretaker", "Shop owner", "Neighbour"],
	"disaster": ["Worried local", "Site worker", "Neighbour", "Commuters nearby"],
	"protest": ["Concerned commuter", "Shop owner", "Local resident", "Journalist"],
	"major": ["Frightened witness", "Security guard", "Passer-by", "Building manager"],
}

## Fallback investigative questions per kind. Curated scenarios override these.
const INTAKE_FOLLOW_UP_FALLBACK := {
	"medical": [
		{"id": "breathing", "question": "Is the patient breathing?", "reply": "I can't tell. They look very pale."},
		{"id": "what_do_you_see", "question": "What exactly can you see?", "reply": "Someone is lying down and people are standing around.", "probe": true},
	],
	"crime": [
		{"id": "danger_now", "question": "Is anyone in danger right now?", "reply": "I think so. Please be quick."},
		{"id": "what_do_you_see", "question": "What exactly can you see?", "reply": "It is hard to see clearly from here.", "probe": true},
	],
	"collision": [
		{"id": "injured", "question": "Is anyone injured?", "reply": "People are out of the cars. One person is holding their head."},
		{"id": "road_safe", "question": "Are you in a safe place?", "reply": "We are on the pavement, but traffic is passing close."},
	],
	"fire": [
		{"id": "inside", "question": "Is anyone still inside?", "reply": "I think someone is upstairs. I can hear shouting."},
		{"id": "spreading", "question": "Is the fire spreading?", "reply": "There is a lot of smoke and it is getting worse."},
	],
	"disaster": [
		{"id": "trapped", "question": "Is anyone trapped?", "reply": "There is a person under the debris. We cannot move it."},
		{"id": "area_safe", "question": "Is the area safe to approach?", "reply": "People are keeping back, but it is not safe."},
	],
	"protest": [
		{"id": "hurt", "question": "Is anyone hurt?", "reply": "A few people are shouting. I saw one person fall."},
		{"id": "crowd", "question": "How large is the crowd?", "reply": "Hundreds of people, and it is growing."},
	],
	"major": [
		{"id": "injured", "question": "Is anyone injured?", "reply": "At least one person is down. I cannot tell how bad."},
		{"id": "scene_safe", "question": "Is the scene safe?", "reply": "No, everyone is backing away."},
	],
}

## Per-choice caps so a long dialogue cannot trivialise a call.
const MAX_CALL_DANGER_REDUCTION := 8.0
const MAX_CALL_DANGER_INCREASE := 4.0
const MAX_CALL_PROGRESS := 6.0
## Coaching over the phone can only carry part of the scene work.
const MAX_CALL_PROGRESS_RATIO := 0.6

## Flavour events emitted the first time danger crosses 25 / 50 / 75.
const MILESTONE_EVENTS := {
	"crime": ["suspect_armed", "backup_requested", "hostages_threatened"],
	"medical": ["condition_worsening", "patient_critical", "cardiac_arrest"],
	"collision": ["traffic_backing_up", "fuel_leak", "vehicle_fire"],
	"fire": ["smoke_reported", "flames_spreading", "structure_collapse_risk"],
	"disaster": ["area_unstable", "secondary_collapse", "evacuation_needed"],
	"protest": ["crowd_growing", "road_blocked", "violence_erupting"],
	"major": ["situation_escalating", "backup_requested", "imminent_threat"],
}

var id: int = 0
var definition: IncidentDefinition = null
var severity: int = 1
var position: Vector2 = Vector2.ZERO
## Index of the source road in CityMapData.roads (-1 when unknown). The simulation
## can snap `position` onto its RoadNetwork with nearest_node() when it needs a graph node.
var road_node: int = -1
var stage: String = STAGE_REPORTED
var elapsed_minutes: float = 0.0
var danger: float = 0.0
var casualties: int = 0
var assigned_units: Array[int] = []
var dialogue: CallDialogue = null
var progress_minutes: float = 0.0
var intake_required := false
var location_known := true
var nature_known := true
var caller_intro := ""
var call_address := ""
## Investigative intake state (address certainty, caller personality, optional
## follow-ups, escalation and false-alarm discovery).
var address_confidence := ADDRESS_EXACT
var caller_persona := ""
var caller_mood := "anxious"
var intake_follow_ups: Array[Dictionary] = []
var intake_asked: Dictionary = {}
var intake_delays := 0
var caller_left := false
var false_alarm := false
var false_alarm_suspected := false
var false_alarm_confessed := false
var intake_escalation := 0
var intake_seed := 0
## Escalation and casualties moved to hospital, both carried in the report.
var escalation_level := 0
var saved_casualties := 0

## Tactical state: performed actions, cooldowns, scenario flags and fire water.
var flags: Dictionary = {}
var action_cooldowns: Dictionary = {}
var action_counts: Dictionary = {}
var tactical_log: Array[String] = []
var water_supply: float = MAX_WATER
## Services that actually reached the scene, used for the coordination reward.
var responded_services: Dictionary = {}

var _first_unit_minute: float = -1.0
var _emitted_milestones: Dictionary = {}
var _applied_call_flags: Dictionary = {}
var _last_escalation_minute: float = 0.0


func _init(p_definition: IncidentDefinition = null, p_id: int = 0, p_severity: int = 1) -> void:
	definition = p_definition
	id = p_id
	severity = clampi(p_severity, 1, MAX_SEVERITY)
	danger = 10.0 + 5.0 * float(severity)
	if definition != null:
		dialogue = CallDialogue.new(definition.dialogue)


## Advances the incident. `units_on_scene` is the number of units currently at the site.
## Returns an event log such as ["unit_arrived", "smoke_reported", "scene_secured"].
func tick(delta_minutes: float, units_on_scene: int, coverage: float = 1.0) -> Array[String]:
	var events: Array[String] = []
	if delta_minutes <= 0.0 or is_finished():
		return events
	elapsed_minutes += delta_minutes
	for action_id in action_cooldowns.keys():
		action_cooldowns[action_id] = maxf(0.0, float(action_cooldowns[action_id]) - delta_minutes)
	var units := maxi(0, units_on_scene)

	if units > 0 and stage != STAGE_ON_SCENE:
		stage = STAGE_ON_SCENE
		if _first_unit_minute < 0.0:
			_first_unit_minute = elapsed_minutes
		events.append("unit_arrived")

	var deterioration := 1.0
	if definition != null:
		deterioration = definition.deterioration_rate
	# The first couple of minutes are the caller still giving details and the
	# dispatcher reading the call: the scene does not fall apart that fast.
	var unattended_minutes := delta_minutes
	if units <= 0:
		var age_before := maxf(0.0, elapsed_minutes - delta_minutes)
		var grace_overlap := clampf(CALL_GRACE_MINUTES - age_before, 0.0, delta_minutes)
		unattended_minutes = maxf(0.0, delta_minutes - grace_overlap)
	if units <= 0 or coverage <= 0.0:
		danger += deterioration * severity_multiplier() * unattended_minutes
	elif coverage < 1.0:
		danger += deterioration * severity_multiplier() * 0.20 * delta_minutes
		progress_minutes = minf(progress_minutes + float(units) * coverage * delta_minutes * 0.45, required_progress() * 0.85)
	else:
		danger -= float(units) * (1.5 + 0.5 * float(severity)) * delta_minutes
		progress_minutes += float(units) * delta_minutes
	danger = clampf(danger, 0.0, MAX_DANGER)

	# Neglected calls get worse. Once a crew is on scene the situation is
	# stabilised, so escalation only applies while the scene is unattended.
	if units <= 0 and escalation_level < MAX_ESCALATION \
			and danger >= ESCALATION_DANGER_THRESHOLD \
			and elapsed_minutes - _last_escalation_minute >= ESCALATION_INTERVAL_MINUTES:
		escalation_level += 1
		_last_escalation_minute = elapsed_minutes
		severity = mini(MAX_SEVERITY, severity + 1)
		danger = minf(MAX_DANGER, danger + 5.0)
		events.append("situation_escalated")

	for threshold in MILESTONE_THRESHOLDS:
		if danger >= threshold and not _emitted_milestones.has(threshold):
			_emitted_milestones[threshold] = true
			events.append(_milestone_event(threshold))

	var expected_casualties := 0
	if danger >= 70.0:
		expected_casualties = 1 + int((danger - 70.0) / 15.0)
	if expected_casualties > casualties:
		casualties = expected_casualties
		events.append("casualty_reported")

	if danger >= MAX_DANGER:
		stage = STAGE_FAILED
		casualties = maxi(casualties, severity + 1)
		events.append("incident_failed")
	elif units > 0 and coverage >= 1.0 and (danger <= 0.0 or progress_ratio() >= 1.0):
		stage = STAGE_RESOLVED
		events.append("scene_secured")
	return events


## Records units dispatched to the incident (called by the dispatch engine).
func assign_units(unit_ids: Array[int]) -> void:
	for unit_id in unit_ids:
		if not assigned_units.has(unit_id):
			assigned_units.append(unit_id)
	if not assigned_units.is_empty() and stage == STAGE_REPORTED:
		stage = STAGE_DISPATCHED


func progress_ratio() -> float:
	var required := required_progress()
	if required <= 0.0:
		return 1.0
	return clampf(progress_minutes / required, 0.0, 1.0)


## Minutes of on-scene work needed to bring the incident under control.
func required_progress() -> float:
	if definition == null:
		return 10.0
	return maxf(1.0, definition.base_resolve_minutes * (0.8 + 0.2 * float(severity)))


## How much faster danger grows for a more severe incident (1.0 - 1.5).
func severity_multiplier() -> float:
	return 0.75 + 0.25 * float(severity)


func is_finished() -> bool:
	return stage == STAGE_RESOLVED or stage == STAGE_FAILED


func is_active() -> bool:
	return not is_finished()


func final_report() -> Dictionary:
	var success := stage == STAGE_RESOLVED
	var response_minutes := _first_unit_minute if _first_unit_minute >= 0.0 else elapsed_minutes
	var score := 0
	if success:
		var speed_bonus := clampf(120.0 - response_minutes, 0.0, 120.0)
		var raw_score := progress_ratio() * 100.0 + speed_bonus * 0.5 + (MAX_DANGER - danger) * 0.5
		score = roundi(raw_score * float(severity))
	var false_call := false_alarm and stage == STAGE_RESOLVED
	if false_call:
		score = 0
	return {
		"success": success,
		"score": score,
		"casualties": casualties,
		"saved_casualties": saved_casualties,
		"escalation": escalation_level,
		"response_minutes": snappedf(maxf(0.0, response_minutes), 0.1),
		"false_alarm": false_call,
	}


func _milestone_event(threshold: float) -> String:
	var kind := "major"
	if definition != null:
		kind = definition.kind
	var pool: Array = MILESTONE_EVENTS.get(kind, MILESTONE_EVENTS["major"])
	var index := clampi(int(threshold / 25.0) - 1, 0, pool.size() - 1)
	return str(pool[index])


## Actions the player can take right now. `services_on_scene` maps service -> unit count,
## e.g. {"police": 2, "fire": 1, "ambulance": 0}.
func available_actions(services_on_scene: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if is_finished() or definition == null:
		return rows
	var kind := definition.kind
	var distinct_services := 0
	for service_key in services_on_scene.keys():
		if int(services_on_scene[service_key]) > 0:
			distinct_services += 1
	for action_id in TACTICAL_ACTIONS:
		var data: Dictionary = TACTICAL_ACTIONS[action_id]
		var service: String = data["service"]
		if service != "command" and not (SERVICE_KINDS.get(service, []) as Array).has(kind):
			continue
		var reason := ""
		if int(services_on_scene.get(service, 0)) < int(data["requires"]):
			reason = "Needs %d %s unit(s) on scene" % [int(data["requires"]), service]
		elif data.has("requires_services") and distinct_services < int(data["requires_services"]):
			reason = "Needs units from %d services on scene" % int(data["requires_services"])
		elif int(action_counts.get(action_id, 0)) >= int(data.get("max_uses", 99)):
			reason = "No longer useful"
		elif float(action_cooldowns.get(action_id, 0.0)) > 0.0:
			reason = "Cooldown %.0f min" % float(action_cooldowns[action_id])
		elif service == "fire" and data.has("water") and water_supply < float(data["water"]):
			reason = "Not enough water - refill from a hydrant"
		elif data.has("needs"):
			for need in data["needs"]:
				if not bool(flags.get(need, false)):
					reason = "Requires: %s" % str(need).capitalize()
					break
		rows.append({
			"id": action_id,
			"label": str(data["label"]),
			"service": service,
			"enabled": reason.is_empty(),
			"reason": reason,
			"description": str(data.get("description", "")),
			"uses": int(action_counts.get(action_id, 0)),
			"max_uses": int(data.get("max_uses", 99)),
			"cooldown": float(action_cooldowns.get(action_id, 0.0)),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["service"] == b["service"]:
			return a["id"] < b["id"]
		return a["service"] < b["service"]
	)
	return rows


## Executes one tactical action. The caller checks availability through available_actions().
## Returns {ok, message, events, transport}; transport means a casualty should be moved to hospital.
func perform_action(action_id: String, services_on_scene: Dictionary, skill_factor: float = 1.0, complete_coverage: bool = true) -> Dictionary:
	if is_finished():
		return {"ok": false, "message": "Incident is already closed", "events": [], "transport": false}
	if not TACTICAL_ACTIONS.has(action_id):
		return {"ok": false, "message": "Unknown action", "events": [], "transport": false}
	var entry: Dictionary = {}
	for row in available_actions(services_on_scene):
		if row["id"] == action_id:
			entry = row
			break
	if entry.is_empty() or not bool(entry["enabled"]):
		return {"ok": false, "message": str(entry.get("reason", "Action unavailable")), "events": [], "transport": false}

	var data: Dictionary = TACTICAL_ACTIONS[action_id]
	var events: Array[String] = []
	var danger_before := danger
	var progress_before := progress_ratio()
	var casualties_before := casualties
	var factor := clampf(skill_factor, 0.6, 1.4)
	var danger_delta := float(data.get("danger", 0.0))
	if danger_delta < 0.0:
		danger_delta *= factor
	danger = clampf(danger + danger_delta, 0.0, MAX_DANGER)
	progress_minutes += float(data.get("progress", 0.0)) * factor
	water_supply = clampf(water_supply + float(data.get("refill", 0.0)) - float(data.get("water", 0.0)), 0.0, MAX_WATER)
	if data.has("sets"):
		for key in data["sets"]:
			flags[key] = data["sets"][key]
	if bool(data.get("prevents_casualty", false)):
		casualties = maxi(0, casualties - 1)
	action_counts[action_id] = int(action_counts.get(action_id, 0)) + 1
	action_cooldowns[action_id] = float(data.get("cooldown", 0.0))
	tactical_log.append(action_id)
	events.append("action:%s" % action_id)

	if complete_coverage and (danger <= 0.0 or progress_ratio() >= 1.0):
		stage = STAGE_RESOLVED
		events.append("scene_secured")
	return {
		"ok": true,
		"message": "Action completed: %s" % str(data["label"]),
		"events": events,
		"transport": bool(data.get("transport", false)),
		"danger_delta": danger - danger_before,
		"progress_delta": progress_ratio() - progress_before,
		"casualties_delta": casualties - casualties_before,
	}


## Effect one call-dialogue flag has on the live incident ({} when neutral).
func call_flag_effect(flag: String) -> Dictionary:
	if CALL_FLAG_EFFECTS.has(flag):
		return CALL_FLAG_EFFECTS[flag]
	var lower := flag.to_lower()
	for family in CALL_FLAG_FAMILIES:
		for key in family["keys"]:
			if lower.contains(str(key)):
				return {
					"danger": float(family["danger"]),
					"progress": float(family["progress"]),
					"label": str(family["label"]),
				}
	return {}


## Applies the effects of newly set dialogue flags. Each flag only counts once
## per incident and the totals are capped, so a chatty dialogue stays balanced.
## Returns {danger, progress, labels} for the UI.
func apply_call_flags(flag_values: Dictionary) -> Dictionary:
	var empty_labels: Array[String] = []
	var result := {"danger": 0.0, "progress": 0.0, "labels": empty_labels}
	if is_finished():
		return result
	var danger_total := 0.0
	var progress_total := 0.0
	var labels: Array[String] = []
	for key in flag_values.keys():
		var flag := str(key)
		if _applied_call_flags.has(flag):
			continue
		_applied_call_flags[flag] = true
		var effect := call_flag_effect(flag)
		if effect.is_empty():
			continue
		danger_total += float(effect.get("danger", 0.0))
		progress_total += float(effect.get("progress", 0.0))
		var label := str(effect.get("label", flag))
		if not labels.has(label):
			labels.append(label)
	danger_total = clampf(danger_total, -MAX_CALL_DANGER_REDUCTION, MAX_CALL_DANGER_INCREASE)
	progress_total = clampf(progress_total, 0.0, MAX_CALL_PROGRESS)
	if is_zero_approx(danger_total) and is_zero_approx(progress_total):
		return result
	var danger_before := danger
	var progress_before := progress_minutes
	danger = clampf(danger + danger_total, 0.0, MAX_DANGER)
	var cap := required_progress() * MAX_CALL_PROGRESS_RATIO
	progress_minutes = minf(progress_minutes + progress_total, maxf(progress_minutes, cap))
	result["danger"] = danger - danger_before
	result["progress"] = progress_minutes - progress_before
	result["labels"] = labels
	return result


## One-line human summary of an apply_call_flags() result ("" when neutral).
static func describe_call_effect(effect: Dictionary) -> String:
	var parts: Array[String] = []
	var labels: Array = effect.get("labels", [])
	if not labels.is_empty():
		var texts: Array[String] = []
		for label in labels:
			texts.append(str(label))
		parts.append(", ".join(texts))
	var danger := float(effect.get("danger", 0.0))
	if not is_zero_approx(danger):
		parts.append("danger %+d" % roundi(danger))
	var progress := float(effect.get("progress", 0.0))
	if not is_zero_approx(progress):
		parts.append("control +%d" % roundi(progress))
	var joined := ""
	for part in parts:
		if not joined.is_empty():
			joined += "  ·  "
		joined += part
	return joined


## Serializable incident state for saves. The definition is stored by catalog id.
func to_dict() -> Dictionary:
	var assigned: Array = []
	for unit_id in assigned_units:
		assigned.append(unit_id)
	return {
		"id": id,
		"definition": definition.id if definition != null else "",
		"severity": severity,
		"position": [position.x, position.y],
		"road_node": road_node,
		"stage": stage,
		"elapsed_minutes": elapsed_minutes,
		"danger": danger,
		"casualties": casualties,
		"assigned_units": assigned,
		"progress_minutes": progress_minutes,
		"flags": flags.duplicate(true),
		"action_cooldowns": action_cooldowns.duplicate(true),
		"action_counts": action_counts.duplicate(true),
		"tactical_log": tactical_log.duplicate(),
		"water_supply": water_supply,
		"responded_services": responded_services.duplicate(true),
		"first_unit_minute": _first_unit_minute,
		"emitted_milestones": _emitted_milestones.duplicate(true),
		"applied_call_flags": _applied_call_flags.duplicate(true),
		"dialogue": dialogue.state_dict() if dialogue != null else {},
		"intake_required": intake_required,
		"location_known": location_known,
		"nature_known": nature_known,
		"caller_intro": caller_intro,
		"call_address": call_address,
		"address_confidence": address_confidence,
		"caller_persona": caller_persona,
		"caller_mood": caller_mood,
		"intake_follow_ups": _follow_ups_to_array(),
		"intake_asked": intake_asked.duplicate(true),
		"intake_delays": intake_delays,
		"caller_left": caller_left,
		"false_alarm": false_alarm,
		"false_alarm_suspected": false_alarm_suspected,
		"false_alarm_confessed": false_alarm_confessed,
		"intake_escalation": intake_escalation,
		"intake_seed": intake_seed,
	}


## Rebuilds an incident saved by [method to_dict]. `p_definition` is the catalog
## entry matching the saved definition id (null keeps a placeholder title).
static func from_dict(data: Dictionary, p_definition: IncidentDefinition) -> Incident:
	var incident := Incident.new(p_definition, int(data.get("id", 0)), int(data.get("severity", 1)))
	incident.intake_required = bool(data.get("intake_required", false))
	incident.location_known = bool(data.get("location_known", true))
	incident.nature_known = bool(data.get("nature_known", true))
	incident.caller_intro = str(data.get("caller_intro", ""))
	incident.call_address = str(data.get("call_address", ""))
	var confidence := str(data.get("address_confidence", ADDRESS_EXACT))
	incident.address_confidence = confidence if [ADDRESS_EXACT, ADDRESS_APPROXIMATE, ADDRESS_UNKNOWN].has(confidence) else ADDRESS_EXACT
	incident.caller_persona = str(data.get("caller_persona", ""))
	incident.caller_mood = str(data.get("caller_mood", "anxious"))
	incident.intake_asked = _dict_copy(data.get("intake_asked", {}))
	incident.intake_delays = maxi(0, int(data.get("intake_delays", 0)))
	incident.caller_left = bool(data.get("caller_left", false))
	incident.false_alarm = bool(data.get("false_alarm", false))
	incident.false_alarm_suspected = bool(data.get("false_alarm_suspected", false))
	incident.false_alarm_confessed = bool(data.get("false_alarm_confessed", false))
	incident.intake_escalation = maxi(0, int(data.get("intake_escalation", 0)))
	incident.intake_seed = int(data.get("intake_seed", 0))
	incident.intake_follow_ups.clear()
	for item in data.get("intake_follow_ups", []):
		if item is Dictionary:
			incident.intake_follow_ups.append((item as Dictionary).duplicate(true))
	var position_raw: Variant = data.get("position", [0.0, 0.0])
	if position_raw is Array and position_raw.size() >= 2:
		incident.position = Vector2(float(position_raw[0]), float(position_raw[1]))
	incident.road_node = int(data.get("road_node", -1))
	var saved_stage := str(data.get("stage", STAGE_REPORTED))
	incident.stage = saved_stage if STAGES.has(saved_stage) else STAGE_REPORTED
	incident.elapsed_minutes = maxf(0.0, float(data.get("elapsed_minutes", 0.0)))
	incident.danger = clampf(float(data.get("danger", incident.danger)), 0.0, MAX_DANGER)
	incident.casualties = maxi(0, int(data.get("casualties", 0)))
	incident.progress_minutes = maxf(0.0, float(data.get("progress_minutes", 0.0)))
	incident.water_supply = clampf(float(data.get("water_supply", MAX_WATER)), 0.0, MAX_WATER)
	incident.assigned_units.clear()
	for unit_id in data.get("assigned_units", []):
		incident.assigned_units.append(int(unit_id))
	incident.flags = _dict_copy(data.get("flags", {}))
	incident.action_cooldowns = _dict_copy(data.get("action_cooldowns", {}))
	incident.action_counts = _dict_copy(data.get("action_counts", {}))
	incident.responded_services = _dict_copy(data.get("responded_services", {}))
	incident._emitted_milestones = _dict_copy(data.get("emitted_milestones", {}))
	incident._applied_call_flags = _dict_copy(data.get("applied_call_flags", {}))
	incident._first_unit_minute = float(data.get("first_unit_minute", -1.0))
	incident.tactical_log.clear()
	for entry in data.get("tactical_log", []):
		incident.tactical_log.append(str(entry))
	if incident.dialogue != null:
		var dialogue_state: Variant = data.get("dialogue", null)
		if dialogue_state is Dictionary and not (dialogue_state as Dictionary).is_empty():
			incident.dialogue.restore_state(dialogue_state)
		else:
			incident.dialogue.start()
	return incident


static func _dict_copy(raw: Variant) -> Dictionary:
	if raw is Dictionary:
		return (raw as Dictionary).duplicate(true)
	return {}


func _follow_ups_to_array() -> Array:
	var out: Array = []
	for follow_up in intake_follow_ups:
		out.append(follow_up.duplicate(true))
	return out

func public_title() -> String:
	return definition.title if nature_known else "Unclassified emergency call"

## Prepares the investigative intake: scenario-specific opening text, a caller
## personality, address certainty and optional follow-up questions. `location_fix`
## means the call already has a usable map position.
func begin_intake(address: String, confidence: String, location_fix: bool, seed_value: int, opening: String = "") -> void:
	intake_required = true
	call_address = address
	address_confidence = confidence
	location_known = location_fix
	nature_known = false
	intake_seed = seed_value
	caller_persona = _pick_persona()
	caller_mood = _pick_mood()
	caller_intro = opening.strip_edges()
	if caller_intro.is_empty() and dialogue != null:
		caller_intro = dialogue.current_text().strip_edges()
	if caller_intro.is_empty() and definition != null:
		caller_intro = definition.title
	intake_follow_ups = _build_follow_ups()


## Address certainty as a short player-facing word.
func address_label() -> String:
	match address_confidence:
		ADDRESS_APPROXIMATE:
			return "approximate address"
		ADDRESS_UNKNOWN:
			return "address unknown"
	return "address confirmed"


## One-line caller identity for the dialogue header.
func caller_label() -> String:
	var mood: Dictionary = CALLER_MOODS.get(caller_mood, {})
	var mood_text := str(mood.get("label", "Caller"))
	if caller_persona.is_empty():
		return mood_text
	return "%s - %s" % [caller_persona, mood_text]


## TTS pitch/rate for this caller, so voices vary between calls.
func voice_profile() -> Dictionary:
	var mood: Dictionary = CALLER_MOODS.get(caller_mood, {})
	return {
		"pitch": float(mood.get("pitch", 1.0)),
		"rate": float(mood.get("rate", 1.0)),
		"voice_index": posmod(intake_seed + caller_persona.hash(), 97),
	}


func intake_choices() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if caller_left:
		return result
	if not location_known:
		result.append({"text": "Where exactly are you?", "intake": "location"})
	if not nature_known:
		result.append({"text": "Tell me what's happened.", "intake": "nature"})
	if location_known and address_confidence != ADDRESS_EXACT:
		result.append({"text": "Can you see a street sign or landmark?", "intake": "location_refine"})
	for follow_up in intake_follow_ups:
		var follow_up_id := str(follow_up.get("id", ""))
		if follow_up_id.is_empty() or intake_asked.has(follow_up_id):
			continue
		result.append({
			"text": str(follow_up.get("question", "Can you tell me more?")),
			"intake": "follow_up",
			"follow_up": follow_up_id,
		})
	if nature_known and dialogue != null:
		for choice in dialogue.choices():
			result.append(choice)
	if false_alarm_confessed:
		result.append({"text": "Cancel this call - no emergency", "intake": "cancel"})
	if not nature_known and not location_known and not caller_left:
		result.append({"text": "Stay on the line. Take a moment.", "intake": "delay"})
	return result


## Handles one intake choice. Returns {text, set, danger, cancel, caller_left}.
func answer_intake(choice: Dictionary) -> Dictionary:
	var result := {
		"text": "", "set": {}, "danger": 0.0, "cancel": false, "caller_left": caller_left,
	}
	var kind := str(choice.get("intake", ""))
	match kind:
		"location":
			location_known = true
			if address_confidence == ADDRESS_UNKNOWN:
				address_confidence = ADDRESS_APPROXIMATE
				result["text"] = "I'm not sure of the address... I think I'm near %s. Please hurry." % call_address
			else:
				result["text"] = "I'm at %s. Please hurry." % call_address
		"location_refine":
			address_confidence = ADDRESS_EXACT
			var flags: Dictionary = result["set"]
			flags["address_confirmed"] = true
			result["text"] = "I can see the sign now - %s. That's exact." % call_address
		"nature":
			nature_known = true
			result["text"] = caller_text()
		"follow_up":
			var follow_up := _follow_up_by_id(str(choice.get("follow_up", "")))
			if not follow_up.is_empty():
				var follow_up_id := str(follow_up.get("id", ""))
				intake_asked[follow_up_id] = true
				var reply := str(follow_up.get("reply", "I don't know. Please just come."))
				if false_alarm and not false_alarm_confessed and bool(follow_up.get("probe", false)):
					false_alarm_confessed = true
					false_alarm_suspected = true
					reply = "Honestly... I don't see anything now. I think I panicked. I'm sorry."
				result["text"] = reply
				var set_flags: Dictionary = result["set"]
				var raw_set: Variant = follow_up.get("set", {})
				if raw_set is Dictionary:
					for key in raw_set:
						set_flags[key] = raw_set[key]
				if follow_up.has("danger"):
					danger = clampf(danger + float(follow_up["danger"]), 0.0, MAX_DANGER)
				if bool(follow_up.get("improve_location", false)):
					location_known = true
					address_confidence = ADDRESS_EXACT
					set_flags["address_confirmed"] = true
		"delay":
			intake_delays += 1
			intake_escalation += 1
			danger = clampf(danger + 3.0, 0.0, MAX_DANGER)
			result["danger"] = 3.0
			if intake_delays >= 3 or (intake_delays >= 2 and not location_known):
				caller_left = true
				if not location_known:
					location_known = true
					address_confidence = ADDRESS_APPROXIMATE
				result["text"] = "The line went dead. A rough location is available from the cell ping."
				result["caller_left"] = true
			else:
				var lines: Array[String] = [
					"I'm still here. Please, I don't know what to do.",
					"Are you still there? I need someone to come now!",
				]
				result["text"] = lines[mini(intake_delays - 1, lines.size() - 1)]
		"cancel":
			false_alarm = true
			false_alarm_confessed = true
			stage = STAGE_RESOLVED
			result["cancel"] = true
			result["text"] = "The caller confirms there is no emergency. Call cancelled."
	return result


func caller_text() -> String:
	if caller_left:
		return "The line is dead. The last known location is on the map."
	if not nature_known:
		return caller_intro
	return dialogue.current_text() if dialogue != null else ""


func _pick_persona() -> String:
	if definition == null:
		return ""
	var curated := str(definition.caller.get("name", "")).strip_edges()
	if not curated.is_empty():
		return curated
	var pool: Array = CALLER_PERSONAS.get(definition.kind, ["Concerned caller"])
	if pool.is_empty():
		return ""
	return str(pool[posmod(intake_seed, pool.size())])


func _pick_mood() -> String:
	if definition == null:
		return "anxious"
	var curated := str(definition.caller.get("mood", "")).strip_edges()
	if CALLER_MOODS.has(curated):
		return curated
	var pools := {
		"medical": ["anxious", "panicking", "calm"],
		"crime": ["anxious", "angry", "evasive"],
		"collision": ["injured", "anxious", "panicking"],
		"fire": ["panicking", "anxious", "calm"],
		"disaster": ["panicking", "anxious", "injured"],
		"protest": ["angry", "calm", "anxious"],
		"major": ["anxious", "panicking", "calm"],
	}
	var pool: Array = pools.get(definition.kind, ["anxious", "calm"])
	return str(pool[posmod(intake_seed, pool.size())])


func _build_follow_ups() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if definition != null:
		var raw: Variant = definition.intake.get("follow_ups", [])
		if raw is Array:
			for item in raw:
				if item is Dictionary and not str(item.get("id", "")).is_empty():
					result.append((item as Dictionary).duplicate(true))
	if result.is_empty() and definition != null:
		var fallback: Array = INTAKE_FOLLOW_UP_FALLBACK.get(definition.kind, [])
		for item in fallback:
			if item is Dictionary:
				result.append((item as Dictionary).duplicate(true))
	return result


func _follow_up_by_id(follow_up_id: String) -> Dictionary:
	for follow_up in intake_follow_ups:
		if str(follow_up.get("id", "")) == follow_up_id:
			return follow_up
	return {}
