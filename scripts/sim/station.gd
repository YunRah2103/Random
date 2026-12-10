class_name Station
extends RefCounted
## A service station (police, fire or ambulance) where units are based.
## Pure data: DispatchEngine and the integration layer read the position and unit list.

var id: int = 0
var name: String = ""
var service: String = "police"
var position: Vector2 = Vector2.ZERO
var unit_ids: Array[int] = []
## Purchased specialist units attached to this station (see SpecialistUnits).
var specialist_ids: Array[String] = []


static func create(station_id: int, station_name: String, station_service: String, station_position: Vector2) -> Station:
	var station := Station.new()
	station.id = station_id
	station.name = station_name
	station.service = station_service
	station.position = station_position
	return station


func add_unit(unit_id: int) -> void:
	if not unit_ids.has(unit_id):
		unit_ids.append(unit_id)


func remove_unit(unit_id: int) -> bool:
	var index := unit_ids.find(unit_id)
	if index < 0:
		return false
	unit_ids.remove_at(index)
	return true


func unit_count() -> int:
	return unit_ids.size()


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"service": service,
		"position": [position.x, position.y],
		"unit_ids": unit_ids.duplicate(),
		"specialist_ids": specialist_ids.duplicate(),
	}


static func from_dict(data: Dictionary) -> Station:
	var station := Station.new()
	station.id = int(data.get("id", 0))
	station.name = str(data.get("name", ""))
	station.service = str(data.get("service", "police"))
	var raw_position: Variant = data.get("position", [0.0, 0.0])
	if raw_position is Vector2:
		station.position = raw_position
	elif raw_position is Array and raw_position.size() >= 2:
		station.position = Vector2(float(raw_position[0]), float(raw_position[1]))
	for unit_id in data.get("unit_ids", []):
		station.unit_ids.append(int(unit_id))
	for specialist_id in data.get("specialist_ids", []):
		station.specialist_ids.append(str(specialist_id))
	return station
