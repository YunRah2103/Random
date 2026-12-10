class_name EquipmentCatalog
extends RefCounted
## Static catalog of purchasable equipment and training for emergency units.
##
## Pure data (`ITEMS`, `TRAINING_PROGRAMS`) plus the queries the shop UI, the
## economy and the career system need. Entries are normalized on read: missing
## or malformed fields fall back to safe defaults and unknown ids return `{}`
## instead of failing. Gear with service `"all"` fits every service.
##
## The class is never instanced - every accessor is static.

const SERVICE_ALL := "all"
const SERVICES: Array[String] = ["police", "fire", "ambulance"]

## Effect keys understood by `effect()` and `total_effects()`, with their range.
const EFFECT_KEYS: Array[String] = [
	"skill_bonus", "speed_bonus", "fatigue_resistance", "action_bonus", "protection",
]
const EFFECT_LIMITS: Dictionary = {
	"skill_bonus": {"min": 0.0, "max": 1.0},
	"speed_bonus": {"min": 0.0, "max": 0.5},
	"fatigue_resistance": {"min": 0.0, "max": 0.3},
	"action_bonus": {"min": 0.0, "max": 1.0},
	"protection": {"min": 0.0, "max": 0.3},
}

## Purchasable gear: id -> {id, label, service, cost, required_rank, effects, description}.
const ITEMS: Dictionary = {
	# --- Police ---
	"body_camera": {
		"id": "body_camera",
		"label": "Body Camera",
		"service": "police",
		"cost": 450.0,
		"required_rank": 0,
		"effects": {"skill_bonus": 0.05, "action_bonus": 0.05},
		"description": "Records encounters and improves the evidence gathered on scene.",
	},
	"ballistic_vest": {
		"id": "ballistic_vest",
		"label": "Ballistic Vest",
		"service": "police",
		"cost": 900.0,
		"required_rank": 1,
		"effects": {"protection": 0.2, "skill_bonus": 0.05},
		"description": "Body armour that protects officers during armed responses.",
	},
	"thermal_camera": {
		"id": "thermal_camera",
		"label": "Thermal Camera",
		"service": "police",
		"cost": 1500.0,
		"required_rank": 2,
		"effects": {"skill_bonus": 0.1, "action_bonus": 0.15},
		"description": "Finds suspects hidden in darkness, smoke or dense crowds.",
	},
	"riot_shield": {
		"id": "riot_shield",
		"label": "Riot Shield",
		"service": "police",
		"cost": 1200.0,
		"required_rank": 3,
		"effects": {"protection": 0.3, "skill_bonus": 0.1},
		"description": "Heavy shield for crowd control and armed standoffs.",
	},
	# --- Fire ---
	"fire_hose": {
		"id": "fire_hose",
		"label": "High-Pressure Hose",
		"service": "fire",
		"cost": 600.0,
		"required_rank": 0,
		"effects": {"action_bonus": 0.1},
		"description": "Reinforced hose that delivers more water to the seat of a fire.",
	},
	"thermal_imager": {
		"id": "thermal_imager",
		"label": "Thermal Imager",
		"service": "fire",
		"cost": 1100.0,
		"required_rank": 1,
		"effects": {"skill_bonus": 0.1, "action_bonus": 0.1},
		"description": "Sees through smoke to locate victims and hidden hot spots.",
	},
	"hazmat_suit": {
		"id": "hazmat_suit",
		"label": "Hazmat Suit",
		"service": "fire",
		"cost": 1800.0,
		"required_rank": 2,
		"effects": {"protection": 0.3, "fatigue_resistance": 0.15},
		"description": "Sealed suit for dangerous materials and contaminated scenes.",
	},
	"hydraulic_rescue_kit": {
		"id": "hydraulic_rescue_kit",
		"label": "Hydraulic Rescue Kit",
		"service": "fire",
		"cost": 2400.0,
		"required_rank": 3,
		"effects": {"action_bonus": 0.2, "skill_bonus": 0.05},
		"description": "Cutters and spreaders for extricating casualties from wrecks.",
	},
	# --- Ambulance ---
	"trauma_kit": {
		"id": "trauma_kit",
		"label": "Trauma Kit",
		"service": "ambulance",
		"cost": 500.0,
		"required_rank": 0,
		"effects": {"skill_bonus": 0.1, "action_bonus": 0.05},
		"description": "Field dressings and tourniquets for heavy bleeding.",
	},
	"oxygen_tank": {
		"id": "oxygen_tank",
		"label": "Oxygen Tank",
		"service": "ambulance",
		"cost": 700.0,
		"required_rank": 1,
		"effects": {"skill_bonus": 0.05, "fatigue_resistance": 0.05},
		"description": "Extra oxygen supply for long transports and smoke inhalation.",
	},
	"spinal_board": {
		"id": "spinal_board",
		"label": "Spinal Board",
		"service": "ambulance",
		"cost": 800.0,
		"required_rank": 1,
		"effects": {"action_bonus": 0.1, "protection": 0.05},
		"description": "Immobilises casualties before moving them from a scene.",
	},
	"defibrillator": {
		"id": "defibrillator",
		"label": "Defibrillator",
		"service": "ambulance",
		"cost": 1400.0,
		"required_rank": 1,
		"effects": {"action_bonus": 0.15, "skill_bonus": 0.05},
		"description": "Restarts a failing heart and stabilises critical patients.",
	},
	# --- Shared by every service ---
	"emergency_radio": {
		"id": "emergency_radio",
		"label": "Emergency Radio",
		"service": "all",
		"cost": 350.0,
		"required_rank": 0,
		"effects": {"action_bonus": 0.05},
		"description": "Reliable squad radio that keeps responders in contact.",
	},
	"siren_upgrade": {
		"id": "siren_upgrade",
		"label": "Siren Upgrade",
		"service": "all",
		"cost": 650.0,
		"required_rank": 1,
		"effects": {"speed_bonus": 0.05},
		"description": "Louder siren and lights that clear traffic faster.",
	},
}

## Training courses: id -> {id, label, services, cost, rank, xp, description}.
## A course with `"all"` in `services` is open to every service.
const TRAINING_PROGRAMS: Dictionary = {
	"first_aid_refresher": {
		"id": "first_aid_refresher",
		"label": "First Aid Refresher",
		"services": ["police", "fire", "ambulance"],
		"cost": 400.0,
		"rank": 0,
		"xp": 100,
		"description": "Keeps every responder current on basic life support.",
	},
	"defensive_driving": {
		"id": "defensive_driving",
		"label": "Defensive Driving",
		"services": ["police", "fire", "ambulance"],
		"cost": 550.0,
		"rank": 1,
		"xp": 120,
		"description": "Faster, safer response driving through dense traffic.",
	},
	"crowd_control": {
		"id": "crowd_control",
		"label": "Crowd Control",
		"services": ["police"],
		"cost": 800.0,
		"rank": 2,
		"xp": 160,
		"description": "De-escalation and formation work for protests and riots.",
	},
	"advanced_tactics": {
		"id": "advanced_tactics",
		"label": "Advanced Tactics",
		"services": ["police"],
		"cost": 900.0,
		"rank": 1,
		"xp": 180,
		"description": "Room clearing, pursuit coordination and arrest drills.",
	},
	"heavy_rescue": {
		"id": "heavy_rescue",
		"label": "Heavy Rescue",
		"services": ["fire"],
		"cost": 1100.0,
		"rank": 2,
		"xp": 220,
		"description": "Collapsed structures, vehicles and industrial extrication.",
	},
	"mass_casualty_triage": {
		"id": "mass_casualty_triage",
		"label": "Mass Casualty Triage",
		"services": ["fire", "ambulance"],
		"cost": 1300.0,
		"rank": 2,
		"xp": 260,
		"description": "Sorting many casualties quickly when an incident overwhelms the scene.",
	},
	"incident_command": {
		"id": "incident_command",
		"label": "Incident Command",
		"services": ["all"],
		"cost": 1500.0,
		"rank": 2,
		"xp": 300,
		"description": "Runs multi-service scenes and coordinates every responding unit.",
	},
}


## Every equipment id, or - when `service` is given - the ids whose service
## matches it exactly. Shared `"all"` gear is only listed for `"all"`; use
## `items_for_service()` for the gear a service can actually use.
static func item_ids(service: String = "") -> Array[String]:
	var wanted := _requested_service(service)
	var result: Array[String] = []
	for key in ITEMS:
		var item_id := str(key)
		if wanted.is_empty():
			result.append(item_id)
			continue
		if str(get_item(item_id).get("service", SERVICE_ALL)) == wanted:
			result.append(item_id)
	return result


## Normalized copy of one equipment entry, or `{}` for unknown ids.
static func get_item(item_id: String) -> Dictionary:
	var raw: Variant = ITEMS.get(item_id)
	if not (raw is Dictionary):
		return {}
	return _normalize_item(item_id, raw)


## Ids of the gear a service can use, including shared `"all"` gear. An unknown
## service only receives the shared gear; an empty service returns everything.
static func items_for_service(service: String) -> Array[String]:
	var wanted := _requested_service(service)
	if wanted.is_empty():
		return item_ids()
	var result: Array[String] = []
	for item_id in item_ids():
		var item_service := str(get_item(item_id).get("service", SERVICE_ALL))
		if item_service == wanted or item_service == SERVICE_ALL:
			result.append(item_id)
	return result


## True when the player can pay for the item and has the required rank.
static func affordable(item_id: String, money: float, rank: int) -> bool:
	var item := get_item(item_id)
	if item.is_empty():
		return false
	return money >= float(item["cost"]) and rank >= int(item["required_rank"])


## One effect value of an item, or `default_value` for unknown ids or keys.
static func effect(item_id: String, key: String, default_value: float = 0.0) -> float:
	var item := get_item(item_id)
	if item.is_empty():
		return default_value
	var effects: Dictionary = item["effects"]
	if not effects.has(key):
		return default_value
	return float(effects[key])


## Effects of a set of item ids summed per key. Every key in `EFFECT_KEYS` is
## present in the result; unknown ids contribute nothing. Accepts any array so
## callers can pass plain literals - ids are stringified defensively.
static func total_effects(ids: Array) -> Dictionary:
	var totals: Dictionary = {}
	for key in EFFECT_KEYS:
		totals[key] = 0.0
	for raw_id in ids:
		var item := get_item(str(raw_id))
		if item.is_empty():
			continue
		var effects: Dictionary = item["effects"]
		for key in EFFECT_KEYS:
			totals[key] = float(totals[key]) + float(effects.get(key, 0.0))
	return totals


## Every training program id, or the programs open to `service` (including
## programs marked `"all"`). An empty service returns every program.
static func training_ids(service: String = "") -> Array[String]:
	var wanted := _requested_service(service)
	var result: Array[String] = []
	for key in TRAINING_PROGRAMS:
		var program_id := str(key)
		if wanted.is_empty():
			result.append(program_id)
			continue
		var services: Array = get_training(program_id).get("services", [])
		if services.has(wanted) or services.has(SERVICE_ALL):
			result.append(program_id)
	return result


## Normalized copy of one training entry, or `{}` for unknown ids.
static func get_training(program_id: String) -> Dictionary:
	var raw: Variant = TRAINING_PROGRAMS.get(program_id)
	if not (raw is Dictionary):
		return {}
	return _normalize_training(program_id, raw)


## True when the player can pay for the course and has the required rank.
static func training_affordable(program_id: String, money: float, rank: int) -> bool:
	var program := get_training(program_id)
	if program.is_empty():
		return false
	return money >= float(program["cost"]) and rank >= int(program["rank"])


## Rank needed to buy an equipment item or training program; 0 for unknown ids.
static func rank_required(entry_id: String) -> int:
	var item := get_item(entry_id)
	if not item.is_empty():
		return int(item["required_rank"])
	var program := get_training(entry_id)
	if not program.is_empty():
		return int(program["rank"])
	return 0


## Price of an equipment item or training program; 0.0 for unknown ids.
static func cost_of(entry_id: String) -> float:
	var item := get_item(entry_id)
	if not item.is_empty():
		return float(item["cost"])
	return float(get_training(entry_id).get("cost", 0.0))


static func _normalize_item(item_id: String, raw: Dictionary) -> Dictionary:
	return {
		"id": str(raw.get("id", item_id)),
		"label": str(raw.get("label", item_id.capitalize())),
		"service": _entry_service(raw.get("service", SERVICE_ALL)),
		"cost": maxf(0.0, _to_float(raw.get("cost", 0.0))),
		"required_rank": maxi(0, int(_to_float(raw.get("required_rank", 0.0)))),
		"effects": _normalize_effects(raw.get("effects", {})),
		"description": str(raw.get("description", "")),
	}


static func _normalize_training(program_id: String, raw: Dictionary) -> Dictionary:
	var services := _service_list(raw.get("services", []))
	if services.is_empty():
		services.append(SERVICE_ALL)
	return {
		"id": str(raw.get("id", program_id)),
		"label": str(raw.get("label", program_id.capitalize())),
		"services": services,
		"cost": maxf(0.0, _to_float(raw.get("cost", 0.0))),
		"rank": maxi(0, int(_to_float(raw.get("rank", 0.0)))),
		"xp": maxi(0, int(_to_float(raw.get("xp", 0.0)))),
		"description": str(raw.get("description", "")),
	}


## Normalized effects dictionary: every known key, values clamped to their range.
static func _normalize_effects(raw: Variant) -> Dictionary:
	var source: Dictionary = {}
	if raw is Dictionary:
		source = raw
	var effects: Dictionary = {}
	for key in EFFECT_KEYS:
		var limits: Dictionary = EFFECT_LIMITS.get(key, {})
		var value := _to_float(source.get(key, 0.0))
		effects[key] = clampf(value, float(limits.get("min", 0.0)), float(limits.get("max", 1.0)))
	return effects


## Valid service of a catalog entry; malformed values become `"all"` so an
## entry is never silently hidden from every service.
static func _entry_service(raw: Variant) -> String:
	var value := str(raw).to_lower().strip_edges()
	if value == SERVICE_ALL or SERVICES.has(value):
		return value
	return SERVICE_ALL


## Filter requested by an API caller: `""` for no filter, a known service or
## `"all"`, and `"all"` for unknown services (only shared entries apply).
static func _requested_service(raw: String) -> String:
	var value := raw.to_lower().strip_edges()
	if value.is_empty():
		return ""
	if value == SERVICE_ALL or SERVICES.has(value):
		return value
	return SERVICE_ALL


## Cleans a raw `services` array: known service names and `"all"`, deduplicated.
static func _service_list(raw: Variant) -> Array[String]:
	var services: Array[String] = []
	if not (raw is Array):
		return services
	for entry in raw:
		var value := str(entry).to_lower().strip_edges()
		if (value == SERVICE_ALL or SERVICES.has(value)) and not services.has(value):
			services.append(value)
	return services


## Converts catalog scalars defensively; strings parse, everything else is 0.
static func _to_float(raw: Variant) -> float:
	if (raw is float) or (raw is int):
		return float(raw)
	if raw is String:
		return str(raw).to_float()
	return 0.0
