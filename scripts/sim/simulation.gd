class_name Simulation
extends RefCounted
## Owns the live world: clock, city, road network, units, stations, incidents, economy and meta systems.
## The scene layer only calls setup/tick/commands and listens to the signals below.

signal incident_created(incident)
signal incident_updated(incident)
signal incident_closed(incident, report: Dictionary)
signal unit_updated(unit)
signal money_changed(value: float)
signal reputation_changed(value: float)
signal notification(text: String, kind: String)
## Emitted once when every shift goal is complete; the summary drives the UI.
signal shift_completed(summary: Dictionary)

const CITY_PATH := "res://data/city/berlin-mitte.json"
const INCIDENT_CATALOG_PATH := "res://data/incidents/incidents.json"
const SERVICES: Array[String] = ["police", "fire", "ambulance"]
const UNIT_NAMES := {
	"police": ["Patrol 1", "Patrol 2", "Patrol 3", "Tactical 1"],
	"fire": ["Engine 1", "Engine 2", "Ladder 1", "Rescue 1"],
	"ambulance": ["Medic 1", "Medic 2", "Medic 3", "Medic 4"],
}

var clock: GameClock
var city: CityMapData
var network: RoadNetwork
var economy: Economy
var career: Career
var difficulty: Difficulty
var generator: IncidentGenerator
var dispatch: DispatchEngine

var units: Dictionary = {}
var stations: Array = []
var incidents: Dictionary = {}
var hospitals: Array[Dictionary] = []
var traffic: TrafficSystem
var planner: PatrolPlanner
## Background A* queue: prefetches dispatch routes without blocking the main thread.
var path_queue: PathQueue
## unit id -> {route: PackedInt32Array, index: int}
var patrol_assignments: Dictionary = {}
var auto_dispatch_enabled := true
var investigative_calls := false
const AUTO_DISPATCH_RADIUS := 350.0
## Keeps the call queue busy but survivable: no new call while this many are open.
const MAX_ACTIVE_INCIDENTS := 7
## Reward components, kept here so the UI never re-implements the formula.
const REWARD_BASE := 250.0
const REWARD_PER_SEVERITY := 100.0
const REWARD_SPEED_PER_MINUTE := 2.0
const REWARD_SPEED_WINDOW := 90.0
const REWARD_SAFETY_PER_CASUALTY_SLOT := 60.0
const REWARD_COORDINATION := 150.0
const REWARD_PER_SAVED_CASUALTY := 80.0
const REWARD_SCORE_FACTOR := 3.0
## Career XP for a resolved call, plus the shift-completion bonus.
const XP_BASE := 25
const XP_PER_SEVERITY := 10
const XP_PER_SCORE := 0.05
const SHIFT_BONUS_BASE := 600.0
## Spawn rate accelerates as a shift's calls are resolved, so a shift builds
## from a calm opening to a busy middle instead of being flat.
const PACING_PER_RESOLVED := 0.06
const PACING_MAX := 1.8
## Per-service hiring pools (Recruitment), keyed by service.
var recruitment_pools: Dictionary = {}

var rng := RandomNumberGenerator.new()
var next_unit_id := 1
var next_incident_id := 1
var next_crew_id := 1
var running := false

## Multiplier on incident spawn rate (career/sandbox mode, on top of difficulty).
var spawn_multiplier := 1.0

var _spawn_countdown := 8.0
var _hospital_recovery: Array[Dictionary] = []
## Calls left in the opening burst: a shift starts with two quick calls so the
## player learns to watch the queue, then settles into the paced spawn rhythm.
var _opening_calls_left := 0
var _queue_pressure_notified := false

## Shift scorekeeping, shown in the end-of-shift summary.
var calls_resolved := 0
var calls_failed := 0
var shift_earnings := 0.0
var shift_xp := 0
var shift_saved_casualties := 0
var shift_bonus := 0.0
## Career day of the current shift; the clock can still be on the same day.
var shift_day := 1
var shift_complete := false


func setup(city_data: CityMapData, difficulty_id: String = "normal", seed_value: int = 12345, game_modes: GameModes = null) -> bool:
	if city_data == null:
		return false
	if path_queue != null:
		path_queue.shutdown()
	running = false
	units.clear()
	incidents.clear()
	patrol_assignments.clear()
	_hospital_recovery.clear()
	next_unit_id = 1
	next_incident_id = 1
	next_crew_id = 1
	rng.seed = seed_value
	traffic = TrafficSystem.new(seed_value + 17)
	city = city_data
	clock = GameClock.new()
	difficulty = Difficulty.preset(difficulty_id)
	economy = Economy.new()
	economy.money = difficulty.starting_money
	career = Career.new()
	spawn_multiplier = 1.0
	if game_modes != null:
		economy.money = game_modes.starting_money()
		spawn_multiplier = game_modes.spawn_multiplier()
		if game_modes.is_career():
			career.set_goals(game_modes.shift_descriptor().get("goals", []))
	network = RoadNetwork.new()
	network.build_from_city(city)
	planner = PatrolPlanner.new(network)
	path_queue = PathQueue.new(network, 4)
	var catalog := IncidentDefinition.load_catalog(INCIDENT_CATALOG_PATH)
	generator = IncidentGenerator.new(catalog, rng)
	generator.severity_bonus = int(round(difficulty.severity_bonus))
	_spawn_stations()
	_spawn_hospitals()
	recruitment_pools = {}
	for service in SERVICES:
		var pool := Recruitment.new(rng)
		pool.refresh(service, 3)
		recruitment_pools[service] = pool
	dispatch = DispatchEngine.new(network, units)
	economy.set_unit_upkeep(25.0, units.size())
	economy.income_per_hour = 120.0
	_spawn_countdown = 0.5
	_opening_calls_left = 2
	_queue_pressure_notified = false
	calls_resolved = 0
	calls_failed = 0
	shift_earnings = 0.0
	shift_xp = 0
	shift_saved_casualties = 0
	shift_bonus = 0.0
	shift_day = 1
	if game_modes != null:
		shift_day = maxi(1, int(game_modes.shift_descriptor().get("day", 1)))
	shift_complete = false
	return network.is_built()


func start() -> void:
	running = true


func stop() -> void:
	running = false


func tick(real_seconds: float) -> void:
	if not running or clock == null or real_seconds <= 0.0:
		return
	var minutes := clock.advance(real_seconds)
	if minutes <= 0.0:
		return
	if path_queue != null:
		path_queue.poll_all()
	economy.tick(minutes)
	traffic.update(minutes, clock.hour(), (clock.day() - 1) % 7 >= 5)
	_tick_hospitals(minutes)
	_tick_units(minutes)
	_tick_patrols(minutes)
	_tick_incidents(minutes)
	_spawn_countdown -= minutes
	if _spawn_countdown <= 0.0:
		if incidents.size() < MAX_ACTIVE_INCIDENTS:
			_spawn_incident()
			_opening_calls_left = maxi(0, _opening_calls_left - 1)
			if _opening_calls_left > 0:
				# Second call of the opening burst arrives quickly.
				_spawn_countdown = 1.5
			else:
				var interval := generator.next_spawn_minutes(
					clock.hour(), difficulty.spawn_multiplier * spawn_multiplier
				) / _pacing_multiplier()
				_spawn_countdown = interval * (1.0 + 0.12 * float(incidents.size()))
		else:
			# Queue is full: check back soon instead of piling up unanswered calls.
			_spawn_countdown = 1.0
		_update_queue_pressure()
	money_changed.emit(economy.money)


## Spawn-rate ramp for the current shift: more resolved calls mean a busier city.
func _pacing_multiplier() -> float:
	return clampf(1.0 + PACING_PER_RESOLVED * float(calls_resolved), 1.0, PACING_MAX)


## Warns once when the queue starts backing up, and re-arms when it drains.
func _update_queue_pressure() -> void:
	if incidents.size() >= 6 and not _queue_pressure_notified:
		_queue_pressure_notified = true
		notification.emit("Call queue backing up - %d open calls" % incidents.size(), "warning")
	elif incidents.size() < 4:
		_queue_pressure_notified = false


func dispatch_units(incident_id: int, unit_ids: Array[int]) -> bool:
	if not incidents.has(incident_id):
		return false
	var incident: Incident = incidents[incident_id]
	if not incident.location_known:
		return false
	if unit_ids.is_empty():
		return false
	# Keep only units that can still respond; a suggested unit may have been
	# taken by another call since the dispatch list was built.
	var responsive: Array[int] = []
	for unit_id in unit_ids:
		var unit: Unit = units.get(unit_id)
		if unit != null and unit.is_available() and not responsive.has(unit_id):
			responsive.append(unit_id)
	if responsive.is_empty():
		return false
	if not dispatch.assign(responsive, incident):
		return false
	var assigned: Array[int] = []
	for unit_id in responsive:
		var sent: Unit = units[unit_id]
		if sent.target_incident_id == incident.id and sent.state == Unit.STATE_EN_ROUTE:
			assigned.append(unit_id)
			patrol_assignments.erase(unit_id)
	incident.assign_units(assigned)
	# Explicit service orders are the player's decision. Warn (never silently
	# correct) when no sent service can actually work this kind of call.
	if incident.nature_known and not assigned.is_empty():
		var useful := false
		for unit_id in assigned:
			if units.has(unit_id) and incident.definition.services.has(units[unit_id].service):
				useful = true
				break
		if not useful:
			notification.emit(
				"Wrong service for %s - units will stand by and consume shift time" % incident.definition.title,
				"warning"
			)
	incident_updated.emit(incident)
	for unit_id in assigned:
		if units.has(unit_id):
			unit_updated.emit(units[unit_id])
	return true


## Manual order: pulls a responding or on-scene unit off a call and sends it home.
func recall_unit(unit_id: int) -> Dictionary:
	var unit: Unit = units.get(unit_id)
	if unit == null:
		return {"ok": false, "message": "Unknown unit"}
	if unit.state != "en_route" and unit.state != "on_scene":
		return {"ok": false, "message": "%s cannot be recalled now" % unit.unit_name}
	var incident: Incident = incidents.get(unit.target_incident_id)
	if incident != null:
		incident.assigned_units.erase(unit_id)
		if incident.assigned_units.is_empty() and incident.stage == Incident.STAGE_DISPATCHED:
			incident.stage = Incident.STAGE_REPORTED
		incident_updated.emit(incident)
	_send_unit_home(unit_id)
	unit_updated.emit(unit)
	return {"ok": true, "message": "%s recalled to station" % unit.unit_name}


## Manual order: stands an idle unit down so its crew recovers, or wakes it.
func rest_unit(unit_id: int) -> Dictionary:
	var unit: Unit = units.get(unit_id)
	if unit == null:
		return {"ok": false, "message": "Unknown unit"}
	if unit.state == Unit.STATE_RESTING:
		unit.state = Unit.STATE_IDLE
		unit_updated.emit(unit)
		return {"ok": true, "message": "%s back in service" % unit.unit_name}
	if unit.state != Unit.STATE_IDLE:
		return {"ok": false, "message": "%s cannot rest while %s" % [unit.unit_name, unit.state.replace("_", " ")]}
	if unit.fatigue <= 1.0:
		return {"ok": false, "message": "%s is not tired" % unit.unit_name}
	unit.state = Unit.STATE_RESTING
	unit.target_incident_id = -1
	unit.assign_path(PackedInt32Array())
	unit_updated.emit(unit)
	return {"ok": true, "message": "%s resting - crew recovering" % unit.unit_name}


func answer_call(incident_id: int, choice_index: int) -> Dictionary:
	if not incidents.has(incident_id):
		return {}
	var incident: Incident = incidents[incident_id]
	if incident.dialogue == null:
		return {}
	var choices := incident.intake_choices()
	if choice_index < 0 or choice_index >= choices.size():
		return {}
	var selected: Dictionary = choices[choice_index]
	var intake := str(selected.get("intake", ""))
	if not intake.is_empty():
		var result := incident.answer_intake(selected)
		var node := {
			"text": str(result.get("text", "")),
			"choices": incident.intake_choices(),
		}
		var set_flags: Dictionary = result.get("set", {})
		if not set_flags.is_empty():
			incident.flags.merge(set_flags, true)
			var intake_effect := incident.apply_call_flags(set_flags)
			var intake_summary := Incident.describe_call_effect(intake_effect)
			if not intake_summary.is_empty():
				notification.emit("%s: %s" % [incident.definition.title, intake_summary], "action")
				node["effect"] = intake_effect
		if bool(result.get("caller_left", false)):
			notification.emit("Caller hung up on call #%03d - last location kept" % incident.id, "warning")
		incident_updated.emit(incident)
		return node
	var response := str(selected.get("text", "")).to_lower()
	var node: Dictionary = incident.dialogue.choose(int(selected.get("id", choice_index)))
	var dispatch_status := _dispatch_from_dialogue(incident, response)
	if not dispatch_status.is_empty():
		node = node.duplicate(true)
		node["dispatch_status"] = dispatch_status
	# Fold the call flags into the incident and let the good/bad choices have a
	# real effect on danger and scene progress instead of only unlocking actions.
	incident.flags.merge(incident.dialogue.flags(), true)
	var effect := incident.apply_call_flags(incident.dialogue.flags())
	var summary := Incident.describe_call_effect(effect)
	if not summary.is_empty():
		notification.emit("%s: %s" % [incident.definition.title, summary], "action")
		node = node.duplicate(true)
		node["effect"] = effect
	incident_updated.emit(incident)
	node["choices"] = incident.intake_choices()
	return node


func available_units_for(incident_id: int) -> Array:
	if not incidents.has(incident_id):
		return []
	var incident: Incident = incidents[incident_id]
	if not incident.location_known:
		return []
	# The list never encodes the answer key: every nearby available unit is
	# offered, whatever its service. The player judges from the call what to
	# send, and a wrong service really costs shift time (see dispatch_units).
	# It must not be truncated to a handful, though: with twelve units in the
	# city the six nearest can all be the wrong service, leaving a player with
	# a police call unable to send any police unit at all.
	return dispatch.nearest_units(incident.position, maxi(6, units.size()))


## Counts units of each service that are actually on scene for this incident.
func services_on_scene(incident: Incident) -> Dictionary:
	var counts := {"police": 0, "fire": 0, "ambulance": 0}
	for unit_id in incident.assigned_units:
		if units.has(unit_id):
			var unit: Unit = units[unit_id]
			if unit.state == "on_scene" and unit.target_incident_id == incident.id:
				counts[unit.service] = int(counts.get(unit.service, 0)) + 1
	return counts


func tactical_actions_for(incident_id: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if not incidents.has(incident_id):
		return rows
	var incident: Incident = incidents[incident_id]
	rows = incident.available_actions(services_on_scene(incident))
	for row in rows:
		if row["id"] == "ambulance_transport":
			if incident.casualties <= 0:
				row["enabled"] = false
				row["reason"] = "No casualties on scene"
			elif free_hospital_beds() <= 0:
				row["enabled"] = false
				row["reason"] = "All hospitals at capacity"
	return rows


## Crew-skill multiplier (0.6-1.4) for a service working an incident; 1.0 without units.
func _service_skill_factor(incident: Incident, service: String, action_id: String = "") -> float:
	var total := 0.0
	var count := 0
	var action_bonus := 0.0
	var specialist_ids: Array[String] = []
	for unit_id in incident.assigned_units:
		if units.has(unit_id):
			var unit: Unit = units[unit_id]
			if unit.service == service and unit.state == "on_scene" and unit.target_incident_id == incident.id:
				total += unit.effective_crew_skill()
				count += 1
				action_bonus += float(EquipmentCatalog.total_effects(unit.equipment).get("action_bonus", 0.0))
				var station := _station_by_id(unit.station_id)
				if station != null:
					for specialist_id in station.specialist_ids:
						if not specialist_ids.has(specialist_id):
							specialist_ids.append(specialist_id)
	if count == 0:
		return 1.0
	var factor := clampf((total / float(count)) / 60.0, 0.6, 1.4)
	if not action_id.is_empty():
		factor += SpecialistUnits.action_bonus(specialist_ids, action_id)
	factor += minf(0.3, action_bonus)
	return clampf(factor, 0.6, 1.6)


## Buys a specialist unit for a station when the budget and career rank allow it.
func purchase_specialist(station_id: int, specialist_id: String) -> Dictionary:
	if not SpecialistUnits.is_specialist(specialist_id):
		return {"ok": false, "message": "Unknown specialist unit"}
	var station := _station_by_id(station_id)
	if station == null:
		return {"ok": false, "message": "Unknown station"}
	if station.specialist_ids.has(specialist_id):
		return {"ok": false, "message": "Already assigned to this station"}
	var data := SpecialistUnits.get_unit(specialist_id)
	if not SpecialistUnits.affordable(specialist_id, economy.money, career.rank()):
		return {"ok": false, "message": "Requires rank %d and $%d" % [int(data["required_rank"]), int(data["cost"])]}
	if not economy.debit(float(data["cost"]), "specialist:%s" % specialist_id):
		return {"ok": false, "message": "Not enough money"}
	station.specialist_ids.append(specialist_id)
	money_changed.emit(economy.money)
	return {"ok": true, "message": "%s assigned to %s" % [str(data["label"]), station.name]}


const UNIT_PRICES := {"police": 5000, "fire": 7000, "ambulance": 6000}
const STATION_EXPANSION_COST := 12000


## Buys an extra unit for a service station (fresh crew with one open seat).
func purchase_unit(service: String) -> Dictionary:
	if not UNIT_PRICES.has(service):
		return {"ok": false, "message": "Unknown service"}
	var station := _station_for_service(service)
	if station == null:
		return {"ok": false, "message": "No station for %s" % service}
	var cost := int(UNIT_PRICES[service])
	if not economy.debit(float(cost), "unit:%s" % service):
		return {"ok": false, "message": "Not enough money ($%d)" % cost}
	var unit := Unit.create(next_unit_id, service, station.id, station.position)
	unit.unit_name = "%s %d" % [service.capitalize(), next_unit_id]
	next_unit_id += 1
	var seats := maxi(1, unit.crew_max - 1)
	unit.crew_members = CrewMember.roster(seats, service, rng, next_crew_id)
	next_crew_id += seats
	unit.crew = unit.crew_members.size()
	units[unit.id] = unit
	station.unit_ids.append(unit.id)
	economy.set_unit_upkeep(25.0, units.size())
	money_changed.emit(economy.money)
	unit_updated.emit(unit)
	return {"ok": true, "message": "New %s unit: %s" % [service, unit.unit_name]}


## Adds a crew seat to every unit based at a station.
func expand_station(station_id: int) -> Dictionary:
	var station := _station_by_id(station_id)
	if station == null:
		return {"ok": false, "message": "Unknown station"}
	if not economy.debit(float(STATION_EXPANSION_COST), "station:%d" % station_id):
		return {"ok": false, "message": "Not enough money ($%d)" % STATION_EXPANSION_COST}
	for unit_id in station.unit_ids:
		if units.has(unit_id):
			units[unit_id].crew_max += 1
	money_changed.emit(economy.money)
	return {"ok": true, "message": "%s expanded (+1 seat per unit)" % station.name}


func _station_for_service(service: String) -> Station:
	for station in stations:
		if station.service == service:
			return station
	return null


func _station_by_id(station_id: int) -> Station:
	for station in stations:
		if station.id == station_id:
			return station
	return null


func perform_tactical_action(incident_id: int, action_id: String) -> Dictionary:
	if not incidents.has(incident_id):
		return {"ok": false, "message": "Unknown incident"}
	var incident: Incident = incidents[incident_id]
	var services := services_on_scene(incident)
	var service := "police"
	if Incident.TACTICAL_ACTIONS.has(action_id):
		service = str(Incident.TACTICAL_ACTIONS[action_id]["service"])
	if action_id == "ambulance_transport" and (incident.casualties <= 0 or free_hospital_beds() <= 0):
		return {"ok": false, "message": "No casualty or hospital bed available"}
	var complete_coverage := true
	for needed in incident.definition.services:
		if int(services.get(needed, 0)) <= 0 and not incident.responded_services.has(needed):
			complete_coverage = false
	var useful_units := 0
	for needed in incident.definition.services:
		useful_units += int(services.get(needed, 0))
	complete_coverage = complete_coverage and useful_units >= incident.definition.required_units
	var result := incident.perform_action(action_id, services, _service_skill_factor(incident, service, action_id), complete_coverage)
	if not bool(result.get("ok", false)):
		return result
	if bool(result.get("transport", false)):
		if _transport_casualty(incident):
			result["message"] = "Casualty transported to hospital"
		else:
			result["message"] = "No hospital bed or ambulance available for transport"
	if incident.stage == "resolved":
		_close_incident(incident)
	else:
		incident_updated.emit(incident)
	notification.emit("%s: %s" % [incident.definition.title, str(result.get("message", ""))], "action")
	return result


func station_of_unit(unit_id: int) -> Station:
	if not units.has(unit_id):
		return null
	return _station_by_id(units[unit_id].station_id)


func free_hospital_beds() -> int:
	var free := 0
	for hospital in hospitals:
		free += maxi(0, int(hospital["capacity"]) - int(hospital["patients"]))
	return free


func find_nearest_hospital(position: Vector2, require_bed: bool = true) -> int:
	var best := -1
	var best_distance := INF
	for hospital in hospitals:
		if require_bed and int(hospital["patients"]) >= int(hospital["capacity"]):
			continue
		var distance := position.distance_squared_to(hospital["position"])
		if distance < best_distance:
			best_distance = distance
			best = int(hospital["id"])
	return best


func incident_count() -> int:
	return incidents.size()


func active_units() -> int:
	var count := 0
	for unit in units.values():
		if not unit.is_available():
			count += 1
	return count


## Starts a fresh shift on the same world: replaces the goals and resets the
## scorekeeping. Units, calls and money carry over so the city stays alive.
func begin_shift(shift: Dictionary) -> void:
	if career == null:
		return
	career.goals.clear()
	career.set_goals(shift.get("goals", []))
	calls_resolved = 0
	calls_failed = 0
	shift_earnings = 0.0
	shift_xp = 0
	shift_saved_casualties = 0
	shift_bonus = 0.0
	shift_day = maxi(1, int(shift.get("day", shift_day)))
	shift_complete = false
	_opening_calls_left = 2
	_queue_pressure_notified = false
	_spawn_countdown = minf(_spawn_countdown, 2.0)


func shift_summary() -> Dictionary:
	var goal_rows: Array[Dictionary] = []
	if career != null:
		for goal in career.goals:
			goal_rows.append({
				"id": str(goal.get("id", "")),
				"text": str(goal.get("text", "")),
				"progress": float(goal.get("progress", 0.0)),
				"target": float(goal.get("target", 1.0)),
				"complete": float(goal.get("progress", 0.0)) >= float(goal.get("target", 1.0)),
			})
	return {
		"day": shift_day,
		"clock_day": clock.day() if clock != null else 1,
		"resolved": calls_resolved,
		"failed": calls_failed,
		"earnings": shift_earnings,
		"saved_casualties": shift_saved_casualties,
		"bonus": shift_bonus,
		"xp_gained": shift_xp,
		"money": economy.money if economy != null else 0.0,
		"reputation": economy.reputation if economy != null else 0.0,
		"xp": career.xp if career != null else 0,
		"rank": career.rank_title() if career != null else "",
		"goals": goal_rows,
	}


func snapshot() -> Dictionary:
	var unit_data: Array = []
	for unit in units.values():
		unit_data.append(unit.to_dict())
	var incident_data: Array = []
	for incident in incidents.values():
		incident_data.append(incident.to_dict())
	return {
		"version": 1,
		"clock_minutes": clock.total_minutes,
		"clock_speed": clock.speed,
		"clock_paused": clock.paused,
		"running": running,
		"money": economy.money,
		"reputation": economy.reputation,
		"career": career.to_dict(),
		"units": unit_data,
		"incidents": incident_data,
		"next_unit_id": next_unit_id,
		"next_incident_id": next_incident_id,
		"spawn_countdown": _spawn_countdown,
		"opening_calls_left": _opening_calls_left,
		"calls_resolved": calls_resolved,
		"calls_failed": calls_failed,
		"shift_earnings": shift_earnings,
		"shift_xp": shift_xp,
		"shift_saved_casualties": shift_saved_casualties,
		"shift_bonus": shift_bonus,
		"shift_day": shift_day,
		"shift_complete": shift_complete,
		"hospitals": _hospitals_to_array(),
		"hospital_recovery": _hospital_recovery.duplicate(true),
	}


func restore(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	if clock == null:
		return false
	if data.has("clock_minutes"):
		clock.total_minutes = float(data["clock_minutes"])
	if data.has("clock_speed"):
		clock.set_speed(float(data["clock_speed"]))
	if data.has("clock_paused"):
		clock.paused = bool(data["clock_paused"])
	if data.has("running"):
		running = bool(data["running"])
	if economy == null:
		return false
	if data.has("money"):
		economy.money = float(data["money"])
	if data.has("reputation"):
		economy.reputation = clampf(float(data["reputation"]), 0.0, 100.0)
	if career != null and data.has("career"):
		career.from_dict(data["career"])
	# Additive fields: older saves simply keep the defaults.
	calls_resolved = maxi(0, int(data.get("calls_resolved", calls_resolved)))
	calls_failed = maxi(0, int(data.get("calls_failed", calls_failed)))
	shift_earnings = maxf(0.0, float(data.get("shift_earnings", shift_earnings)))
	shift_xp = maxi(0, int(data.get("shift_xp", shift_xp)))
	shift_saved_casualties = maxi(0, int(data.get("shift_saved_casualties", shift_saved_casualties)))
	shift_bonus = maxf(0.0, float(data.get("shift_bonus", shift_bonus)))
	shift_day = maxi(1, int(data.get("shift_day", shift_day)))
	shift_complete = bool(data.get("shift_complete", shift_complete))
	_opening_calls_left = maxi(0, int(data.get("opening_calls_left", _opening_calls_left)))
	if data.get("hospitals", null) is Array:
		_hospitals_from_array(data["hospitals"])
	if data.get("hospital_recovery", null) is Array:
		_hospital_recovery.clear()
		for raw in data["hospital_recovery"]:
			if raw is Dictionary:
				_hospital_recovery.append((raw as Dictionary).duplicate(true))
	if data.get("units", null) is Array:
		_restore_units(data["units"])
	if data.get("incidents", null) is Array:
		_restore_incidents(data["incidents"])
	if data.has("next_unit_id"):
		next_unit_id = maxi(next_unit_id, int(data["next_unit_id"]))
	if data.has("next_incident_id"):
		next_incident_id = maxi(next_incident_id, int(data["next_incident_id"]))
	if data.has("spawn_countdown"):
		_spawn_countdown = maxf(0.0, float(data["spawn_countdown"]))
	_reconcile_restored_state()
	return true


## Rebuilds the unit dictionary in place (DispatchEngine and stations share it).
func _restore_units(rows: Array) -> void:
	units.clear()
	for raw in rows:
		if raw is not Dictionary:
			continue
		var unit := Unit.from_dict(raw)
		units[unit.id] = unit
		next_unit_id = maxi(next_unit_id, unit.id + 1)
	for station in stations:
		station.unit_ids.clear()
	for unit in units.values():
		for station in stations:
			if station.id == unit.station_id:
				station.unit_ids.append(unit.id)
				break
	dispatch = DispatchEngine.new(network, units)
	economy.set_unit_upkeep(25.0, units.size())


## Rebuilds saved incidents from the catalog, keeping unknown entries out.
func _restore_incidents(rows: Array) -> void:
	incidents.clear()
	for raw in rows:
		if raw is not Dictionary:
			continue
		var definition: IncidentDefinition = null
		if generator != null:
			definition = generator.catalog.get(str(raw.get("definition", "")), null)
		if definition == null:
			continue
		var incident := Incident.from_dict(raw, definition)
		incidents[incident.id] = incident
		next_incident_id = maxi(next_incident_id, incident.id + 1)
		for unit_id in incident.assigned_units:
			if not units.has(unit_id):
				continue
			var unit: Unit = units[unit_id]
			if unit.target_incident_id < 0:
				unit.target_incident_id = incident.id


## Drops cross-references that a loaded save (or an older format) left dangling.
func _reconcile_restored_state() -> void:
	for incident in incidents.values():
		var assigned: Array[int] = []
		for unit_id in incident.assigned_units:
			if units.has(unit_id):
				assigned.append(unit_id)
		incident.assigned_units = assigned
	for unit_id in units.keys():
		var unit: Unit = units[unit_id]
		if unit.target_incident_id < 0:
			continue
		if incidents.has(unit.target_incident_id):
			continue
		# The target call is gone: stop chasing a ghost.
		unit.target_incident_id = -1
		unit.path = PackedInt32Array()
		unit.path_index = 0
		unit.path_travelled = 0.0
		unit.state = Unit.STATE_IDLE


func _spawn_stations() -> void:
	stations = []
	var center := city.bounds.get_center()
	var offsets := {
		"police": Vector2(-city.bounds.size.x * 0.15, -city.bounds.size.y * 0.1),
		"fire": Vector2(city.bounds.size.x * 0.12, -city.bounds.size.y * 0.08),
		"ambulance": Vector2(0.0, city.bounds.size.y * 0.12),
	}
	for service in SERVICES:
		var station := Station.new()
		station.id = stations.size()
		station.service = service
		station.name = "%s station" % service.capitalize()
		var node := network.nearest_node_in_main_component(center + offsets[service])
		station.position = network.node_positions[node] if node >= 0 else center
		stations.append(station)
		var names: Array = UNIT_NAMES[service]
		for i in names.size():
			var unit := Unit.create(next_unit_id, service, station.id, station.position)
			unit.unit_name = names[i]
			next_unit_id += 1
			# Leave one open seat per unit so recruitment has somewhere to place new hires.
			var seats := maxi(1, unit.crew_max - 1)
			unit.crew_members = CrewMember.roster(seats, service, rng, next_crew_id)
			next_crew_id += seats
			unit.crew = unit.crew_members.size()
			units[unit.id] = unit
			station.unit_ids.append(unit.id)


func _tick_units(minutes: float) -> void:
	for unit in units.values():
		var previous_state: String = unit.state
		unit.speed_multiplier = traffic.speed_multiplier(_road_class_for(unit))
		unit.tick(minutes, network)
		# First pass at individual fatigue: crew share the unit's fatigue level.
		for member in unit.crew_members:
			member.fatigue = unit.fatigue
		if unit.state == "transporting" and _unit_path_complete(unit):
			unit.state = "returning"
			_activate_hospital_recovery(unit.id)
			_send_unit_home(unit.id)
		if unit.state != previous_state:
			unit_updated.emit(unit)


func _road_class_for(unit: Unit) -> String:
	if unit.path.size() < 2 or unit.path_index >= unit.path.size() - 1:
		return "default"
	var current: int = unit.path[unit.path_index]
	var next: int = unit.path[unit.path_index + 1]
	for edge in network.adjacency[current]:
		if int(edge["to"]) == next:
			return str(edge["class"])
	return "default"


func _unit_path_complete(unit: Unit) -> bool:
	if unit.path.is_empty():
		return true
	return unit.path_travelled >= network.path_length(unit.path)


func _tick_incidents(minutes: float) -> void:
	for incident_id in incidents.keys():
		var incident: Incident = incidents[incident_id]
		var on_scene := _units_on_scene(incident)
		var service_counts := services_on_scene(incident)
		var matched := 0
		for service in incident.definition.services:
			if int(service_counts.get(service, 0)) > 0 or incident.responded_services.has(service):
				matched += 1
		var coverage := float(matched) / float(maxi(1, incident.definition.services.size()))
		var useful_units := 0
		for service in incident.definition.services:
			useful_units += int(service_counts.get(service, 0))
		coverage = minf(coverage, float(useful_units) / float(maxi(1, incident.definition.required_units)))
		for unit_id in incident.assigned_units:
			if units.has(unit_id):
				var scene_unit: Unit = units[unit_id]
				if scene_unit.state == "on_scene" and scene_unit.target_incident_id == incident.id:
					incident.responded_services[scene_unit.service] = true
		# An approximate address makes the first crew search the area: a real
		# cost for not pinning the location down during intake.
		if on_scene > 0 and incident.address_confidence != Incident.ADDRESS_EXACT and not incident.flags.has("address_search_started"):
			incident.flags["address_search_started"] = true
			incident.danger = minf(Incident.MAX_DANGER, incident.danger + 6.0)
			notification.emit(
				"%s - units are searching the area (%s)" % [incident.definition.title, incident.address_label()],
				"warning"
			)
		var events := incident.tick(minutes, on_scene, coverage)
		for event in events:
			notification.emit("%s - %s" % [incident.definition.title, _event_text(event, incident)], "info")
		# A crew on scene can confirm a false alarm instead of chasing it.
		if incident.false_alarm and on_scene > 0 and not incident.is_finished():
			if not incident.flags.has("false_alarm_check_minute"):
				incident.flags["false_alarm_check_minute"] = incident.elapsed_minutes
			elif incident.elapsed_minutes - float(incident.flags["false_alarm_check_minute"]) >= 1.5:
				incident.stage = Incident.STAGE_RESOLVED
				notification.emit("%s - crew on scene finds no emergency" % incident.definition.title, "info")
		incident_updated.emit(incident)
		if incident.stage == "resolved" or incident.stage == "failed":
			_close_incident(incident)


## Player-facing text for an incident event id.
func _event_text(event: String, incident: Incident) -> String:
	match event:
		"unit_arrived":
			return "first unit on scene"
		"situation_escalated":
			return "situation escalating - severity %d" % incident.severity
		"casualty_reported":
			return "casualty reported"
		"incident_failed":
			return "call lost - scene out of control"
		"scene_secured":
			return "scene secured"
	return event.replace("_", " ")


func _units_on_scene(incident: Incident) -> int:
	var count := 0
	for unit_id in incident.assigned_units:
		if units.has(unit_id):
			var unit: Unit = units[unit_id]
			if unit.state == "on_scene" and unit.target_incident_id == incident.id:
				count += 1
	return count


func _close_incident(incident: Incident) -> void:
	var report := incident.final_report()
	var rank_before := career.rank() if career != null else 0
	var service_count := incident.responded_services.size()
	report["services"] = service_count
	if bool(report.get("false_alarm", false)):
		# A false alarm is neither a triumph nor a failure: no cash, no
		# reputation gain, and the responding units still spent their time.
		report["success"] = true
		report["reward"] = 0.0
		report["reward_parts"] = {}
		report["reputation_delta"] = 0.0
		report["xp"] = 0
		calls_resolved += 1
		notification.emit("False alarm: %s - no emergency found" % incident.definition.title, "info")
	elif bool(report.get("success", false)):
		var parts := _reward_parts(incident, report)
		var reward := 0.0
		for key in parts.keys():
			reward += float(parts[key])
		var reputation_gain := maxf(
			0.5,
			2.0 + (1.0 if service_count >= 2 else 0.0) - 0.5 * float(report.get("casualties", 0))
		)
		var xp_gain := XP_BASE + XP_PER_SEVERITY * incident.severity + roundi(float(report.get("score", 0)) * XP_PER_SCORE)
		report["reward"] = reward
		report["reward_parts"] = parts
		report["reputation_delta"] = reputation_gain
		report["xp"] = xp_gain
		calls_resolved += 1
		shift_earnings += reward
		shift_xp += xp_gain
		economy.credit(reward, "Resolved: %s" % incident.definition.title)
		economy.reputation = minf(100.0, economy.reputation + reputation_gain)
		career.add_progress("resolve_incidents", 1)
		career.add_progress("earn_money", reward)
		# A transport already counted this casualty as saved; do not count it
		# again just because the scene ended with zero casualties left.
		if int(report.get("casualties", 0)) == 0 and int(report.get("saved_casualties", 0)) == 0:
			career.add_progress("save_casualties", 1)
		career.add_xp(xp_gain)
	else:
		calls_failed += 1
		# Failure costs more for a serious call, but a background call the
		# player never reached should not wipe the budget in one go.
		var penalty := minf(economy.money, 120.0 + 80.0 * float(incident.severity))
		if penalty > 0.0:
			economy.debit(penalty, "Failed: %s" % incident.definition.title)
		var reputation_loss := 2.0 + float(incident.severity)
		report["reward"] = -penalty
		report["reputation_delta"] = -reputation_loss
		report["xp"] = 0
		economy.reputation = maxf(0.0, economy.reputation - reputation_loss)
	incidents.erase(incident.id)
	for unit_id in incident.assigned_units:
		if units.has(unit_id) and units[unit_id].target_incident_id == incident.id and units[unit_id].state != Unit.STATE_TRANSPORTING:
			_send_unit_home(unit_id)
	incident_closed.emit(incident, report)
	money_changed.emit(economy.money)
	reputation_changed.emit(economy.reputation)
	if career != null and career.rank() > rank_before:
		notification.emit("Promoted: %s" % career.rank_title(), "success")
	_check_shift_complete()


## Emits the end-of-shift summary exactly once when every goal is complete.
func _check_shift_complete() -> void:
	if shift_complete or career == null or career.goals.is_empty():
		return
	if not career.all_complete():
		return
	shift_complete = true
	var day := maxi(1, clock.day())
	var income := maxf(0.5, difficulty.income_multiplier)
	shift_bonus = SHIFT_BONUS_BASE * (1.0 + 0.15 * float(day)) * income
	economy.credit(shift_bonus, "Shift completion bonus")
	var bonus_xp := 60 + 20 * day
	var rank_before := career.rank()
	career.add_xp(bonus_xp)
	if career.rank() > rank_before:
		notification.emit("Promoted: %s" % career.rank_title(), "success")
	shift_xp += bonus_xp
	money_changed.emit(economy.money)
	var summary := shift_summary()
	summary["bonus"] = shift_bonus
	summary["bonus_xp"] = bonus_xp
	shift_completed.emit(summary)


## Cash breakdown for a successful call. Coordination only pays when units from
## more than one service actually worked the scene.
func _reward_parts(incident: Incident, report: Dictionary) -> Dictionary:
	var response := float(report.get("response_minutes", 0.0))
	var casualties := float(report.get("casualties", 0))
	var service_count := incident.responded_services.size()
	return {
		"base": REWARD_BASE + REWARD_PER_SEVERITY * float(incident.severity),
		"speed": clampf(REWARD_SPEED_WINDOW - response, 0.0, REWARD_SPEED_WINDOW) * REWARD_SPEED_PER_MINUTE,
		"safety": maxf(0.0, 3.0 - casualties) * REWARD_SAFETY_PER_CASUALTY_SLOT,
		"rescue": float(report.get("saved_casualties", 0)) * REWARD_PER_SAVED_CASUALTY,
		"coordination": REWARD_COORDINATION * float(maxi(0, service_count - 1)),
		"score": float(report.get("score", 0)) * REWARD_SCORE_FACTOR,
	}


func _spawn_incident() -> void:
	var incident := generator.generate(city, clock.hour())
	if incident == null:
		return
	incident.id = next_incident_id
	next_incident_id += 1
	if investigative_calls:
		_prepare_intake(incident)
	incidents[incident.id] = incident
	incident_created.emit(incident)
	notification.emit("Incoming call: %s" % incident.public_title(), "call")
	_prefetch_routes(incident)


## Warms the path cache for the units that will most likely respond to this call.
func _prefetch_routes(incident: Incident) -> void:
	if path_queue == null or network == null or incident.definition == null:
		return
	var target := network.nearest_node(incident.position)
	for service in incident.definition.services:
		var unit := _nearest_available_unit(service, incident.position)
		if unit != null:
			path_queue.request(network.nearest_node(unit.position), target)


func _nearest_available_unit(service: String, position: Vector2) -> Unit:
	var best: Unit = null
	var best_distance := INF
	for unit in units.values():
		if unit.service != service or not unit.is_available():
			continue
		var distance: float = unit.position.distance_squared_to(position)
		if distance < best_distance:
			best_distance = distance
			best = unit
	return best


## Releases background path tasks. Call before discarding the simulation.
func shutdown() -> void:
	if path_queue != null:
		path_queue.shutdown()
		path_queue = null


func _send_unit_home(unit_id: int) -> void:
	if not units.has(unit_id):
		return
	var unit: Unit = units[unit_id]
	unit.target_incident_id = -1
	unit.state = "returning"
	var station_position := city.bounds.get_center()
	for station in stations:
		if station.id == unit.station_id:
			station_position = station.position
			break
	var from_node := network.nearest_node(unit.position)
	var to_node := network.nearest_node(station_position)
	unit.assign_path(network.shortest_path(from_node, to_node))


## JSON-safe hospital rows for the save snapshot (Vector2 -> [x, y]).
func _hospitals_to_array() -> Array:
	var rows: Array = []
	for hospital in hospitals:
		var row := hospital.duplicate(true)
		var position: Vector2 = row["position"]
		row["position"] = [position.x, position.y]
		rows.append(row)
	return rows


func _hospitals_from_array(rows: Array) -> void:
	hospitals = []
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		var position: Variant = row.get("position", [0.0, 0.0])
		if position is Array and (position as Array).size() >= 2:
			row["position"] = Vector2(float(position[0]), float(position[1]))
		elif not (position is Vector2):
			row["position"] = Vector2.ZERO
		hospitals.append(row)


func _spawn_hospitals() -> void:
	hospitals = []
	_hospital_recovery = []
	var center := city.bounds.get_center()
	var positions: Array[Vector2] = [
		center + Vector2(-city.bounds.size.x * 0.2, city.bounds.size.y * 0.15),
		center + Vector2(city.bounds.size.x * 0.22, city.bounds.size.y * 0.18),
	]
	var names: Array[String] = ["General Hospital", "St. Mary Emergency Department"]
	for i in positions.size():
		var node := network.nearest_node_in_main_component(positions[i])
		hospitals.append({
			"id": i,
			"name": names[i] if i < names.size() else "Clinic %d" % i,
			"position": network.node_positions[node] if node >= 0 else positions[i],
			"node": node,
			"capacity": 12,
			"patients": 0,
		})


func _transport_casualty(incident: Incident) -> bool:
	var hospital_index := find_nearest_hospital(incident.position)
	if hospital_index < 0:
		return false
	var ambulance_id := -1
	for unit_id in incident.assigned_units:
		if units.has(unit_id):
			var candidate: Unit = units[unit_id]
			if candidate.service == "ambulance" and candidate.state == "on_scene" and candidate.target_incident_id == incident.id:
				ambulance_id = unit_id
				break
	if ambulance_id < 0:
		return false
	hospitals[hospital_index]["patients"] = int(hospitals[hospital_index]["patients"]) + 1
	incident.casualties = maxi(0, incident.casualties - 1)
	incident.saved_casualties += 1
	shift_saved_casualties += 1
	if career != null:
		career.add_progress("save_casualties", 1)
	var unit: Unit = units[ambulance_id]
	unit.state = "transporting"
	unit.target_incident_id = -1
	var from_node := network.nearest_node(unit.position)
	var to_node: int = int(hospitals[hospital_index]["node"])
	unit.assign_path(network.shortest_path(from_node, to_node))
	# The bed is held for this casualty right away, but it only frees up again
	# after the ambulance has actually reached the hospital.
	_hospital_recovery.append({
		"hospital_id": hospital_index,
		"minutes_left": 15.0,
		"unit_id": unit.id,
		"active": false,
	})
	unit_updated.emit(unit)
	return true


## A transporting ambulance reached the hospital: start the bed recovery timer.
func _activate_hospital_recovery(unit_id: int) -> void:
	for job in _hospital_recovery:
		if int(job.get("unit_id", -1)) == unit_id and not bool(job.get("active", false)):
			job["active"] = true
			return


func _tick_hospitals(minutes: float) -> void:
	var remaining: Array[Dictionary] = []
	for job in _hospital_recovery:
		if not bool(job.get("active", false)):
			remaining.append(job)
			continue
		job["minutes_left"] = float(job["minutes_left"]) - minutes
		if float(job["minutes_left"]) > 0.0:
			remaining.append(job)
		else:
			var hospital: Dictionary = hospitals[int(job["hospital_id"])]
			hospital["patients"] = maxi(0, int(hospital["patients"]) - 1)
	_hospital_recovery = remaining


## ---------------------------------------------------------------- management HQ

## Hires a candidate from a service pool into the unit with the most open seats.
func hire_candidate(service: String, candidate_id: int) -> Dictionary:
	var pool: Recruitment = recruitment_pools.get(service)
	if pool == null:
		return {"ok": false, "message": "Unknown service"}
	var member: CrewMember = pool.find_candidate(candidate_id)
	if member == null:
		return {"ok": false, "message": "Candidate not found"}
	var unit: Unit = _unit_with_open_seat(service)
	if unit == null:
		return {"ok": false, "message": "No %s unit has an open seat" % service}
	var cost := pool.hiring_fee(member)
	if not economy.debit(float(cost), "hire:%s" % member.full_name):
		return {"ok": false, "message": "Not enough money ($%d needed)" % cost}
	unit.crew_members.append(member)
	unit.crew = unit.crew_members.size()
	pool.take_candidate(candidate_id)
	if pool.count() == 0:
		pool.refresh(service, 3)
	money_changed.emit(economy.money)
	unit_updated.emit(unit)
	return {"ok": true, "message": "%s joined %s" % [member.full_name, unit.unit_name]}


func purchase_equipment(unit_id: int, item_id: String) -> Dictionary:
	var unit: Unit = units.get(unit_id)
	if unit == null:
		return {"ok": false, "message": "Unknown unit"}
	if unit.equipment.has(item_id):
		return {"ok": false, "message": "Already equipped"}
	var item := EquipmentCatalog.get_item(item_id)
	if item.is_empty():
		return {"ok": false, "message": "Unknown equipment"}
	if not EquipmentCatalog.affordable(item_id, economy.money, career.rank()):
		return {"ok": false, "message": "Requires rank %d and $%d" % [int(item.get("required_rank", 0)), int(item.get("cost", 0))]}
	if not economy.debit(float(item.get("cost", 0)), "equipment:%s" % item_id):
		return {"ok": false, "message": "Not enough money"}
	unit.equipment.append(item_id)
	money_changed.emit(economy.money)
	unit_updated.emit(unit)
	return {"ok": true, "message": "%s equipped on %s" % [str(item.get("label", item_id)), unit.unit_name]}


func train_unit(unit_id: int, program_id: String) -> Dictionary:
	var unit: Unit = units.get(unit_id)
	if unit == null:
		return {"ok": false, "message": "Unknown unit"}
	var program := EquipmentCatalog.get_training(program_id)
	if program.is_empty():
		return {"ok": false, "message": "Unknown training program"}
	if not EquipmentCatalog.training_affordable(program_id, economy.money, career.rank()):
		return {"ok": false, "message": "Requires rank %d and $%d" % [int(program.get("rank", 0)), int(program.get("cost", 0))]}
	if not economy.debit(float(program.get("cost", 0)), "training:%s" % program_id):
		return {"ok": false, "message": "Not enough money"}
	var share := float(program.get("xp", 0)) / maxf(1.0, float(unit.crew_members.size()))
	for member in unit.crew_members:
		member.add_experience(share)
	career.add_xp(maxi(1, int(program.get("xp", 0)) / 4))
	money_changed.emit(economy.money)
	unit_updated.emit(unit)
	return {"ok": true, "message": "%s completed by %s" % [str(program.get("label", program_id)), unit.unit_name]}


func management_recruit_rows(service: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var pool: Recruitment = recruitment_pools.get(service)
	if pool == null:
		return rows
	var seat := _unit_with_open_seat(service)
	for member in pool.candidates:
		var cost := pool.hiring_fee(member)
		var reason := ""
		if seat == null:
			reason = "No %s unit has an open seat" % service
		elif economy.money < float(cost):
			reason = "Not enough money"
		rows.append({
			"id": member.id,
			"name": member.full_name,
			"service": member.service,
			"role": member.role,
			"skill": int(round(member.skill)),
			"fatigue": int(round(member.fatigue)),
			"cost": cost,
			"enabled": reason.is_empty(),
			"reason": reason,
		})
	return rows


func management_equipment_rows(unit_id: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var unit: Unit = units.get(unit_id)
	if unit == null:
		return rows
	for item_id in EquipmentCatalog.item_ids(unit.service):
		var item := EquipmentCatalog.get_item(item_id)
		var reason := ""
		if unit.equipment.has(item_id):
			reason = "Already equipped"
		elif not EquipmentCatalog.affordable(item_id, economy.money, career.rank()):
			reason = "Requires rank %d and $%d" % [int(item.get("required_rank", 0)), int(item.get("cost", 0))]
		rows.append({
			"id": item_id,
			"label": str(item.get("label", item_id)),
			"detail": str(item.get("description", "")),
			"cost": int(item.get("cost", 0)),
			"enabled": reason.is_empty(),
			"reason": reason,
		})
	return rows


func management_training_rows(unit_id: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var unit: Unit = units.get(unit_id)
	if unit == null:
		return rows
	for program_id in EquipmentCatalog.training_ids(unit.service):
		var program := EquipmentCatalog.get_training(program_id)
		var reason := ""
		if not EquipmentCatalog.training_affordable(program_id, economy.money, career.rank()):
			reason = "Requires rank %d and $%d" % [int(program.get("rank", 0)), int(program.get("cost", 0))]
		rows.append({
			"id": program_id,
			"label": str(program.get("label", program_id)),
			"detail": str(program.get("description", "")),
			"cost": int(program.get("cost", 0)),
			"enabled": reason.is_empty(),
			"reason": reason,
		})
	return rows


func management_specialist_rows(station_id: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var station := _station_by_id(station_id)
	if station == null:
		return rows
	for specialist_id in SpecialistUnits.for_service(station.service):
		var data := SpecialistUnits.get_unit(specialist_id)
		var reason := ""
		if station.specialist_ids.has(specialist_id):
			reason = "Already assigned"
		elif not SpecialistUnits.affordable(specialist_id, economy.money, career.rank()):
			reason = "Requires rank %d and $%d" % [int(data.get("required_rank", 0)), int(data.get("cost", 0))]
		rows.append({
			"id": specialist_id,
			"label": str(data.get("label", specialist_id)),
			"detail": str(data.get("description", "")),
			"cost": int(data.get("cost", 0)),
			"enabled": reason.is_empty(),
			"reason": reason,
		})
	return rows


func refresh_recruitment(service: String) -> void:
	if recruitment_pools.has(service):
		recruitment_pools[service].refresh(service, 3)


func _unit_with_open_seat(service: String) -> Unit:
	var best: Unit = null
	for unit in units.values():
		if unit.service != service:
			continue
		if unit.crew_members.size() >= unit.crew_max:
			continue
		if best == null or unit.crew_members.size() < best.crew_members.size():
			best = unit
	return best


## ---------------------------------------------------------------- patrols

## Sends an idle unit on a patrol loop around the city.
func assign_patrol(unit_id: int, waypoint_count: int = 6) -> Dictionary:
	var unit: Unit = units.get(unit_id)
	if unit == null:
		return {"ok": false, "message": "Unknown unit"}
	if not unit.is_available() and unit.state != "patrolling":
		return {"ok": false, "message": "Unit is not available"}
	var route := planner.plan_route(unit.position, waypoint_count, rng)
	if route.is_empty():
		return {"ok": false, "message": "No patrol route available"}
	patrol_assignments[unit_id] = {"route": route, "index": 0}
	_advance_patrol_leg(unit)
	return {"ok": true, "message": "%s is patrolling" % unit.unit_name}


func cancel_patrol(unit_id: int) -> bool:
	if not patrol_assignments.has(unit_id):
		return false
	patrol_assignments.erase(unit_id)
	if units.has(unit_id):
		var unit: Unit = units[unit_id]
		if unit.state == "patrolling":
			unit.state = "idle"
			unit.assign_path(PackedInt32Array())
			unit_updated.emit(unit)
	return true


func unit_patrolling(unit_id: int) -> bool:
	return patrol_assignments.has(unit_id)


func _advance_patrol_leg(unit: Unit) -> void:
	if not patrol_assignments.has(unit.id):
		return
	var assignment: Dictionary = patrol_assignments[unit.id]
	var route: PackedInt32Array = assignment["route"]
	if route.is_empty():
		patrol_assignments.erase(unit.id)
		return
	var index := int(assignment["index"]) % route.size()
	var from_node := network.nearest_node(unit.position)
	var path := network.shortest_path(from_node, route[index])
	assignment["index"] = (index + 1) % route.size()
	if path.is_empty():
		return
	unit.state = "patrolling"
	unit.target_incident_id = -1
	unit.assign_path(path)
	unit_updated.emit(unit)


func _tick_patrols(_minutes: float) -> void:
	for unit_id in patrol_assignments.keys():
		if not units.has(unit_id):
			patrol_assignments.erase(unit_id)
			continue
		var unit: Unit = units[unit_id]
		if unit.state != "patrolling":
			patrol_assignments.erase(unit_id)
			continue
		if _unit_path_complete(unit):
			_advance_patrol_leg(unit)
		if not auto_dispatch_enabled or not patrol_assignments.has(unit_id):
			continue
		var incident := _nearest_dispatchable_incident(unit)
		if incident == null:
			continue
		unit.state = "idle"
		var ids: Array[int] = [unit.id]
		if dispatch_units(incident.id, ids):
			patrol_assignments.erase(unit_id)
		else:
			unit.state = "patrolling"


func _nearest_dispatchable_incident(unit: Unit) -> Incident:
	var best: Incident = null
	var best_distance := AUTO_DISPATCH_RADIUS
	for value in incidents.values():
		var incident: Incident = value
		if incident.is_finished() or not incident.location_known or not incident.nature_known:
			continue
		if not incident.definition.services.has(unit.service):
			continue
		var already_assigned := false
		for assigned_id in incident.assigned_units:
			if units.has(assigned_id) and units[assigned_id].service == unit.service:
				already_assigned = true
				break
		if already_assigned:
			continue
		var distance: float = unit.position.distance_to(incident.position)
		if distance <= best_distance:
			best_distance = distance
			best = incident
	return best

## A phone order actually assigns available vehicles. Restrict explicit orders to
## the named service(s); a generic "send units" requests the recommended team.
func _dispatch_from_dialogue(incident: Incident, response: String) -> String:
	if not (response.begins_with("dispatch ") or response.begins_with("send ") or response.contains(" and send units") or response.contains(" and send an ambulance")):
		return ""
	var requested: Array[String] = []
	if response.contains("police") or response.contains("patrol"):
		requested.append("police")
	if response.contains("fire") or response.contains("engine"):
		requested.append("fire")
	if response.contains("ambulance") or response.contains("medic"):
		requested.append("ambulance")
	if not incident.location_known:
		return "DISPATCH: Need the caller location before sending vehicles."
	var selected: Array[int] = []
	if requested.is_empty():
		selected.assign(available_units_for(incident.id))
	else:
		# Explicit service orders are player decisions, not filtered by the hidden answer key.
		for service in requested:
			var covered := false
			for assigned_id in incident.assigned_units:
				var assigned_unit: Unit = units.get(assigned_id)
				if assigned_unit != null and assigned_unit.service == service:
					covered = true
			if not covered:
				var nearest := dispatch.nearest_available(service, incident.position, selected)
				if nearest >= 0:
					selected.append(nearest)
	if selected.is_empty():
		if not incident.assigned_units.is_empty():
			return "DISPATCH: Response already assigned; check the map for status."
		return "DISPATCH: No matching vehicle available. Assign a unit manually."
	var before := incident.assigned_units.size()
	if dispatch_units(incident.id, selected):
		return "DISPATCH: %d additional vehicle(s) assigned. Live routes on map." % (incident.assigned_units.size() - before)
	return "DISPATCH: Unable to route the selected vehicles. Try another unit."

func _prepare_intake(incident: Incident) -> void:
	if incident.definition == null:
		return
	# Some callers already have a valid location fix; others must confirm it.
	var location_fix := incident.id % 3 == 0
	var confidence := str(incident.definition.intake.get("address_confidence", "")).strip_edges()
	if not [Incident.ADDRESS_EXACT, Incident.ADDRESS_APPROXIMATE, Incident.ADDRESS_UNKNOWN].has(confidence):
		match incident.id % 5:
			0, 1:
				confidence = Incident.ADDRESS_EXACT
			2, 3:
				confidence = Incident.ADDRESS_APPROXIMATE
			_:
				confidence = Incident.ADDRESS_UNKNOWN
	if location_fix and confidence == Incident.ADDRESS_UNKNOWN:
		confidence = Incident.ADDRESS_APPROXIMATE
	var street := ""
	if incident.road_node >= 0 and incident.road_node < city.roads.size():
		street = str(city.roads[incident.road_node].get("name", "")).strip_edges()
	var district := city.district_at(incident.position)
	var address := district if street.is_empty() else street + ", " + district
	if address.strip_edges().is_empty():
		address = city.display_name + ", near the road junction"
	var false_alarm_chance := _false_alarm_chance_for(incident)
	incident.begin_intake(
		address,
		confidence,
		location_fix,
		incident.id,
		str(incident.definition.intake.get("opening", ""))
	)
	incident.false_alarm = false_alarm_chance > 0.0 and rng.randf() < false_alarm_chance


## Chance that a call is a false alarm. Catalog entries can override it; the
## kind-based defaults keep ordinary calls mostly real while letting vague
## "someone is shouting" reports occasionally turn out to be nothing.
func _false_alarm_chance_for(incident: Incident) -> float:
	var raw: Variant = incident.definition.intake.get("false_alarm_chance", null)
	if raw is int or raw is float:
		return clampf(float(raw), 0.0, 1.0)
	if incident.severity >= 3:
		return 0.03
	var by_kind := {
		"crime": 0.07,
		"medical": 0.04,
		"collision": 0.03,
		"fire": 0.04,
		"disaster": 0.02,
		"protest": 0.06,
		"major": 0.08,
	}
	return float(by_kind.get(incident.definition.kind, 0.04))
