class_name IncidentGenerator
extends RefCounted
## Picks incidents from the catalog, weighted by kind and time of day, and spawns
## them on a random road point of the city.

const BASE_SPAWN_MINUTES := 9.0
const MIN_SPAWN_MINUTES := 1.0
const MAX_SPAWN_MINUTES := 45.0

var catalog: Dictionary = {}
var rng: RandomNumberGenerator
## Applied to every rolled severity (difficulty preset); clamped to the valid range.
var severity_bonus: int = 0

var _next_id: int = 0
var _recent_ids: Array[String] = []


func _init(p_catalog: Dictionary, p_rng: RandomNumberGenerator) -> void:
	catalog = p_catalog
	if p_rng != null:
		rng = p_rng
	else:
		rng = RandomNumberGenerator.new()
		rng.randomize()


## Final weight of a definition at a given hour (base weight * time-of-day factor).
func weight_for(definition: IncidentDefinition, hour: int) -> float:
	if definition == null:
		return 0.0
	return maxf(0.0, definition.weight) * _time_multiplier(definition.kind, hour)


func pick_definition(hour: int) -> IncidentDefinition:
	if catalog.is_empty():
		return null
	var ids: Array[String] = []
	for key in catalog.keys():
		ids.append(str(key))
	ids.sort()
	var total := 0.0
	for incident_id in ids:
		var definition: IncidentDefinition = catalog[incident_id]
		total += weight_for(definition, hour)
	if total <= 0.0:
		var fallback: IncidentDefinition = catalog[ids[rng.randi_range(0, ids.size() - 1)]]
		return fallback
	var roll := rng.randf() * total
	var cumulative := 0.0
	for incident_id in ids:
		var definition: IncidentDefinition = catalog[incident_id]
		cumulative += weight_for(definition, hour)
		if roll < cumulative:
			return definition
	var last: IncidentDefinition = catalog[ids[ids.size() - 1]]
	return last


## Minutes until the next call. Higher difficulty and busier hours mean shorter gaps.
func next_spawn_minutes(hour: int, difficulty: float) -> float:
	var h := posmod(hour, 24)
	var hour_factor := 1.0
	if h < 6 or h >= 22:
		hour_factor = 0.8
	elif (h >= 7 and h <= 9) or (h >= 16 and h <= 19):
		hour_factor = 0.65
	var difficulty_factor := clampf(difficulty, 0.1, 10.0)
	var jitter := rng.randf_range(0.75, 1.35)
	return clampf(BASE_SPAWN_MINUTES * hour_factor / difficulty_factor * jitter, MIN_SPAWN_MINUTES, MAX_SPAWN_MINUTES)


## Builds a fresh incident on a random road point. `hour` defaults to a random one.
func generate(city: CityMapData, hour: int = -1) -> Incident:
	var spawn_hour := hour
	if spawn_hour < 0:
		spawn_hour = rng.randi_range(0, 23)
	var definition := pick_definition(spawn_hour)
	for attempt in range(5):
		if definition == null or not _recent_ids.has(definition.id):
			break
		definition = pick_definition(spawn_hour)
	if definition == null:
		return null
	_recent_ids.append(definition.id)
	if _recent_ids.size() > 5:
		_recent_ids.pop_front()
	var incident := Incident.new(definition, _next_id, _roll_severity())
	_next_id += 1
	if city != null:
		var placement := _pick_road_point(city)
		var point: Vector2 = placement["position"]
		incident.position = point
		incident.road_node = int(placement["road_index"])
	incident.dialogue = CallDialogue.new(definition.dialogue)
	incident.dialogue.start()
	return incident


func _roll_severity() -> int:
	var roll := rng.randf()
	var severity := 1
	if roll < 0.55:
		severity = 1
	elif roll < 0.85:
		severity = 2
	else:
		severity = 3
	return clampi(severity + severity_bonus, 1, Incident.MAX_SEVERITY)


func _pick_road_point(city: CityMapData) -> Dictionary:
	if city.roads.is_empty():
		return {"position": city.bounds.get_center(), "road_index": -1}
	var road_index := rng.randi_range(0, city.roads.size() - 1)
	var road: Dictionary = city.roads[road_index]
	var points: PackedVector2Array = road["points"]
	if points.is_empty():
		return {"position": city.bounds.get_center(), "road_index": road_index}
	return {"position": points[rng.randi_range(0, points.size() - 1)], "road_index": road_index}


func _time_multiplier(kind: String, hour: int) -> float:
	var h := posmod(hour, 24)
	var is_night := h < 6 or h >= 22
	var is_rush := (h >= 7 and h <= 9) or (h >= 16 and h <= 19)
	var is_workday := h >= 9 and h < 17
	match kind:
		"crime":
			return 1.8 if is_night else (0.8 if is_rush else 1.0)
		"medical":
			return 1.3 if is_night else 1.0
		"collision":
			return 2.0 if is_rush else (0.6 if is_night else 1.0)
		"fire":
			return 1.2 if is_night else 0.9
		"disaster":
			return 1.0
		"protest":
			return 0.2 if is_night else (1.6 if is_workday else 1.0)
		"major":
			return 1.1 if is_night else 1.0
	return 1.0
