class_name SpecialistUnits
extends RefCounted
## Static catalog of specialist unit types for police, fire and ambulance.
##
## A specialist is an upgrade attached to a station (SWAT team, ladder truck,
## critical care ambulance, ...). Every entry lists the tactical action ids it
## improves, so the incident layer can query `action_bonus()` while resolving a
## tactical action. All data lives in `CATALOG`; the class is never instanced.

## Bonus contributed by one specialist unit that matches an action.
const CAPABILITY_BONUS := 0.15
## Upper bound for the stacked bonus of a single action.
const MAX_ACTION_BONUS := 0.45

const CATALOG: Dictionary = {
	"swat": {
		"id": "swat",
		"label": "SWAT Team",
		"service": "police",
		"cost": 18000.0,
		"required_rank": 2,
		"capabilities": ["police_arrest", "police_pursuit"],
		"speed_bonus": 0.10,
		"crew_bonus": 2,
		"description": "Armoured entry team for high-risk arrests and pursuits.",
	},
	"k9": {
		"id": "k9",
		"label": "K-9 Unit",
		"service": "police",
		"cost": 4500.0,
		"required_rank": 1,
		"capabilities": ["police_search"],
		"speed_bonus": 0.0,
		"crew_bonus": 1,
		"description": "Handler and search dog for locating suspects and evidence.",
	},
	"helicopter": {
		"id": "helicopter",
		"label": "Police Helicopter",
		"service": "police",
		"cost": 32000.0,
		"required_rank": 3,
		"capabilities": ["police_pursuit", "police_search"],
		"speed_bonus": 0.35,
		"crew_bonus": 2,
		"description": "Air support that tracks fleeing suspects and scans the area.",
	},
	"ladder": {
		"id": "ladder",
		"label": "Ladder Truck",
		"service": "fire",
		"cost": 9000.0,
		"required_rank": 1,
		"capabilities": ["fire_rescue", "fire_ventilation"],
		"speed_bonus": 0.0,
		"crew_bonus": 3,
		"description": "Aerial ladder for upper-floor rescues and roof ventilation.",
	},
	"hazmat": {
		"id": "hazmat",
		"label": "Hazmat Unit",
		"service": "fire",
		"cost": 14000.0,
		"required_rank": 2,
		"capabilities": ["fire_water", "fire_ventilation"],
		"speed_bonus": 0.0,
		"crew_bonus": 2,
		"description": "Sealed crew and foam supply for dangerous materials fires.",
	},
	"critical_care": {
		"id": "critical_care",
		"label": "Critical Care Ambulance",
		"service": "ambulance",
		"cost": 12000.0,
		"required_rank": 2,
		"capabilities": ["ambulance_treat", "ambulance_transport"],
		"speed_bonus": 0.05,
		"crew_bonus": 2,
		"description": "Paramedic-staffed ambulance for serious patients.",
	},
}


## Every specialist id in catalog declaration order.
static func ids() -> Array[String]:
	var result: Array[String] = []
	for key in CATALOG:
		result.append(str(key))
	return result


## Specialist ids belonging to a service ("police", "fire" or "ambulance").
static func for_service(service: String) -> Array[String]:
	var result: Array[String] = []
	for specialist_id in ids():
		if str(get_unit(specialist_id).get("service", "")) == service:
			result.append(specialist_id)
	return result


## Normalized copy of one catalog entry, or `{}` for unknown ids.
## Missing or malformed fields fall back to safe defaults.
static func get_unit(unit_id: String) -> Dictionary:
	var raw: Variant = CATALOG.get(unit_id)
	if not (raw is Dictionary):
		return {}
	return _normalize(unit_id, raw)


## True when the player can pay for the specialist and has the required rank.
static func affordable(unit_id: String, money: float, rank: int) -> bool:
	var unit := get_unit(unit_id)
	if unit.is_empty():
		return false
	return money >= float(unit["cost"]) and rank >= int(unit["required_rank"])


## Combined purchase price of the given ids. Duplicates are charged per
## occurrence; unknown ids cost nothing.
static func total_cost(unit_ids: Array[String]) -> float:
	var total := 0.0
	for unit_id in unit_ids:
		total += float(get_unit(unit_id).get("cost", 0.0))
	return total


## Stacked tactical bonus for `action_id` from the given specialist units.
## Every unit whose capabilities include the action adds `CAPABILITY_BONUS`,
## capped at `MAX_ACTION_BONUS`. Unknown ids and actions contribute nothing.
static func action_bonus(unit_ids: Array[String], action_id: String) -> float:
	if action_id.is_empty():
		return 0.0
	var bonus := 0.0
	for unit_id in unit_ids:
		var capabilities: Variant = get_unit(unit_id).get("capabilities", [])
		if capabilities is Array and (capabilities as Array).has(action_id):
			bonus += CAPABILITY_BONUS
	return minf(bonus, MAX_ACTION_BONUS)


## Whether `unit_id` names a catalog entry.
static func is_specialist(unit_id: String) -> bool:
	return not get_unit(unit_id).is_empty()


## Career rank needed to buy a specialist; 0 for unknown ids (no gate).
static func rank_required(unit_id: String) -> int:
	return int(get_unit(unit_id).get("required_rank", 0))


static func _normalize(unit_id: String, raw: Dictionary) -> Dictionary:
	var capabilities: Array[String] = []
	var raw_capabilities: Variant = raw.get("capabilities", [])
	if raw_capabilities is Array:
		var capability_list: Array = raw_capabilities
		for capability in capability_list:
			if not (capability is String):
				continue
			var capability_id: String = capability
			if not capability_id.is_empty() and not capabilities.has(capability_id):
				capabilities.append(capability_id)
	return {
		"id": str(raw.get("id", unit_id)),
		"label": str(raw.get("label", unit_id.capitalize())),
		"service": str(raw.get("service", "")),
		"cost": maxf(0.0, float(raw.get("cost", 0.0))),
		"required_rank": maxi(0, int(raw.get("required_rank", 0))),
		"capabilities": capabilities,
		"speed_bonus": maxf(0.0, float(raw.get("speed_bonus", 0.0))),
		"crew_bonus": maxi(0, int(raw.get("crew_bonus", 0))),
		"description": str(raw.get("description", "")),
	}
