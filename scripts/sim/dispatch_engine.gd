class_name DispatchEngine
extends RefCounted
## Chooses units for incidents and routes them over the road graph.
## `units` maps unit id -> Unit. Incidents are duck-typed (id, position, road_node,
## definition.services, definition.required_units) so this module stays independent
## from the incidents module.

var network: RoadNetwork = null
var units: Dictionary = {}


func _init(road_network: RoadNetwork, unit_table: Dictionary) -> void:
	network = road_network
	units = unit_table


func nearest_available(service: String, position: Vector2, exclude: Array[int] = []) -> int:
	var best_id := -1
	var best_score := INF
	for key in units:
		var unit: Unit = units[key]
		if unit == null or unit.service != service or not unit.is_available():
			continue
		if exclude.has(unit.id):
			continue
		var score := _travel_score(unit.position, position)
		if score < best_score or (is_equal_approx(score, best_score) and unit.id < best_id):
			best_score = score
			best_id = unit.id
	return best_id


## Nearest available units across every service, for calls whose nature is not
## known yet: the player decides whom to send, the game does not pick for them.
func nearest_units(position: Vector2, limit: int = 4) -> Array[int]:
	var scored: Array[Dictionary] = []
	for key in units:
		var unit: Unit = units[key]
		if unit == null or not unit.is_available():
			continue
		scored.append({"id": unit.id, "score": _travel_score(unit.position, position)})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if is_equal_approx(float(a["score"]), float(b["score"])):
			return int(a["id"]) < int(b["id"])
		return float(a["score"]) < float(b["score"])
	)
	var result: Array[int] = []
	for entry in scored:
		if result.size() >= limit:
			break
		result.append(int(entry["id"]))
	return result


func suggest_for_incident(incident) -> Array[int]:
	var suggested: Array[int] = []
	if incident == null:
		return suggested
	var definition: Variant = incident.get("definition")
	if definition == null:
		return suggested
	var incident_position := _incident_position(incident)
	var required := 1
	var required_raw: Variant = definition.get("required_units")
	if required_raw is int or required_raw is float:
		required = maxi(1, int(required_raw))
	var services: Array[String] = []
	var raw_services: Variant = definition.get("services")
	if raw_services is Array:
		for raw_service in raw_services:
			var service := str(raw_service)
			if not services.has(service):
				services.append(service)
	var already: Array[int] = []
	var raw_assigned: Variant = incident.get("assigned_units")
	if raw_assigned is Array:
		for unit_id in raw_assigned:
			if units.has(unit_id) and units[unit_id].target_incident_id == _incident_id(incident):
				already.append(int(unit_id))
	for service in services:
		var covered := false
		for unit_id in already:
			if units[unit_id].service == service:
				covered = true
				break
		if covered:
			continue
		var first_id := nearest_available(service, incident_position, suggested)
		if first_id >= 0:
			suggested.append(first_id)
	while suggested.size() + already.size() < required and not services.is_empty():
		var added := false
		for extra_service in services:
			var extra_id := nearest_available(extra_service, incident_position, suggested)
			if extra_id < 0:
				continue
			suggested.append(extra_id)
			added = true
			if suggested.size() + already.size() >= required:
				break
		if not added:
			break
	return suggested


func assign(unit_ids: Array[int], incident) -> bool:
	if unit_ids.is_empty() or incident == null:
		return false
	if network == null or not network.is_built():
		return false
	var target_node := _incident_node(incident)
	if target_node < 0:
		return false
	var planned: Array[Dictionary] = []
	var seen: Dictionary = {}
	for unit_id in unit_ids:
		if seen.has(unit_id):
			return false
		seen[unit_id] = true
		var unit: Unit = units.get(unit_id)
		if unit == null or not unit.is_available():
			# A suggested unit may have been taken by another call since the
			# list was built; send the rest instead of failing the whole batch.
			continue
		var from_node := network.nearest_node(unit.position)
		if from_node < 0:
			continue
		var path := network.shortest_path(from_node, target_node)
		if path.is_empty():
			continue
		planned.append({"unit": unit, "path": path})
	if planned.is_empty():
		return false
	var incident_id := _incident_id(incident)
	for entry in planned:
		var assigned_unit: Unit = entry["unit"]
		assigned_unit.assign_path(entry["path"])
		assigned_unit.target_incident_id = incident_id
		assigned_unit.state = Unit.STATE_EN_ROUTE
	return true


func _travel_score(from: Vector2, to: Vector2) -> float:
	if network == null or not network.is_built():
		return from.distance_to(to)
	var from_node := network.nearest_node(from)
	var to_node := network.nearest_node(to)
	if from_node < 0 or to_node < 0:
		return from.distance_to(to)
	var path := network.shortest_path(from_node, to_node)
	if path.is_empty():
		return INF
	return network.path_length(path)


func _incident_position(incident) -> Vector2:
	var raw: Variant = incident.get("position")
	if raw is Vector2:
		return raw
	if raw is Array and raw.size() >= 2:
		return Vector2(float(raw[0]), float(raw[1]))
	return Vector2.ZERO


func _incident_node(incident) -> int:
	if network == null:
		return -1
	var nearest := -1
	var point := Vector2.ZERO
	var has_point := false
	var position: Variant = incident.get("position")
	if position is Vector2:
		point = position
		has_point = true
		nearest = network.nearest_node(point)
	var road_node: Variant = incident.get("road_node")
	var candidate := -1
	if road_node != null:
		candidate = int(road_node)
	if candidate < 0 or candidate >= network.node_positions.size():
		return nearest
	if not has_point or nearest < 0:
		return candidate
	# `road_node` is a graph node in the units contract, but other modules may store a
	# source road index there. Only trust it when it is the node closest to the position.
	var candidate_distance := network.node_positions[candidate].distance_to(point)
	var nearest_distance := network.node_positions[nearest].distance_to(point)
	if candidate_distance <= nearest_distance + 0.01:
		return candidate
	return nearest


func _incident_id(incident) -> int:
	var raw: Variant = incident.get("id")
	if raw is int or raw is float:
		return int(raw)
	return -1
