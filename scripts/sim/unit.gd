class_name Unit
extends RefCounted
## One dispatchable emergency vehicle. Pure simulation state: a unit follows a
## RoadNetwork path, builds fatigue while working and reports when it can be sent out.
##
## `state` uses readable string states from the architecture contract so saves stay
## portable: idle, en_route, on_scene, transporting, returning, resting.

const STATE_IDLE := "idle"
const STATE_EN_ROUTE := "en_route"
const STATE_ON_SCENE := "on_scene"
const STATE_TRANSPORTING := "transporting"
const STATE_RETURNING := "returning"
const STATE_RESTING := "resting"
const STATE_PATROLLING := "patrolling"

const STATES: Array[String] = [
	STATE_IDLE, STATE_EN_ROUTE, STATE_ON_SCENE,
	STATE_TRANSPORTING, STATE_RETURNING, STATE_RESTING, STATE_PATROLLING,
]

## Kph -> meters per game minute (a game minute is 1/60 of an hour).
const METERS_PER_MINUTE_PER_KPH := 1000.0 / 60.0
const MAX_FATIGUE := 100.0
## At 100 fatigue a unit is at most 30% slower.
const MAX_FATIGUE_SPEED_PENALTY := 0.3

const FATIGUE_EN_ROUTE_PER_MINUTE := 0.4
const FATIGUE_ON_SCENE_PER_MINUTE := 1.2
const FATIGUE_TRANSPORT_PER_MINUTE := 0.8
const FATIGUE_RETURNING_PER_MINUTE := 0.2
const FATIGUE_REST_RECOVERY_PER_MINUTE := 3.0
const FATIGUE_IDLE_RECOVERY_PER_MINUTE := 0.5

const SERVICE_DEFAULTS := {
	"police": {"speed_kph": 70.0, "crew": 2},
	"fire": {"speed_kph": 45.0, "crew": 4},
	"ambulance": {"speed_kph": 65.0, "crew": 2},
}

const SERVICE_EQUIPMENT := {
	"police": ["radio", "first_aid", "traffic_kit"],
	"fire": ["hose", "ladder", "breathing_apparatus", "extinguisher"],
	"ambulance": ["stretcher", "defibrillator", "first_aid", "oxygen"],
}

const SERVICE_PREFIXES := {
	"police": "Police",
	"fire": "Fire",
	"ambulance": "Ambulance",
}

var id: int = 0
var service: String = "police"
var unit_name: String = ""
var station_id: int = 0
var position: Vector2 = Vector2.ZERO
var state: String = STATE_IDLE
var speed_kph: float = 0.0
## External multiplier (traffic, weather) applied on top of the base speed.
var speed_multiplier: float = 1.0
var crew: int = 0
var crew_max: int = 0
var fatigue: float = 0.0
var equipment: Array[String] = []
## Individual crew assigned to this unit (created by the simulation).
var crew_members: Array[CrewMember] = []
## -1 while the unit has no incident to attend.
var target_incident_id: int = -1
var path: PackedInt32Array = PackedInt32Array()
## Index of the last path node the unit has reached (0 at the start of a path).
var path_index: int = 0
## Meters travelled along `path`.
var path_travelled: float = 0.0


static func create(unit_id: int, unit_service: String, unit_station_id: int, start_position: Vector2) -> Unit:
	var unit := Unit.new()
	unit.id = unit_id
	unit.service = unit_service
	unit.station_id = unit_station_id
	unit.position = start_position
	unit._apply_service_defaults()
	return unit


func assign_path(new_path: PackedInt32Array) -> void:
	path = new_path
	path_index = 0
	path_travelled = 0.0


func tick(delta_minutes: float, network: RoadNetwork) -> void:
	if delta_minutes <= 0.0:
		return
	if _is_moving() and not path.is_empty() and network != null and network.is_built():
		_advance(delta_minutes, network)
	_update_fatigue(delta_minutes)


func effective_speed() -> float:
	var penalty := MAX_FATIGUE_SPEED_PENALTY * clampf(fatigue, 0.0, MAX_FATIGUE) / MAX_FATIGUE
	var equipment_bonus := float(EquipmentCatalog.total_effects(equipment).get("speed_bonus", 0.0))
	return maxf(0.0, speed_kph * (1.0 + equipment_bonus) * (1.0 - penalty) * clampf(speed_multiplier, 0.0, 1.0))


func is_available() -> bool:
	return (state == STATE_IDLE or state == STATE_RETURNING or state == STATE_PATROLLING) and crew > 0


## Average effective skill of the assigned crew (fatigue-adjusted). 60 when unstaffed.
func effective_crew_skill() -> float:
	var skill := 60.0
	if not crew_members.is_empty():
		var total := 0.0
		for member in crew_members:
			total += member.effective_skill()
		skill = total / float(crew_members.size())
	skill += 100.0 * float(EquipmentCatalog.total_effects(equipment).get("skill_bonus", 0.0))
	return clampf(skill, 0.0, 100.0)


func to_dict() -> Dictionary:
	var path_list: Array = []
	for node in path:
		path_list.append(node)
	var member_data: Array = []
	for member in crew_members:
		member_data.append(member.to_dict())
	return {
		"id": id,
		"service": service,
		"unit_name": unit_name,
		"station_id": station_id,
		"position": [position.x, position.y],
		"state": state,
		"speed_kph": speed_kph,
		"crew": crew,
		"crew_max": crew_max,
		"crew_members": member_data,
		"fatigue": fatigue,
		"equipment": equipment.duplicate(),
		"target_incident_id": target_incident_id,
		"path": path_list,
		"path_index": path_index,
		"path_travelled": path_travelled,
	}


static func from_dict(data: Dictionary) -> Unit:
	var unit := Unit.new()
	unit.id = int(data.get("id", 0))
	unit.service = str(data.get("service", "police"))
	unit.station_id = int(data.get("station_id", 0))
	unit._apply_service_defaults()
	unit.unit_name = str(data.get("unit_name", unit.unit_name))
	unit.position = _vector_from(data.get("position", [0.0, 0.0]))
	unit.state = str(data.get("state", STATE_IDLE))
	unit.speed_kph = float(data.get("speed_kph", unit.speed_kph))
	unit.crew = int(data.get("crew", unit.crew))
	unit.crew_max = int(data.get("crew_max", unit.crew))
	unit.crew_members.clear()
	for member_data in data.get("crew_members", []):
		if member_data is Dictionary:
			unit.crew_members.append(CrewMember.from_dict(member_data))
	unit.fatigue = clampf(float(data.get("fatigue", 0.0)), 0.0, MAX_FATIGUE)
	if data.has("equipment"):
		unit.equipment.clear()
		for item in data["equipment"]:
			unit.equipment.append(str(item))
	unit.target_incident_id = int(data.get("target_incident_id", -1))
	unit.path = _path_from(data.get("path", []))
	unit.path_index = int(data.get("path_index", 0))
	unit.path_travelled = float(data.get("path_travelled", 0.0))
	return unit


func _apply_service_defaults() -> void:
	var defaults: Dictionary = SERVICE_DEFAULTS.get(service, {})
	speed_kph = float(defaults.get("speed_kph", 60.0))
	crew = int(defaults.get("crew", 2))
	crew_max = crew
	equipment.clear()
	for item in SERVICE_EQUIPMENT.get(service, ["radio"]):
		equipment.append(str(item))
	unit_name = "%s %d" % [str(SERVICE_PREFIXES.get(service, "Unit")), id]


func _advance(delta_minutes: float, network: RoadNetwork) -> void:
	path_travelled += effective_speed() * METERS_PER_MINUTE_PER_KPH * delta_minutes
	var total := network.path_length(path)
	if path_travelled >= total:
		path_travelled = total
		path_index = path.size() - 1
		position = network.node_positions[path[path.size() - 1]]
		if state == STATE_EN_ROUTE:
			state = STATE_ON_SCENE
		elif state == STATE_RETURNING:
			state = STATE_IDLE
		return
	position = network.path_position(path, path_travelled)
	path_index = 0
	var remaining := path_travelled
	for i in range(path.size() - 1):
		var segment := network.node_positions[path[i]].distance_to(network.node_positions[path[i + 1]])
		if remaining < segment:
			break
		remaining -= segment
		path_index = i + 1


func _update_fatigue(delta_minutes: float) -> void:
	var rate := -FATIGUE_IDLE_RECOVERY_PER_MINUTE
	if state == STATE_EN_ROUTE:
		rate = FATIGUE_EN_ROUTE_PER_MINUTE
	elif state == STATE_ON_SCENE:
		rate = FATIGUE_ON_SCENE_PER_MINUTE
	elif state == STATE_TRANSPORTING:
		rate = FATIGUE_TRANSPORT_PER_MINUTE
	elif state == STATE_RETURNING:
		rate = FATIGUE_RETURNING_PER_MINUTE
	elif state == STATE_PATROLLING:
		rate = FATIGUE_EN_ROUTE_PER_MINUTE
	elif state == STATE_RESTING:
		rate = -FATIGUE_REST_RECOVERY_PER_MINUTE
	if rate > 0.0:
		var resistance := clampf(float(EquipmentCatalog.total_effects(equipment).get("fatigue_resistance", 0.0)), 0.0, 0.5)
		rate *= 1.0 - resistance
	fatigue = clampf(fatigue + rate * delta_minutes, 0.0, MAX_FATIGUE)


func _is_moving() -> bool:
	return state == STATE_EN_ROUTE or state == STATE_RETURNING or state == STATE_TRANSPORTING or state == STATE_PATROLLING


static func _vector_from(raw: Variant) -> Vector2:
	if raw is Vector2:
		return raw
	if raw is Array and raw.size() >= 2:
		return Vector2(float(raw[0]), float(raw[1]))
	return Vector2.ZERO


static func _path_from(raw: Variant) -> PackedInt32Array:
	var packed := PackedInt32Array()
	if raw is PackedInt32Array:
		packed.append_array(raw)
	elif raw is Array:
		for node in raw:
			packed.append(int(node))
	return packed
