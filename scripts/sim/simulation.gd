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

var rng := RandomNumberGenerator.new()
var next_unit_id := 1
var next_incident_id := 1
var running := false

var _spawn_countdown := 8.0


func setup(city_data: CityMapData, difficulty_id: String = "normal", seed_value: int = 12345) -> bool:
	if city_data == null:
		return false
	rng.seed = seed_value
	city = city_data
	clock = GameClock.new()
	difficulty = Difficulty.preset(difficulty_id)
	economy = Economy.new()
	economy.money = difficulty.starting_money
	career = Career.new()
	network = RoadNetwork.new()
	network.build_from_city(city)
	var catalog := IncidentDefinition.load_catalog(INCIDENT_CATALOG_PATH)
	generator = IncidentGenerator.new(catalog, rng)
	_spawn_stations()
	dispatch = DispatchEngine.new(network, units)
	economy.set_unit_upkeep(25.0, units.size())
	economy.income_per_hour = 120.0
	_spawn_countdown = 8.0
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
	economy.tick(minutes)
	_tick_units(minutes)
	_tick_incidents(minutes)
	_spawn_countdown -= minutes
	if _spawn_countdown <= 0.0:
		_spawn_incident()
		_spawn_countdown = generator.next_spawn_minutes(clock.hour(), difficulty.spawn_multiplier)
	money_changed.emit(economy.money)


func dispatch_units(incident_id: int, unit_ids: Array[int]) -> bool:
	if not incidents.has(incident_id):
		return false
	var incident: Incident = incidents[incident_id]
	if unit_ids.is_empty():
		return false
	if not dispatch.assign(unit_ids, incident):
		return false
	incident.assign_units(unit_ids)
	incident_updated.emit(incident)
	for unit_id in unit_ids:
		if units.has(unit_id):
			unit_updated.emit(units[unit_id])
	return true


func answer_call(incident_id: int, choice_index: int) -> Dictionary:
	if not incidents.has(incident_id):
		return {}
	var incident: Incident = incidents[incident_id]
	if incident.dialogue == null:
		return {}
	var node: Dictionary = incident.dialogue.choose(choice_index)
	incident_updated.emit(incident)
	return node


func available_units_for(incident_id: int) -> Array:
	if not incidents.has(incident_id):
		return []
	return dispatch.suggest_for_incident(incidents[incident_id])


func incident_count() -> int:
	return incidents.size()


func active_units() -> int:
	var count := 0
	for unit in units.values():
		if not unit.is_available():
			count += 1
	return count


func snapshot() -> Dictionary:
	var unit_data: Array = []
	for unit in units.values():
		unit_data.append(unit.to_dict())
	return {
		"version": 1,
		"clock_minutes": clock.total_minutes,
		"money": economy.money,
		"reputation": economy.reputation,
		"career": career.to_dict(),
		"units": unit_data,
	}


func restore(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	if clock == null:
		return false
	if data.has("clock_minutes"):
		clock.total_minutes = float(data["clock_minutes"])
	if economy == null:
		return false
	if data.has("money"):
		economy.money = float(data["money"])
	if data.has("reputation"):
		economy.reputation = clampf(float(data["reputation"]), 0.0, 100.0)
	if career != null and data.has("career"):
		career.from_dict(data["career"])
	return true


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
		var node := network.nearest_node(center + offsets[service])
		station.position = network.node_positions[node] if node >= 0 else center
		stations.append(station)
		var names: Array = UNIT_NAMES[service]
		for i in names.size():
			var unit := Unit.create(next_unit_id, service, station.id, station.position)
			unit.unit_name = names[i]
			next_unit_id += 1
			units[unit.id] = unit
			station.unit_ids.append(unit.id)


func _tick_units(minutes: float) -> void:
	for unit in units.values():
		var previous_state: String = unit.state
		unit.tick(minutes, network)
		if unit.state != previous_state:
			unit_updated.emit(unit)


func _tick_incidents(minutes: float) -> void:
	for incident_id in incidents.keys():
		var incident: Incident = incidents[incident_id]
		var on_scene := _units_on_scene(incident)
		var events := incident.tick(minutes, on_scene)
		for event in events:
			notification.emit("%s - %s" % [incident.definition.title, event], "info")
		incident_updated.emit(incident)
		if incident.stage == "resolved" or incident.stage == "failed":
			_close_incident(incident)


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
	if bool(report.get("success", false)):
		var reward := 400.0 + float(report.get("score", 0)) * 5.0
		economy.credit(reward, "Resolved: %s" % incident.definition.title)
		economy.reputation = minf(100.0, economy.reputation + 2.0)
		career.add_progress("resolve_incidents", 1)
	else:
		var penalty := minf(economy.money, 300.0)
		if penalty > 0.0:
			economy.debit(penalty, "Failed: %s" % incident.definition.title)
		economy.reputation = maxf(0.0, economy.reputation - 5.0)
	incidents.erase(incident.id)
	for unit_id in incident.assigned_units:
		_send_unit_home(unit_id)
	incident_closed.emit(incident, report)
	reputation_changed.emit(economy.reputation)


func _spawn_incident() -> void:
	var incident := generator.generate(city, clock.hour())
	if incident == null:
		return
	incident.id = next_incident_id
	next_incident_id += 1
	incidents[incident.id] = incident
	incident_created.emit(incident)
	notification.emit("Incoming call: %s" % incident.definition.title, "call")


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
