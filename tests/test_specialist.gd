extends RefCounted
## Tests for the specialist unit catalog: entry integrity, service filtering,
## affordability, purchase totals, tactical action bonuses and unknown ids.

const REQUIRED_IDS: Array[String] = [
	"swat", "k9", "helicopter", "ladder", "hazmat", "critical_care",
]
const REQUIRED_FIELDS: Array[String] = [
	"id", "label", "service", "cost", "required_rank",
	"capabilities", "speed_bonus", "crew_bonus", "description",
]
const SERVICES: Array[String] = ["police", "fire", "ambulance"]
## Tactical action ids defined by Incident; capabilities must reference these.
const KNOWN_ACTIONS: Array[String] = [
	"police_search", "police_pursuit", "police_arrest", "police_roadblock", "police_cordon",
	"fire_water", "fire_rescue", "fire_ventilation", "fire_refill",
	"ambulance_triage", "ambulance_treat", "ambulance_transport",
]


func test_catalog_integrity() -> String:
	if SpecialistUnits.CATALOG.size() < REQUIRED_IDS.size():
		return "catalog should hold at least %d specialists, got %d" % [
			REQUIRED_IDS.size(), SpecialistUnits.CATALOG.size(),
		]
	for required_id in REQUIRED_IDS:
		if not SpecialistUnits.CATALOG.has(required_id):
			return "catalog is missing required specialist '%s'" % required_id
	for key in SpecialistUnits.CATALOG.keys():
		var entry_id := str(key)
		var raw: Variant = SpecialistUnits.CATALOG[key]
		if not (raw is Dictionary):
			return "catalog entry '%s' should be a dictionary" % entry_id
		var entry: Dictionary = raw
		for field in REQUIRED_FIELDS:
			if not entry.has(field):
				return "catalog entry '%s' is missing field '%s'" % [entry_id, field]
		if str(entry["id"]) != entry_id:
			return "catalog entry '%s' has mismatched id '%s'" % [entry_id, str(entry["id"])]
		if str(entry["label"]).is_empty():
			return "catalog entry '%s' needs a label" % entry_id
		if not SERVICES.has(str(entry["service"])):
			return "catalog entry '%s' has unknown service '%s'" % [entry_id, str(entry["service"])]
		if float(entry["cost"]) <= 0.0:
			return "catalog entry '%s' should cost more than 0" % entry_id
		if int(entry["required_rank"]) < 0:
			return "catalog entry '%s' has a negative rank requirement" % entry_id
		if float(entry["speed_bonus"]) < 0.0:
			return "catalog entry '%s' has a negative speed bonus" % entry_id
		if int(entry["crew_bonus"]) < 0:
			return "catalog entry '%s' has a negative crew bonus" % entry_id
		if str(entry["description"]).is_empty():
			return "catalog entry '%s' needs a description" % entry_id
		var capabilities: Variant = entry["capabilities"]
		if not (capabilities is Array) or (capabilities as Array).is_empty():
			return "catalog entry '%s' needs at least one capability" % entry_id
		for capability in (capabilities as Array):
			if not (capability is String):
				return "catalog entry '%s' has a non-string capability" % entry_id
			if not KNOWN_ACTIONS.has(capability):
				return "catalog entry '%s' references unknown action '%s'" % [entry_id, str(capability)]
	return ""


func test_get_unit_and_unknown_ids() -> String:
	var swat := SpecialistUnits.get_unit("swat")
	if swat.is_empty():
		return "get_unit('swat') should return an entry"
	for field in REQUIRED_FIELDS:
		if not swat.has(field):
			return "get_unit('swat') is missing normalized field '%s'" % field
	if str(swat["service"]) != "police":
		return "swat should be a police specialist, got '%s'" % str(swat["service"])
	var caps: Variant = swat["capabilities"]
	if not (caps is Array):
		return "get_unit should return capabilities as an array"
	for capability in (caps as Array):
		if not (capability is String):
			return "get_unit capabilities should be strings"
	if not SpecialistUnits.get_unit("unknown_unit").is_empty():
		return "unknown ids should return an empty dictionary"
	if not SpecialistUnits.get_unit("").is_empty():
		return "empty ids should return an empty dictionary"
	if SpecialistUnits.is_specialist("unknown_unit"):
		return "unknown ids should not be specialists"
	if not SpecialistUnits.is_specialist("swat"):
		return "swat should be a specialist"
	if SpecialistUnits.rank_required("unknown_unit") != 0:
		return "unknown ids should require rank 0"
	if SpecialistUnits.rank_required("swat") != int(swat["required_rank"]):
		return "rank_required should match the catalog entry"
	if caps is Array:
		(caps as Array).append("bogus_action")
	var reloaded := SpecialistUnits.get_unit("swat")
	var reloaded_caps: Variant = reloaded["capabilities"]
	if reloaded_caps is Array and (reloaded_caps as Array).has("bogus_action"):
		return "get_unit should return a copy, not the catalog entry"
	return ""


func test_ids_and_service_filtering() -> String:
	var catalog_ids := SpecialistUnits.ids()
	if catalog_ids.size() != SpecialistUnits.CATALOG.size():
		return "ids() should list every catalog entry (%d vs %d)" % [
			catalog_ids.size(), SpecialistUnits.CATALOG.size(),
		]
	var seen: Array[String] = []
	for specialist_id in catalog_ids:
		if seen.has(specialist_id):
			return "ids() returned duplicate '%s'" % specialist_id
		seen.append(specialist_id)
		if not SpecialistUnits.CATALOG.has(specialist_id):
			return "ids() returned unknown '%s'" % specialist_id
	var filtered_total := 0
	for service in SERVICES:
		var filtered := SpecialistUnits.for_service(service)
		filtered_total += filtered.size()
		for specialist_id in filtered:
			if str(SpecialistUnits.get_unit(specialist_id).get("service", "")) != service:
				return "for_service('%s') returned '%s'" % [service, specialist_id]
	if filtered_total != catalog_ids.size():
		return "every specialist should belong to exactly one service (%d of %d)" % [
			filtered_total, catalog_ids.size(),
		]
	if not SpecialistUnits.for_service("police").has("swat"):
		return "police should include swat"
	if not SpecialistUnits.for_service("fire").has("ladder"):
		return "fire should include ladder"
	if not SpecialistUnits.for_service("ambulance").has("critical_care"):
		return "ambulance should include critical_care"
	if not SpecialistUnits.for_service("coastguard").is_empty():
		return "unknown services should have no specialists"
	return ""


func test_affordability() -> String:
	var swat := SpecialistUnits.get_unit("swat")
	var cost := float(swat["cost"])
	var rank := int(swat["required_rank"])
	if not SpecialistUnits.affordable("swat", cost, rank):
		return "swat should be affordable at exactly cost and rank"
	if SpecialistUnits.affordable("swat", cost - 1.0, rank):
		return "swat should not be affordable below its cost"
	if SpecialistUnits.affordable("swat", cost, rank - 1):
		return "swat should not be affordable below its rank"
	if not SpecialistUnits.affordable("swat", cost + 1000.0, rank + 1):
		return "more money and rank should stay affordable"
	if SpecialistUnits.affordable("swat", -1.0, 99):
		return "negative money should never be affordable"
	if SpecialistUnits.affordable("unknown_unit", 999999.0, 99):
		return "unknown specialists should never be affordable"
	var k9_rank := SpecialistUnits.rank_required("k9")
	if k9_rank < 1:
		return "k9 should require at least rank 1"
	if SpecialistUnits.affordable("k9", 999999.0, k9_rank - 1):
		return "k9 should respect its rank requirement"
	if not SpecialistUnits.affordable("k9", 999999.0, k9_rank):
		return "k9 should be affordable at its rank with enough money"
	return ""


func test_total_cost() -> String:
	var none: Array[String] = []
	if not is_equal_approx(SpecialistUnits.total_cost(none), 0.0):
		return "an empty purchase should cost 0"
	var swat_cost := float(SpecialistUnits.get_unit("swat")["cost"])
	var k9_cost := float(SpecialistUnits.get_unit("k9")["cost"])
	var single: Array[String] = ["swat"]
	if not is_equal_approx(SpecialistUnits.total_cost(single), swat_cost):
		return "a single swat should cost its catalog price"
	var pair: Array[String] = ["swat", "k9"]
	if not is_equal_approx(SpecialistUnits.total_cost(pair), swat_cost + k9_cost):
		return "a pair should sum both prices"
	var duplicate: Array[String] = ["swat", "swat"]
	if not is_equal_approx(SpecialistUnits.total_cost(duplicate), swat_cost * 2.0):
		return "duplicate ids should be charged per occurrence"
	var mixed: Array[String] = ["swat", "unknown_unit", "k9"]
	if not is_equal_approx(SpecialistUnits.total_cost(mixed), swat_cost + k9_cost):
		return "unknown ids should not add cost"
	return ""


func test_action_bonus() -> String:
	var swat: Array[String] = ["swat"]
	if not is_equal_approx(SpecialistUnits.action_bonus(swat, "police_pursuit"), SpecialistUnits.CAPABILITY_BONUS):
		return "swat should boost police_pursuit by one capability bonus"
	if not is_equal_approx(SpecialistUnits.action_bonus(swat, "police_arrest"), SpecialistUnits.CAPABILITY_BONUS):
		return "swat should boost police_arrest by one capability bonus"
	if not is_equal_approx(SpecialistUnits.action_bonus(swat, "fire_water"), 0.0):
		return "swat should not boost fire actions"
	var empty: Array[String] = []
	if not is_equal_approx(SpecialistUnits.action_bonus(empty, "police_pursuit"), 0.0):
		return "no specialists should give no bonus"
	var unknown: Array[String] = ["unknown_unit"]
	if not is_equal_approx(SpecialistUnits.action_bonus(unknown, "police_pursuit"), 0.0):
		return "unknown specialists should give no bonus"
	var pursuit_pair: Array[String] = ["swat", "helicopter"]
	if not is_equal_approx(SpecialistUnits.action_bonus(pursuit_pair, "police_pursuit"), SpecialistUnits.CAPABILITY_BONUS * 2.0):
		return "matching specialists should stack"
	var search_pair: Array[String] = ["k9", "helicopter"]
	if not is_equal_approx(SpecialistUnits.action_bonus(search_pair, "police_search"), SpecialistUnits.CAPABILITY_BONUS * 2.0):
		return "k9 and helicopter should both boost police_search"
	var ladder: Array[String] = ["ladder"]
	if not is_equal_approx(SpecialistUnits.action_bonus(ladder, "fire_rescue"), SpecialistUnits.CAPABILITY_BONUS):
		return "ladder should boost fire_rescue"
	if not is_equal_approx(SpecialistUnits.action_bonus(ladder, "police_pursuit"), 0.0):
		return "ladder should not boost police actions"
	var critical: Array[String] = ["critical_care"]
	if not is_equal_approx(SpecialistUnits.action_bonus(critical, "ambulance_transport"), SpecialistUnits.CAPABILITY_BONUS):
		return "critical care should boost ambulance_transport"
	var capped: Array[String] = ["swat", "swat", "helicopter", "swat"]
	if not is_equal_approx(SpecialistUnits.action_bonus(capped, "police_pursuit"), SpecialistUnits.MAX_ACTION_BONUS):
		return "the action bonus should cap at MAX_ACTION_BONUS"
	if SpecialistUnits.action_bonus(capped, "police_pursuit") > SpecialistUnits.MAX_ACTION_BONUS:
		return "the action bonus must never exceed the cap"
	if not is_equal_approx(SpecialistUnits.action_bonus(swat, ""), 0.0):
		return "an empty action id should give no bonus"
	return ""
