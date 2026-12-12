class_name IncidentDefinition
extends RefCounted
## One kind of emergency (a template) and the catalog loader.
##
## Definitions come from data/incidents/incidents.json and are plain data plus a
## branching call dialogue. Everything is RefCounted so it can be tested headlessly.

const KINDS: Array[String] = ["crime", "medical", "collision", "fire", "disaster", "protest", "major"]
const SERVICES: Array[String] = ["police", "fire", "ambulance"]

## Default services per kind, used when a definition lists none (or only unknown ones).
const KIND_SERVICES := {
	"crime": ["police"],
	"medical": ["ambulance"],
	"collision": ["police", "ambulance"],
	"fire": ["fire", "ambulance"],
	"disaster": ["fire", "ambulance"],
	"protest": ["police"],
	"major": ["police", "fire", "ambulance"],
}

const MIN_RESOLVE_MINUTES := 1.0
const MAX_RESOLVE_MINUTES := 720.0
const MAX_DETERIORATION := 50.0
const MAX_WEIGHT := 1000.0
const MAX_REQUIRED_UNITS := 50

var id: String = ""
var kind: String = "crime"
var title: String = ""
var weight: float = 1.0
var services: Array[String] = []
var required_units: int = 1
var base_resolve_minutes: float = 10.0
var deterioration_rate: float = 1.0
var dialogue: Dictionary = {}
## Optional caller persona ({name, mood}) and investigative intake tuning
## ({address_confidence, false_alarm_chance, follow_ups, opening}). Both are
## plain dictionaries so the catalog stays data-driven and save-safe.
var caller: Dictionary = {}
var intake: Dictionary = {}


static func from_dict(incident_id: String, data: Dictionary) -> IncidentDefinition:
	var definition := IncidentDefinition.new()
	definition.id = incident_id
	definition.kind = str(data.get("kind", "crime"))
	if not KINDS.has(definition.kind):
		definition.kind = "crime"
	definition.title = str(data.get("title", ""))
	if definition.title.is_empty():
		definition.title = incident_id.capitalize()
	definition.weight = clampf(_to_float(data.get("weight", 1.0), 1.0), 0.0, MAX_WEIGHT)
	definition.required_units = clampi(_to_int(data.get("required_units", 1), 1), 1, MAX_REQUIRED_UNITS)
	definition.base_resolve_minutes = clampf(
		_to_float(data.get("base_resolve_minutes", 10.0), 10.0), MIN_RESOLVE_MINUTES, MAX_RESOLVE_MINUTES
	)
	definition.deterioration_rate = clampf(
		_to_float(data.get("deterioration_rate", 1.0), 1.0), 0.0, MAX_DETERIORATION
	)
	definition.services = _coerce_services(data.get("services", []), definition.kind)
	definition.dialogue = _coerce_dialogue(data.get("dialogue", {}), definition.title)
	definition.caller = _coerce_dict(data.get("caller", {}))
	definition.intake = _coerce_dict(data.get("intake", {}))
	return definition


## Loads the incident catalog and returns id -> IncidentDefinition.
## Accepts a JSON array, {"incidents": [...]} or a dictionary keyed by id.
static func load_catalog(path: String) -> Dictionary:
	var catalog := {}
	if not FileAccess.file_exists(path):
		return catalog
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		return catalog
	var entries: Array = []
	if parsed is Array:
		entries = parsed
	elif parsed is Dictionary:
		var root: Dictionary = parsed
		if root.get("incidents", null) is Array:
			entries = root["incidents"]
		elif root.has("id") and root.has("kind"):
			entries = [root]
		else:
			for key in root.keys():
				var entry: Variant = root[key]
				if entry is Dictionary:
					var entry_data: Dictionary = entry
					var entry_id := str(key)
					catalog[entry_id] = from_dict(entry_id, entry_data)
			_apply_intake_overlay(catalog, path)
			return catalog
	for entry in entries:
		if entry is Dictionary:
			var entry_data: Dictionary = entry
			var incident_id := str(entry_data.get("id", ""))
			if not incident_id.is_empty():
				catalog[incident_id] = from_dict(incident_id, entry_data)
	_apply_intake_overlay(catalog, path)
	return catalog


## Curated caller/intake overlays live next to the catalog (data/incidents/intake.json)
## so the 102 base scenarios stay untouched. Unknown ids are ignored.
static func _apply_intake_overlay(catalog: Dictionary, catalog_path: String) -> void:
	var overlay_path := catalog_path.get_base_dir().path_join("intake.json")
	if not FileAccess.file_exists(overlay_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(overlay_path))
	if not (parsed is Dictionary):
		return
	var overlay: Dictionary = parsed
	for incident_id in overlay.keys():
		if not catalog.has(str(incident_id)):
			continue
		var definition: IncidentDefinition = catalog[str(incident_id)]
		var extra: Variant = overlay[incident_id]
		if not (extra is Dictionary):
			continue
		var extra_data: Dictionary = extra
		if extra_data.get("caller", null) is Dictionary:
			for key in extra_data["caller"]:
				definition.caller[key] = extra_data["caller"][key]
		if extra_data.get("intake", null) is Dictionary:
			for key in extra_data["intake"]:
				definition.intake[key] = extra_data["intake"][key]


static func _coerce_dict(raw: Variant) -> Dictionary:
	if raw is Dictionary:
		return (raw as Dictionary).duplicate(true)
	return {}


func to_dict() -> Dictionary:
	var service_list: Array = []
	for service in services:
		service_list.append(service)
	return {
		"id": id,
		"kind": kind,
		"title": title,
		"weight": weight,
		"services": service_list,
		"required_units": required_units,
		"base_resolve_minutes": base_resolve_minutes,
		"deterioration_rate": deterioration_rate,
		"dialogue": dialogue.duplicate(true),
		"caller": caller.duplicate(true),
		"intake": intake.duplicate(true),
	}


static func _coerce_services(raw: Variant, kind: String) -> Array[String]:
	var result: Array[String] = []
	if raw is Array:
		for entry in raw:
			var service := str(entry)
			if SERVICES.has(service) and not result.has(service):
				result.append(service)
	if result.is_empty():
		var defaults: Array = KIND_SERVICES.get(kind, ["police"])
		for service in defaults:
			result.append(str(service))
	return result


static func _coerce_dialogue(raw: Variant, title: String) -> Dictionary:
	if raw is Dictionary:
		var dialogue: Dictionary = raw
		if dialogue.get("start", null) is Dictionary:
			return dialogue.duplicate(true)
	return {"start": {"text": title, "choices": []}}


static func _to_float(value: Variant, fallback: float) -> float:
	if value is float or value is int:
		return float(value)
	if value is String and str(value).is_valid_float():
		return str(value).to_float()
	return fallback


static func _to_int(value: Variant, fallback: int) -> int:
	if value is int:
		return int(value)
	if value is float:
		return roundi(float(value))
	if value is String and str(value).is_valid_int():
		return str(value).to_int()
	return fallback
