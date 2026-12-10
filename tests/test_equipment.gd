extends RefCounted
## Headless tests for EquipmentCatalog: catalog integrity, service filtering,
## affordability, effect lookup and stacking, training programs and unknown ids.

const KNOWN_SERVICES: Array[String] = ["police", "fire", "ambulance", "all"]


func test_item_catalog_integrity() -> String:
	if EquipmentCatalog.ITEMS.size() < 12:
		return "expected at least 12 equipment items, got %d" % EquipmentCatalog.ITEMS.size()
	for key in EquipmentCatalog.ITEMS:
		var item_id := str(key)
		var raw: Variant = EquipmentCatalog.ITEMS[key]
		if not (raw is Dictionary):
			return "item '%s' should be a dictionary" % item_id
		var entry: Dictionary = raw
		if str(entry.get("id", "")) != item_id:
			return "item '%s' has mismatched id '%s'" % [item_id, str(entry.get("id", ""))]
		if str(entry.get("label", "")).is_empty():
			return "item '%s' needs a label" % item_id
		if not KNOWN_SERVICES.has(str(entry.get("service", ""))):
			return "item '%s' has unknown service '%s'" % [item_id, str(entry.get("service", ""))]
		var cost := float(entry.get("cost", 0.0))
		if cost < 300.0 or cost > 2500.0:
			return "item '%s' costs %f, outside the $300-$2500 band" % [item_id, cost]
		var required_rank := int(entry.get("required_rank", -1))
		if required_rank < 0 or required_rank > 3:
			return "item '%s' requires rank %d, outside 0-3" % [item_id, required_rank]
		if str(entry.get("description", "")).is_empty():
			return "item '%s' needs a description" % item_id
		var effects: Variant = entry.get("effects")
		if not (effects is Dictionary):
			return "item '%s' needs an effects dictionary" % item_id
		var effect_dict: Dictionary = effects
		if effect_dict.is_empty():
			return "item '%s' needs a non-empty effects dictionary" % item_id
		var positive_effect := false
		for effect_key in effect_dict:
			var key_name := str(effect_key)
			if not EquipmentCatalog.EFFECT_KEYS.has(key_name):
				return "item '%s' has unknown effect '%s'" % [item_id, key_name]
			var limits: Dictionary = EquipmentCatalog.EFFECT_LIMITS.get(key_name, {})
			var value := float(effect_dict[effect_key])
			if value < float(limits.get("min", 0.0)) or value > float(limits.get("max", 1.0)):
				return "item '%s' effect '%s' is out of range: %f" % [item_id, key_name, value]
			if value > 0.0:
				positive_effect = true
		if not positive_effect:
			return "item '%s' should have at least one positive effect" % item_id
		var normalized := EquipmentCatalog.get_item(item_id)
		if normalized.is_empty():
			return "get_item('%s') should not be empty" % item_id
		var normalized_effects: Dictionary = normalized.get("effects", {})
		if normalized_effects.size() != EquipmentCatalog.EFFECT_KEYS.size():
			return "get_item('%s') should normalize every effect key" % item_id
		for effect_key in EquipmentCatalog.EFFECT_KEYS:
			if not normalized_effects.has(effect_key):
				return "get_item('%s') is missing effect '%s'" % [item_id, effect_key]
	return ""


func test_training_catalog_integrity() -> String:
	if EquipmentCatalog.TRAINING_PROGRAMS.size() < 6:
		return "expected at least 6 training programs, got %d" % EquipmentCatalog.TRAINING_PROGRAMS.size()
	for key in EquipmentCatalog.TRAINING_PROGRAMS:
		var program_id := str(key)
		var raw: Variant = EquipmentCatalog.TRAINING_PROGRAMS[key]
		if not (raw is Dictionary):
			return "training '%s' should be a dictionary" % program_id
		var entry: Dictionary = raw
		if str(entry.get("id", "")) != program_id:
			return "training '%s' has mismatched id '%s'" % [program_id, str(entry.get("id", ""))]
		if str(entry.get("label", "")).is_empty():
			return "training '%s' needs a label" % program_id
		if str(entry.get("description", "")).is_empty():
			return "training '%s' needs a description" % program_id
		var services: Variant = entry.get("services")
		if not (services is Array):
			return "training '%s' needs a services array" % program_id
		var service_list: Array = services
		if service_list.is_empty():
			return "training '%s' needs a non-empty services array" % program_id
		for service in service_list:
			if not KNOWN_SERVICES.has(str(service)):
				return "training '%s' lists unknown service '%s'" % [program_id, str(service)]
		if float(entry.get("cost", 0.0)) <= 0.0:
			return "training '%s' should cost more than 0" % program_id
		if int(entry.get("rank", -1)) < 0:
			return "training '%s' has a negative rank requirement" % program_id
		if int(entry.get("xp", 0)) <= 0:
			return "training '%s' should award xp" % program_id
		var normalized := EquipmentCatalog.get_training(program_id)
		if normalized.is_empty():
			return "get_training('%s') should not be empty" % program_id
		var normalized_services: Variant = normalized.get("services")
		if not (normalized_services is Array):
			return "get_training('%s') should normalize services to an array" % program_id
		var normalized_list: Array = normalized_services
		if normalized_list.is_empty():
			return "get_training('%s') should normalize services" % program_id
	return ""


func test_service_filtering_includes_shared_items() -> String:
	var all_ids := EquipmentCatalog.item_ids()
	if all_ids.size() != EquipmentCatalog.ITEMS.size():
		return "item_ids() should list every catalog entry"
	var shared := EquipmentCatalog.items_for_service(EquipmentCatalog.SERVICE_ALL)
	if shared.is_empty():
		return "the catalog should contain at least one item usable by every service"
	for service in EquipmentCatalog.SERVICES:
		var offered := EquipmentCatalog.items_for_service(service)
		if offered.is_empty():
			return "%s should have equipment" % service
		for shared_id in shared:
			if not offered.has(shared_id):
				return "%s listing should include shared item '%s'" % [service, shared_id]
		for item_id in offered:
			var item_service := str(EquipmentCatalog.get_item(item_id).get("service", ""))
			if item_service != service and item_service != EquipmentCatalog.SERVICE_ALL:
				return "%s listing contains '%s' from service '%s'" % [service, item_id, item_service]
		var exact := EquipmentCatalog.item_ids(service)
		if exact.is_empty():
			return "item_ids('%s') should not be empty" % service
		for item_id in exact:
			if str(EquipmentCatalog.get_item(item_id).get("service", "")) != service:
				return "item_ids('%s') should filter exactly, got '%s'" % [service, item_id]
		if offered.has("fire_hose") and service != "fire":
			return "fire-only gear should not be offered to %s" % service
	return ""


func test_item_affordability_by_money_and_rank() -> String:
	var vest := EquipmentCatalog.get_item("ballistic_vest")
	if vest.is_empty():
		return "ballistic vest should exist"
	var cost := float(vest["cost"])
	var required_rank := int(vest["required_rank"])
	if not EquipmentCatalog.affordable("ballistic_vest", cost, required_rank):
		return "exact money and rank should be affordable"
	if EquipmentCatalog.affordable("ballistic_vest", cost - 0.01, required_rank):
		return "being short on money should block the purchase"
	if required_rank > 0 and EquipmentCatalog.affordable("ballistic_vest", cost, required_rank - 1):
		return "missing rank should block the purchase"
	if not EquipmentCatalog.affordable("ballistic_vest", cost + 500.0, required_rank + 1):
		return "more money and rank should stay affordable"
	if EquipmentCatalog.affordable("ballistic_vest", -1.0, 99):
		return "negative money should never be affordable"
	if EquipmentCatalog.affordable("not_an_item", 999999.0, 99):
		return "unknown items should never be affordable"
	return ""


func test_effect_lookup_and_defaults() -> String:
	if EquipmentCatalog.effect("ballistic_vest", "protection") <= 0.0:
		return "ballistic vest should provide protection"
	if not is_equal_approx(EquipmentCatalog.effect("ballistic_vest", "not_a_key", 0.25), 0.25):
		return "unknown effect keys should return the default value"
	if not is_equal_approx(EquipmentCatalog.effect("not_an_item", "protection", 0.5), 0.5):
		return "unknown items should return the default value"
	if EquipmentCatalog.effect("not_an_item", "protection") != 0.0:
		return "unknown effect lookups should default to zero"
	for key in EquipmentCatalog.EFFECT_KEYS:
		if typeof(EquipmentCatalog.effect("ballistic_vest", key)) != TYPE_FLOAT:
			return "effect('%s') should be typed as float" % key
		if typeof(EquipmentCatalog.effect("not_an_item", key)) != TYPE_FLOAT:
			return "unknown effect('%s') should be typed as float" % key
	var copy := EquipmentCatalog.get_item("ballistic_vest")
	var original_cost := float(copy["cost"])
	copy["cost"] = original_cost + 5000.0
	if not is_equal_approx(EquipmentCatalog.cost_of("ballistic_vest"), original_cost):
		return "get_item should return an independent copy"
	return ""


func test_total_effects_sums_known_items() -> String:
	var ids: Array[String] = ["ballistic_vest", "riot_shield"]
	var totals := EquipmentCatalog.total_effects(ids)
	if totals.size() != EquipmentCatalog.EFFECT_KEYS.size():
		return "total_effects should expose exactly the known effect keys"
	for key in EquipmentCatalog.EFFECT_KEYS:
		var expected := EquipmentCatalog.effect(ids[0], key) + EquipmentCatalog.effect(ids[1], key)
		if not is_equal_approx(float(totals.get(key, -1.0)), expected):
			return "total for '%s' was %f, expected %f" % [key, float(totals.get(key, -1.0)), expected]
	var mixed: Array[String] = ["ballistic_vest", "not_an_item", ""]
	var mixed_totals := EquipmentCatalog.total_effects(mixed)
	for key in EquipmentCatalog.EFFECT_KEYS:
		if not is_equal_approx(float(mixed_totals.get(key, -1.0)), EquipmentCatalog.effect("ballistic_vest", key)):
			return "unknown ids should not change the '%s' total" % key
	var none: Array[String] = []
	var empty_totals := EquipmentCatalog.total_effects(none)
	for key in EquipmentCatalog.EFFECT_KEYS:
		if float(empty_totals.get(key, -1.0)) != 0.0:
			return "an empty loadout should total zero for '%s'" % key
	var pair_totals := EquipmentCatalog.total_effects(ids)
	if pair_totals.is_empty():
		return "total_effects should never return an empty dictionary"
	var literal_totals := EquipmentCatalog.total_effects(["ballistic_vest", "riot_shield"])
	for key in EquipmentCatalog.EFFECT_KEYS:
		if not is_equal_approx(float(literal_totals.get(key, -1.0)), float(totals.get(key, -2.0))):
			return "a literal array should total the same as a typed one for '%s'" % key
	return ""


func test_training_filtering_and_affordability() -> String:
	if EquipmentCatalog.training_ids().size() != EquipmentCatalog.TRAINING_PROGRAMS.size():
		return "training_ids() should list every program"
	var police := EquipmentCatalog.training_ids("police")
	if not police.has("advanced_tactics"):
		return "police training should include advanced tactics"
	if not police.has("incident_command"):
		return "police training should include all-service programs"
	if police.has("heavy_rescue"):
		return "fire-only training should not be offered to police"
	var ambulance := EquipmentCatalog.training_ids("ambulance")
	if ambulance.has("advanced_tactics"):
		return "police-only training should not be offered to ambulance"
	if not ambulance.has("mass_casualty_triage"):
		return "ambulance should get mass casualty triage"
	var refresher := EquipmentCatalog.get_training("first_aid_refresher")
	if refresher.is_empty():
		return "first aid refresher should exist"
	var cost := float(refresher["cost"])
	var required_rank := int(refresher["rank"])
	if not EquipmentCatalog.training_affordable("first_aid_refresher", cost, required_rank):
		return "training should be affordable at exact money and rank"
	if EquipmentCatalog.training_affordable("first_aid_refresher", cost - 1.0, required_rank):
		return "training should not be affordable below its cost"
	if required_rank > 0 and EquipmentCatalog.training_affordable("first_aid_refresher", cost, required_rank - 1):
		return "training should respect its rank requirement"
	if not EquipmentCatalog.training_affordable("heavy_rescue", 999999.0, 2):
		return "heavy rescue should be affordable at rank 2"
	if EquipmentCatalog.training_affordable("heavy_rescue", 999999.0, 1):
		return "heavy rescue should not be affordable at rank 1"
	if EquipmentCatalog.training_affordable("not_training", 999999.0, 99):
		return "unknown training should never be affordable"
	if not EquipmentCatalog.get_training("not_training").is_empty():
		return "unknown training ids should return an empty dictionary"
	if not EquipmentCatalog.get_training("").is_empty():
		return "empty training ids should return an empty dictionary"
	return ""


func test_rank_and_cost_helpers() -> String:
	if EquipmentCatalog.rank_required("ballistic_vest") != int(EquipmentCatalog.get_item("ballistic_vest")["required_rank"]):
		return "rank_required should mirror the item rank"
	if EquipmentCatalog.rank_required("heavy_rescue") != int(EquipmentCatalog.get_training("heavy_rescue")["rank"]):
		return "rank_required should understand training ids"
	if EquipmentCatalog.rank_required("not_an_entry") != 0:
		return "unknown ids should require rank 0"
	if not is_equal_approx(EquipmentCatalog.cost_of("fire_hose"), float(EquipmentCatalog.get_item("fire_hose")["cost"])):
		return "cost_of should mirror the item cost"
	if not is_equal_approx(EquipmentCatalog.cost_of("heavy_rescue"), float(EquipmentCatalog.get_training("heavy_rescue")["cost"])):
		return "cost_of should understand training ids"
	if EquipmentCatalog.cost_of("not_an_entry") != 0.0:
		return "unknown ids should cost nothing"
	for training_id in EquipmentCatalog.training_ids():
		if EquipmentCatalog.ITEMS.has(training_id):
			return "id '%s' is shared by the item and training catalogs" % training_id
	for item_id in EquipmentCatalog.item_ids():
		if EquipmentCatalog.TRAINING_PROGRAMS.has(item_id):
			return "id '%s' is shared by the item and training catalogs" % item_id
	return ""


func test_unknown_ids_are_safe() -> String:
	if not EquipmentCatalog.get_item("").is_empty():
		return "empty item ids should be unknown"
	if not EquipmentCatalog.get_item("does_not_exist").is_empty():
		return "unknown item ids should return an empty dictionary"
	if EquipmentCatalog.affordable("does_not_exist", 999999.0, 99):
		return "unknown items should not be affordable"
	if not is_equal_approx(EquipmentCatalog.effect("does_not_exist", "protection", 0.1), 0.1):
		return "unknown effect lookups should use the default"
	var unknown_ids: Array[String] = ["does_not_exist", ""]
	var totals := EquipmentCatalog.total_effects(unknown_ids)
	for key in EquipmentCatalog.EFFECT_KEYS:
		if float(totals.get(key, -1.0)) != 0.0:
			return "unknown ids should contribute no '%s'" % key
	if EquipmentCatalog.training_affordable("does_not_exist", 999999.0, 99):
		return "unknown training should not be affordable"
	if EquipmentCatalog.items_for_service("does_not_exist") != EquipmentCatalog.items_for_service(EquipmentCatalog.SERVICE_ALL):
		return "unknown services should only receive shared gear"
	if EquipmentCatalog.training_ids("does_not_exist") != EquipmentCatalog.training_ids(EquipmentCatalog.SERVICE_ALL):
		return "unknown services should only receive shared training"
	return ""
