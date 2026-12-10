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
const MILESTONE_THRESHOLDS: Array[float] = [25.0, 50.0, 75.0]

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

var _first_unit_minute: float = -1.0
var _emitted_milestones: Dictionary = {}


func _init(p_definition: IncidentDefinition = null, p_id: int = 0, p_severity: int = 1) -> void:
	definition = p_definition
	id = p_id
	severity = clampi(p_severity, 1, MAX_SEVERITY)
	danger = 10.0 + 5.0 * float(severity)
	if definition != null:
		dialogue = CallDialogue.new(definition.dialogue)


## Advances the incident. `units_on_scene` is the number of units currently at the site.
## Returns an event log such as ["unit_arrived", "smoke_reported", "scene_secured"].
func tick(delta_minutes: float, units_on_scene: int) -> Array[String]:
	var events: Array[String] = []
	if delta_minutes <= 0.0 or is_finished():
		return events
	elapsed_minutes += delta_minutes
	var units := maxi(0, units_on_scene)

	if units > 0 and stage != STAGE_ON_SCENE:
		stage = STAGE_ON_SCENE
		if _first_unit_minute < 0.0:
			_first_unit_minute = elapsed_minutes
		events.append("unit_arrived")

	var deterioration := 1.0
	if definition != null:
		deterioration = definition.deterioration_rate
	if units <= 0:
		danger += deterioration * severity_multiplier() * delta_minutes
	else:
		danger -= float(units) * (1.5 + 0.5 * float(severity)) * delta_minutes
		progress_minutes += float(units) * delta_minutes
	danger = clampf(danger, 0.0, MAX_DANGER)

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
	elif danger <= 0.0 or progress_ratio() >= 1.0:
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
	return {
		"success": success,
		"score": score,
		"casualties": casualties,
		"response_minutes": snappedf(maxf(0.0, response_minutes), 0.1),
	}


func _milestone_event(threshold: float) -> String:
	var kind := "major"
	if definition != null:
		kind = definition.kind
	var pool: Array = MILESTONE_EVENTS.get(kind, MILESTONE_EVENTS["major"])
	var index := clampi(int(threshold / 25.0) - 1, 0, pool.size() - 1)
	return str(pool[index])
